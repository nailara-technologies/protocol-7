## [:< ##

package AMOS7::N7FS::RedundancyView;    #################################

## local placement state as per-category redundancy maps.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::N7FS::RedundancyView-VERSION.J24DECI |;

@EXPORT_OK = qw| redundancy_view |;

use AMOS7::N7FS         qw| root_dir refuse unb32 |;
use AMOS7::N7FS::Disk   qw| disk_read_id |;
use AMOS7::N7FS::Holder qw| holder_parse |;
use AMOS7::N7FS::Drill;
use AMOS7::N7FS::Placement;
use AMOS7::RedundancyMap
    qw| build_map place_map merge_maps balance MAX_NTIME |;

sub _piece_id {
    my $address = shift // '';
    my ($name) = $address =~ m|\A[^/]+/[^/]+/([A-Z2-7]{77})\z|;
    refuse( 'redundancy node address is invalid [ %s ]', $address )
        if not defined $name;
    return unb32($name) // refuse('redundancy node checksum is invalid');
}

sub _binding {
    my ( $root, $disk, $disk_root, $host_dir ) = @ARG;
    my $id = disk_read_id(
        qw| root |     => $disk_root,
        qw| disk |     => $disk,
        qw| host_dir | => $host_dir,
    );
    my $binding = AMOS7::N7FS::Drill::drill_disk_root($id);
    refuse( 'disk %s is not bound to this sealing root', $disk )
        if not defined $binding
        or $binding->{'root_id'} ne $root->{'root_id'};
    return $disk;
}

sub _bound_disk {
    my ( $root, $disk_root, $requested, $host_dir ) = @ARG;
    return _binding( $root, $requested, $disk_root, $host_dir )
        if defined $requested;
    opendir( my $dh, $disk_root )
        or refuse( 'cannot read disk root %s : %s', $disk_root, $OS_ERROR );
    my @disks = sort grep {m|\A[A-Z2-7]{7}\z|} readdir $dh;
    closedir $dh;
    my @bound;
    foreach my $disk (@disks) {
        my $id = disk_read_id(
            qw| root |     => $disk_root,
            qw| disk |     => $disk,
            qw| host_dir | => $host_dir,
        );
        my $binding = AMOS7::N7FS::Drill::drill_disk_root($id);
        push @bound, $disk
            if defined $binding
            and $binding->{'root_id'} eq $root->{'root_id'};
    }
    refuse('redundancy needs one disk bound to this sealing root')
        if @bound != 1;
    return $bound[0];
}

sub _checked_time {
    my $receipt = shift;
    return 0 if ref $receipt ne qw| HASH |;
    ## the receipt ntime as is : internal time stays ntime end to end ##
    my $time = $receipt->{'time'} // 0;
    return 0 if $time !~ m|\A\d+(?:\.\d+)?\z|;
    $time = int $time;
    return $time > MAX_NTIME ? MAX_NTIME : $time;
}

## the folder part of an import source path
sub _source_folder {
    my $source = shift;
    return qw| / | if $source =~ m|\A/[^/]+\z|;
    $source =~ s|/[^/]+\z||;
    return $source;
}

sub _copies_local {
    my %opt        = @ARG;
    my $root       = $opt{'root'};
    my $registered = AMOS7::N7FS::Placement::holders_load(%opt);
    my ( %local, %remote );
    foreach my $name ( keys %{$registered} ) {
        my $type  = holder_parse( $registered->{$name}{'spec'} )->{'type'};
        my $group = $type eq qw| local | ? \%local : \%remote;
        $group->{$name} = $registered->{$name};
    }

    no warnings qw| once |;
    my ( $holders, $copies, $status, undef )
        = AMOS7::N7FS::Placement::_copies(
        %opt,
        qw| _holders |          => \%local,
        qw| allow_stale |       => TRUE,
        qw| unreachable_grace | => $AMOS7::N7FS::Placement::RECEIPT_AGE,
        );
    my %checked = map {
        $ARG => _checked_time(
            AMOS7::N7FS::Placement::receipt_fresh(
                $opt{'host_dir'}, $root, $local{$ARG}{'spec'}
            )
        )
    } keys %local;

    ## a remote map is never fetched : its receipt and covered cache are ##
    ## the complete local record available to this view                  ##
    foreach my $name ( sort keys %remote ) {
        my $h = $remote{$name};
        next if $h->{'role'} ne qw| durable |;
        my $receipt
            = AMOS7::N7FS::Placement::receipt_fresh( $opt{'host_dir'}, $root,
            $h->{'spec'} );
        $checked{$name} = _checked_time($receipt);
        next if not defined $receipt or not defined $receipt->{'covered'};
        my $cache
            = AMOS7::N7FS::Placement::_covered_cache_read( $opt{'host_dir'},
            $h->{'spec'}, $root->{'root_id'} );
        next
            if ref $cache ne qw| HASH |
            or ( $cache->{'digest'} // '' ) ne $receipt->{'covered'};
        my %covered = map { $ARG => TRUE } @{ $cache->{'covered'} };
        $status->{$name}{'covered_set'}   = \%covered;
        $status->{$name}{'nodes'}         = {};
        $copies->{$ARG}{ $h->{'domain'} } = TRUE foreach keys %covered;
    }
    return ( $registered, $copies, $status, \%checked );
}

sub _entry_categories {
    my ( $entry, $definitions ) = @ARG;
    return () if ref $entry ne qw| HASH |;
    my @categories = sort keys %{ $entry->{'wraps'} // {} };
    @categories = ( $entry->{'category'} ) if not @categories;
    return grep { defined $ARG and exists $definitions->{$ARG} } @categories;
}

sub _place_map {
    my ( $root, $actual, $names, $category ) = @ARG;
    my @disks;
    foreach my $name ( @{$names} ) {
        my @pieces;
        foreach my $address ( sort keys %{ $actual->{$name} // {} } ) {
            next
                if defined $category
                and not $actual->{$name}{$address}{'categories'}{$category};
            my $item = $actual->{$name}{$address};
            push @pieces,
                {
                qw| id |      => $item->{'id'},
                qw| checked | => $item->{'checked'},
                };
        }
        push @disks, \@pieces;
    }
    return place_map(
        qw| key |   => $root->{'keys'},
        qw| disks | => \@disks,
    );
}

sub _index_pieces {
    my ( $opt, $nodes, $members, $have, $definitions, $disk_root, $disk,
        $host_dir )
        = @ARG;
    require AMOS7::N7FS::Store;
    my @meta = AMOS7::N7FS::Store::meta_entries(
        %{$opt},
        qw| root |     => $disk_root,
        qw| disk |     => $disk,
        qw| host_dir | => $host_dir,
    );
    my %meta;
    push @{ $meta{ $ARG->{'address'} } }, $ARG foreach @meta;
    my %addresses
        = map { $ARG => TRUE } map { keys %{$_} } values %{$members};
    my @pieces;
    foreach my $address ( sort keys %addresses ) {
        my @categories
            = sort grep { $members->{$ARG}{$address} } keys %{$members};
        next if not @categories;
        my @history = sort {
            ( $a->{'import_ntime'} // '' ) cmp( $b->{'import_ntime'} // '' )
                || ( $a->{'name'} // '' ) cmp( $b->{'name'} // '' )
        } @{ $meta{$address} // [] };
        my $latest     = @history ? $history[-1] : {};
        my ($checksum) = $address =~ m|/([A-Z2-7]{77})\z|;
        my $name       = $latest->{'name'}   // $checksum // $address;
        my $folder     = $latest->{'source'} // '';
        $folder =~ s|/[^/]+\z||;
        $folder = qw| / | if ( $latest->{'source'} // '' ) =~ m|\A/[^/]+\z|;
        ## a deduplicated node lists under every folder that references it ##
        my %folders = map { $ARG => TRUE }
            map { _source_folder( $ARG->{'source'} ) }
            grep { length( $ARG->{'source'} // '' ) } @history;
        $folders{$folder} = TRUE if length $folder;
        my $wanted = 0;

        foreach my $category (@categories) {
            my $target
                = exists $nodes->{$address}
                ? $definitions->{$category}{'copies'} // 1
                : 0;
            $wanted = $target if $target > $wanted;
        }
        my %category_wanted = map {
                  $ARG => exists $nodes->{$address}
                ? $definitions->{$ARG}{'copies'} // 1
                : 0
        } @categories;
        my %places = map { $ARG => TRUE }
            keys %{ $have->{ $categories[0] }{$address} // {} };
        push @pieces,
            {
            qw| id |      => $checksum,
            qw| name |    => $name,
            qw| folder |  => $folder,
            qw| folders | => [ sort keys %folders ],
            qw| type |    => $latest->{'format'} // qw| unknown |,
            qw| size |    => exists $nodes->{$address}
            ? $nodes->{$address}{'size'}
            : $latest->{'size'} // 0,
            qw| wanted |          => $wanted,
            qw| present |         => scalar keys %places,
            qw| categories |      => \@categories,
            qw| category_wanted | => \%category_wanted,
            qw| places |          => [ sort keys %places ],
            };
    }
    return \@pieces;
}

sub redundancy_view {
    my %opt      = @ARG;
    my $host_dir = $opt{'host_dir'} // refuse('redundancy needs a host dir');
    my $root     = $opt{'root'} // refuse('redundancy needs an open root');
    refuse('redundancy needs root keys') if not defined $root->{'keys'};
    my $disk_root = $opt{'disk_root'} // root_dir();
    my $disk      = _bound_disk( $root, $disk_root, $opt{'disk'}, $host_dir );
    my %read      = (
        %opt,
        qw| host_dir |  => $host_dir,
        qw| root |      => $root,
        qw| disk |      => $disk,
        qw| disk_root | => $disk_root,
    );
    my ( $id, $nodes, undef, $definitions )
        = AMOS7::N7FS::Placement::_disk_nodes(%read);
    my ( $holders, undef, $status, $checked ) = _copies_local(%read);
    my $filter
        = AMOS7::N7FS::Placement::run_filter(
        { qw| only_category | => $opt{'category'}, },
        $holders, $definitions );
    my $selected = sub {
        return AMOS7::N7FS::Placement::_category_passes( $filter, [shift] );
    };

    my ( %members, %actual, %have );
    foreach my $address ( keys %{$nodes} ) {
        my $id = _piece_id($address);
        foreach my $category ( @{ $nodes->{$address}{'categories'} } ) {
            next if not $selected->($category);
            $members{$category}{$address} = TRUE;
            $have{$category}{$address}    = {};
        }
    }

    foreach my $name ( sort keys %{$holders} ) {
        my $covered = $status->{$name}{'covered_set'} // next;
        my $entries = $status->{$name}{'nodes'}       // {};
        foreach my $address ( sort keys %{$covered} ) {
            my $entry = $entries->{$address};
            my $live  = exists $nodes->{$address};
            my %disks = %{
                ref $entry eq qw| HASH |
                ? ( $entry->{'disks'} // {} )
                : {}
            };
            next if %disks     and not $disks{$disk};
            next if not %disks and not $live;
            next if not $live  and ref $entry ne qw| HASH |;
            my @categories
                = $live
                ? @{ $nodes->{$address}{'categories'} }
                : _entry_categories( $entry, $definitions );
            @categories = grep { $selected->($ARG) } @categories;
            next if not @categories;
            $actual{$name}{$address} = {
                qw| id |         => _piece_id($address),
                qw| checked |    => $checked->{$name} // 0,
                qw| categories | => { map { $ARG => TRUE } @categories },
            };

            foreach my $category (@categories) {
                $members{$category}{$address} = TRUE;
                $have{$category}{$address}{ $holders->{$name}{'domain'} }
                    = TRUE;
            }
        }
    }

    my %domains;
    push @{ $domains{ $holders->{$ARG}{'domain'} } }, $ARG
        foreach keys %{$holders};
    my @global_places
        = map { _place_map( $root, \%actual, $domains{$ARG}, undef ) }
        sort keys %domains;
    @global_places = ( _place_map( $root, \%actual, [], undef ) )
        if not @global_places;

    my %categories;
    foreach my $category ( sort keys %members ) {
        my %place_maps = map {
            $ARG => _place_map( $root, \%actual, $domains{$ARG}, $category )
        } sort keys %domains;
        my @places = map { $place_maps{$ARG} } sort keys %place_maps;
        @places = ( _place_map( $root, \%actual, [], $category ) )
            if not @places;
        my @pieces;
        foreach my $address ( sort keys %{$nodes} ) {
            next
                if not grep { $ARG eq $category }
                @{ $nodes->{$address}{'categories'} };
            push @pieces,
                {
                qw| id |      => _piece_id($address),
                qw| wanted |  => $definitions->{$category}{'copies'} // 1,
                qw| checked | => 0,
                };
        }
        my $should = build_map(
            qw| key |    => $root->{'keys'},
            qw| pieces | => \@pieces,
        );
        my ( $missing, $surplus, $balanced ) = ( 0, 0, 0 );
        foreach my $address ( sort keys %{ $members{$category} } ) {
            my $wanted
                = exists $nodes->{$address}
                ? $definitions->{$category}{'copies'} // 1
                : 0;
            my $count = scalar keys %{ $have{$category}{$address} // {} };
            $missing++  if $count < $wanted;
            $surplus++  if $count > $wanted;
            $balanced++ if $count == $wanted;
        }
        $categories{$category} = {
            qw| nodes |         => scalar keys %{ $members{$category} },
            qw| missing |       => $missing,
            qw| surplus |       => $surplus,
            qw| balanced |      => $balanced,
            qw| map |           => merge_maps(@places),
            qw| balance |       => balance( \@places, $should ),
            qw| place_maps |    => \%place_maps,
            qw| place_balance | => {
                map { $ARG => balance( [ $place_maps{$ARG} ], $should ) }
                sort keys %place_maps
            },
        };
    }
    my $pieces
        = $opt{'index'}
        ? _index_pieces( \%opt, $nodes, \%members, \%have, $definitions,
        $disk_root, $disk, $host_dir )
        : [];
    return {
        qw| disk |       => $disk,
        qw| holders |    => $holders,
        qw| categories | => \%categories,
        qw| map |        => merge_maps(@global_places),
        qw| pieces |     => $pieces,
        qw| places |     => [ sort keys %domains ],
    };
}

1;

#,,.,,.,,,...,...,,..,,..,,,,,..,,...,...,,..,..,,...,...,,,,,,..,...,,,,,,,.,
#NJEROKDZPFDDJSWMUAFI3SY7W4MNWZ32VAH4J4KWLDVISVLZED2RVRV5JKSCYJSBZAY4MI4VRMPPU
#\\\|R4KWNOBGIUOEWNLRRDDKAXF5GWUZPR7JFDQVH73FZMW3HA4TDWE \ / AMOS7 \ YOURUM ::
#\[7]6BSA5NFDGSCN6V4N6AJSIDVFV2NFLVJUU2C5GH77RIFAORZM64CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
