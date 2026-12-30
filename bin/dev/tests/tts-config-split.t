#!/usr/bin/env perl

## brief 129 : parse the original tts value monolith and the split tree  ##
## with the standalone loader grammar, then compare every selected value ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Config::Reader;
use AMOS7::Config::Source::Disk;

{

    package TTSConfigSplit::OldSource;

    use English;

    sub new {
        my ( $class, $disk, $old_lines ) = @ARG;
        return bless { 'disk' => $disk, 'old' => $old_lines }, $class;
    }

    sub exists {
        my ( $self, $name ) = @ARG;
        return 1 if $name eq qw| cfg/zenki/tts/zenka.v7 |;
        return $self->{'disk'}->exists($name);
    }

    sub lines {
        my ( $self, $name ) = @ARG;
        return [ @{ $self->{'old'} } ]
            if $name eq qw| cfg/zenki/tts/zenka.v7 |;
        return $self->{'disk'}->lines($name);
    }

    sub trust {
        my ( $self, $name ) = @ARG;
        return wantarray ? ( 1, 'memory' ) : 1
            if $name eq qw| cfg/zenki/tts/zenka.v7 |;
        return $self->{'disk'}->trust($name);
    }
}

sub read_lines {
    my $path = shift;
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "$path : $OS_ERROR";
    my @lines = <$fh>;
    close($fh);
    return \@lines;
}

sub selected_values {
    my $reader = shift;
    my $all    = $reader->all;
    return {
        map  { $ARG => $all->{$ARG} }
        grep { $ARG =~ m{^(?:tts|base[.]interval)[.]} } keys $all->%*
    };
}

my $top_name = qw| zenki/tts/zenka.v7 |;
my $old_path
    = catfile( $root, qw| bin dev tests data tts-config-split zenka.v7 | );
my $old_lines  = read_lines($old_path);
my $disk       = AMOS7::Config::Source::Disk->new( 'root' => $root );
my $old_source = TTSConfigSplit::OldSource->new( $disk, $old_lines );

my $before = AMOS7::Config::Reader->read( $top_name,
    { 'source' => $old_source, 'host_overlay' => 0 } );
my $after = AMOS7::Config::Reader->read( $top_name,
    { 'root' => $root, 'host_overlay' => 0 } );

is( scalar( () = $before->refused ), 0, 'old config has no refused include' );
is( scalar( () = $after->refused ), 0,
    'split config has no refused include' );

my $before_values = selected_values($before);
my $after_values  = selected_values($after);
is( scalar keys $before_values->%*, 283, 'old selected value count' );
is( scalar keys $after_values->%*,  283, 'split selected value count' );
is_deeply( $after_values, $before_values,
    'all tts and base.interval keys and values are identical' );

my $main_lines = read_lines( catfile( $root, qw| cfg zenki tts zenka.v7 | ) );
is( scalar( grep { $ARG =~ m{^tts[.]cfg[.]} } $main_lines->@* ),
    3, 'zenka.v7 keeps only three own core values' );

foreach my $name (
    qw| tts-player tts-voices speech-config tts-avatar.cfg tts-interval |) {
    ok( -f catfile( $root, 'cfg', 'zenki', 'tts', $name ),
        "split file loaded : $name" );
    ok( scalar( grep { $ARG =~ m{zenki/tts/\Q$name\E} } $main_lines->@* ),
        "zenka.v7 loads $name" );
}

done_testing();

#,,,,,,..,,,,,.,,,,..,,.,,...,,..,.,.,,,.,...,..,,...,..,,..,,,,.,,.,,.,.,,,,,
#RPZL6KVX7RAVVLOMTN6FXF6BADAV43JULOKK5PWV5UNEAHS6QPBA5NYDEQL6KVM2MEV5CWCAHDVFA
#\\\|CAEUF2CFIVOJADCORT7BMM77IU6T3EFT2USLKUU72S2DO65G6KW \ / AMOS7 \ YOURUM ::
#\[7]7RBO4VIRSM2UME7MNARCWXLK7Z2YLOL2KWTZ75IBT5TR6JVGLEBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
