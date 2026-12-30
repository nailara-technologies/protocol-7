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

our $VERSION = qw| AMOS7::N7FS::RedundancyView-VERSION.7IKNPQI |;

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
    my ( $checks, $lapsed )
        = _lapsed_copies( \%opt, $registered, $status, \%checked );
    return ( $registered, $copies, $status, \%checked, $checks, $lapsed );
}

## a check that is over age counts no copy, but its signed receipt and the ##
## covered cache still say what the holder had : 'unchecked', not missing  ##
sub _lapsed_copies {
    my ( $opt, $registered, $status, $checked ) = @ARG;
    my ( %checks, %lapsed );
    foreach my $name ( sort keys %{$registered} ) {
        my $h = $registered->{$name};
        next if $h->{'role'} ne qw| durable |;
        my $check = $checks{$name} = {
            qw| domain | => $h->{'domain'},
            qw| time |   => $checked->{$name} // 0,
            qw| state |  => qw| fresh |,
        };
        next if defined $status->{$name}{'covered_set'};
        $check->{'state'} = qw| void |;
        next if $checked->{$name};
        my $receipt
            = AMOS7::N7FS::Placement::receipt_known( $opt->{'host_dir'},
            $opt->{'root'}, $h->{'spec'} );
        $check->{'state'} = qw| never |;
        next if not defined $receipt;
        $check->{'time'}  = _checked_time($receipt);
        $check->{'state'} = qw| void |;
        next
            if ( $status->{$name}{'state'} // '' ) eq 'rolled back'
            or not defined $receipt->{'covered'};
        my $cache
            = AMOS7::N7FS::Placement::_covered_cache_read( $opt->{'host_dir'},
            $h->{'spec'}, $opt->{'root'}{'root_id'} );
        next
            if ref $cache ne qw| HASH |
            or ( $cache->{'digest'} // '' ) ne $receipt->{'covered'};
        ## a readable map drops what the holder no longer lists ##
        my $nodes = $status->{$name}{'nodes'};
        my $all   = ref $nodes ne qw| HASH | || !%{$nodes};
        $check->{'state'} = qw| lapsed |;
        $lapsed{$name} = {
            map  { $ARG => TRUE }
            grep { $all or exists $nodes->{$ARG} } @{ $cache->{'covered'} }
        };
    }
    return ( \%checks, \%lapsed );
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
    my ($opt,         $nodes,     $members, $have, $unsure,
        $definitions, $disk_root, $disk,    $host_dir
    ) = @ARG;
    require AMOS7::N7FS::Store;
    my ($meta) = AMOS7::N7FS::Store::meta_index(
        %{$opt},
        qw| root |         => $disk_root,
        qw| disk |         => $disk,
        qw| host_dir |     => $host_dir,
        qw| index_file |   => "$host_dir/index/$disk.meta",
        qw| index_secret | => $opt->{'root'}{'keys'},
    );
    my %meta;
    push @{ $meta{ $ARG->{'address'} } }, $ARG foreach @{$meta};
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
        my @unchecked = sort grep { not $places{$ARG} }
            keys %{ $unsure->{$address} // {} };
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
            qw| wanted |           => $wanted,
            qw| present |          => scalar keys %places,
            qw| categories |       => \@categories,
            qw| category_wanted |  => \%category_wanted,
            qw| places |           => [ sort keys %places ],
            qw| unchecked |        => scalar @unchecked,
            qw| places_unchecked | => \@unchecked,
            };
    }
    return \@pieces;
}

sub _category_counts {
    my ( $nodes, $members, $have, $unsure, $copies ) = @ARG;
    my %count = map { $ARG => 0 } qw| missing surplus balanced unchecked |;
    foreach my $address ( keys %{$members} ) {
        my $wanted  = exists $nodes->{$address} ? $copies : 0;
        my $present = $have->{$address} // {};
        my $count   = scalar keys %{$present};
        my $lapsed  = scalar grep { not $present->{$ARG} }
            keys %{ $unsure->{$address} // {} };
        $count{
              $count > $wanted            ? qw| surplus |
            : $count == $wanted           ? qw| balanced |
            : $count + $lapsed >= $wanted ? qw| unchecked |
            :                               qw| missing |
        }++;
    }
    return { qw| nodes | => scalar keys %{$members}, %count };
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
    my $stage
        = ref $opt{'stage'} eq qw| CODE | ? $opt{'stage'} : sub {return};
    my $with_maps = $opt{'maps'} // TRUE;
    $stage->('reading the disk state');
    my ( $id, $nodes, undef, $definitions )
        = AMOS7::N7FS::Placement::_disk_nodes(%read);
    $stage->('reading the holder records');
    my ( $holders, undef, $status, $checked, $checks, $lapsed )
        = _copies_local(%read);
    $stage->('counting copies');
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

    my %unsure;
    foreach my $name ( sort keys %{$lapsed} ) {
        my $domain = $holders->{$name}{'domain'};
        $unsure{$ARG}{$domain} = TRUE
            foreach grep { exists $nodes->{$ARG} } keys %{ $lapsed->{$name} };
    }

    my %domains;
    push @{ $domains{ $holders->{$ARG}{'domain'} } }, $ARG
        foreach keys %{$holders};
    $stage->('building the signed maps') if $with_maps;
    my @global_places
        = $with_maps
        ? map { _place_map( $root, \%actual, $domains{$ARG}, undef ) }
        sort keys %domains
        : ();
    @global_places = ( _place_map( $root, \%actual, [], undef ) )
        if $with_maps and not @global_places;

    my %categories;
    foreach my $category ( sort keys %members ) {
        $categories{$category}
            = _category_counts( $nodes, $members{$category},
            $have{$category}, \%unsure,
            $definitions->{$category}{'copies'} // 1 );
        next if not $with_maps;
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
        $categories{$category} = {
            %{ $categories{$category} },
            qw| map |           => merge_maps(@places),
            qw| balance |       => balance( \@places, $should ),
            qw| place_maps |    => \%place_maps,
            qw| place_balance | => {
                map { $ARG => balance( [ $place_maps{$ARG} ], $should ) }
                sort keys %place_maps
            },
        };
    }
    $stage->('reading names and sizes') if $opt{'index'};
    my $pieces
        = $opt{'index'}
        ? _index_pieces(
        \%opt,        $nodes,     \%members, \%have, \%unsure,
        $definitions, $disk_root, $disk,     $host_dir
        )
        : [];
    return {
        qw| disk |       => $disk,
        qw| holders |    => $holders,
        qw| categories | => \%categories,
        qw| checks |     => $checks,
        $with_maps ? ( qw| map | => merge_maps(@global_places) ) : (),
        qw| pieces | => $pieces,
        qw| places | => [ sort keys %domains ],
    };
}

1;

#,,,.,...,..,,,,,,,,,,,.,,.,,,,,,,...,...,...,..,,...,...,...,.,,,,,,,,,,,.,,,
#EBH7KUT3NUTWPDZHGNPNHSCGNYWHTZYWRKEOY56RUBODNC6NJQNO44NHAVACVL6NN6GM57IBXTWKK
#\\\|25PBBUSV6IQNQHFWG4UC2B2W67YTKCMCRM5ZKVDGTL2Q23KQ6QB \ / AMOS7 \ YOURUM ::
#\[7]5RVX3SG5CPA67PVY6Y53R65JGUN4RS25IBXNFSLAGJLKQ6FWI6BQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
