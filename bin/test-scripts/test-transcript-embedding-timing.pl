#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use Digest::BMW;
use File::Copy qw| copy |;
use File::Spec;
use File::Temp  qw| tempdir |;
use FindBin     qw| $RealBin |;
use Time::HiRes qw| time |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    $main::root_path = $root;
    unshift @INC, "$root/data/lib-path/pm";
}

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = $main::root_path;
our %code;
our %data;

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $at = 0; $at < @segments; $at += 2 ) {
        $segments[$at] = translate_code( $segments[$at] );
    }
    my $sub = eval "sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

require AMOS7::CHKSUM;
require Crypt::Misc;
require IO::Compress::Xz;
require IO::Uncompress::UnXz;
$code{'base.assert.harmony'}   = sub {TRUE};
$code{'base.perlmod.autoload'} = sub {TRUE};
$code{'base32.encode'}         = sub { Crypt::Misc::encode_b32r( $_[0] ) };
$code{'base32.decode'}         = sub { Crypt::Misc::decode_b32r( $_[0] ) };
$code{'chk-sum.amos'}          = sub { AMOS7::CHKSUM::amos_chksum( \$_[0] ) };
$code{'chk-sum.bmw.strsum'}    = sub {
    my $bmw = Digest::BMW->new(256);
    $bmw->add( ref $_[0] eq 'SCALAR' ? ${ $_[0] } : $_[0] );
    return Crypt::Misc::encode_b32r( $bmw->digest );
};
$code{'file.read'} = sub {
    open my $fh, '<:encoding(UTF-8)', $_[0] or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $body = <$fh>;
    close $fh;
    return $body;
};
$code{'file.write'} = sub {
    open my $fh, '>:encoding(UTF-8)', $_[0] or return FALSE;
    print {$fh} $_[1];
    close $fh or return FALSE;
    return TRUE;
};

load_module($ARG) for qw| base.format.inline-nested.encode
    base.format.inline-nested.decode media.transcript.path
    media.transcript.decode media.transcript.windows media.transcript.files
    media.transcript.pack media.transcript.unpack
    media.transcript.embeddings.path media.transcript.embeddings.encode
    media.transcript.embeddings.decode media.transcript.embeddings
    media.transcript.embeddings.save media.transcript.embeddings.vec.path
    media.transcript.embeddings.vec.read media.transcript.embeddings.vec.save
    acquire.embed.response acquire.embed.start |;
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};

my $source_dir = shift // '/var/protocol-7/acquire/transcripts';
my ( $source, $transcript );
if ( $source_dir eq qw| --live-id | ) {
    my $id = shift // die "expected a native transcript id\n";
    die "invalid native transcript id\n" if $id !~ m{^[A-Z2-7]+$};
    open my $fh, '-|:encoding(UTF-8)', 'p7c', 'acquire.transcript-text', $id
        or die "cannot read stored transcript : $OS_ERROR\n";
    my @segments;
    while ( my $line = <$fh> ) {
        chomp $line;
        next
            if $line
            !~ m{^\[ (\d+):(\d+):(\d+\.\d+) - (\d+):(\d+):(\d+\.\d+) \] (.*)$};
        push @segments,
            {
            'start' => $1 * 3600 + $2 * 60 + $3,
            'end'   => $4 * 3600 + $5 * 60 + $6,
            'text'  => $7
            };
    }
    close $fh or die "stored transcript command failed\n";
    $transcript = { 'id' => $id, 'segments' => \@segments };
    $source     = "acquire.transcript-text $id";
} else {
    my @files = $code{'media.transcript.files'}->($source_dir);
    die "no stored transcripts readable under $source_dir\n" if not @files;
    $source = shift // $files[0];
    my $body = $code{'media.transcript.unpack'}->($source)
        // die "cannot unpack $source\n";
    $transcript = $code{'media.transcript.decode'}->($body)
        // die "cannot decode $source\n";
}
my @source_windows = $code{'media.transcript.windows'}->($transcript);
die "transcript has no windows\n" if not @source_windows;

my $tmp = tempdir( 'p7-embedding-timing-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
$data{'acquire'}{'transcripts_path'} = $tmp;
if ( $source_dir ne qw| --live-id | ) {
    my $target = $code{'media.transcript.path'}->( $transcript->{'id'} );
    copy( $source, $target ) or die "cannot copy transcript : $OS_ERROR\n";
}

printf "source : %s\nsegments : %d\nwindows : %d\nvector floats : 1024\n",
    $source, scalar @{ $transcript->{'segments'} }, scalar @source_windows;
print "batch  windows  encode_s  regex_s  save_s  total_s\n";
my @windows;
my ( $encode_total, $regex_total, $save_total ) = ( 0, 0, 0 );
my $started = time;
for ( my $next = 0; $next < @source_windows; $next += 4 ) {
    my $last = $next + 3;
    $last = $#source_windows if $last > $#source_windows;
    my @batch = map {
        +{  'start'  => $source_windows[$ARG]->{'start'},
            'end'    => $source_windows[$ARG]->{'end'},
            'vector' => [ map { ( $ARG % 1024 ) / 1024 } 0 .. 1023 ]
        }
    } $next .. $last;
    push @windows, @batch;
    my $complete = $last == $#source_windows;
    my $record   = {
        'id'      => $transcript->{'id'},
        'model'   => 'bge-m3',
        'windows' => $complete ? \@windows : \@batch
    };
    my $at      = time;
    my $encoded = $code{'media.transcript.embeddings.encode'}->($record)
        // die "encoding failed\n";
    my $encoded_at = time;
    my $regex_at   = $encoded_at;

    foreach my $window (@batch) {
        grep { !defined $ARG or $ARG !~ m{^-?\d+(?:\.\d+)?(?:e[+-]?\d+)?$}i }
            @{ $window->{'vector'} };
    }
    my $checked_at = time;
    my $saved
        = $code{'media.transcript.embeddings.save'}->( $record, $complete )
        or die "save failed\n";
    my $saved_at = time;
    my $stored = $code{'media.transcript.embeddings'}->( $transcript->{'id'} )
        // die "stored embeddings could not be read\n";
    die "stored window count does not match the saved batches\n"
        if @{ $stored->{'windows'} } != @windows;
    $encode_total += $encoded_at - $at;
    $regex_total  += $checked_at - $regex_at;
    $save_total   += $saved_at - $checked_at;
    printf "%5d  %7d  %8.4f  %7.4f  %6.4f  %7.4f\n", int( $next / 4 ) + 1,
        scalar @windows, $encoded_at - $at, $checked_at - $regex_at,
        $saved_at - $checked_at, $saved_at - $at;
}
printf
    "total : encode %.4f s : regex %.4f s : save %.4f s : all %.4f s\n",
    $encode_total, $regex_total, $save_total, time - $started;
printf "final bytes : encoded %d : stored %d\n",
    length(
    $code{'media.transcript.embeddings.encode'}->(
        {   'id'      => $transcript->{'id'},
            'model'   => 'bge-m3',
            'windows' => \@windows
        }
    )
    ),
    -s $code{'media.transcript.embeddings.path'}->( $transcript->{'id'} );

require JSON::PP;
$code{'format.json.decode'}    = sub { JSON::PP::decode_json( $_[0] ) };
$code{'acquire.embed.model'}   = sub {'bge-m3'};
$code{'acquire.backfill.idle'} = sub {TRUE};
$code{'base.cfg_bool'}         = sub { return $_[0] ? TRUE : FALSE };
$code{'media.transcript.read'} = sub {$transcript};
$code{'acquire.embed.lease'}   = sub {TRUE};
$code{'acquire.embed.request'} = sub {TRUE};
$code{'acquire.embed.finish'}  = sub {
    my $reason = shift;
    delete $data{'acquire'}{'embed'}{'job'};
    die "simulated response failed : $reason\n" if $reason ne 'done';
    return TRUE;
};
my $final_path
    = $code{'media.transcript.embeddings.path'}->( $transcript->{'id'} );
my $partial_path = $final_path =~ s{\.7xz$}{.p7}r;
unlink $final_path, $partial_path;
my $next = 0;
while ( $next < @source_windows ) {
    my $last = $next + 3;
    $last = $#source_windows if $last > $#source_windows;
    my @data;
    for my $at ( $next .. $last ) {
        push @data,
            {
            'index'     => $at - $next,
            'embedding' => [ map { ( $ARG % 1024 ) / 1024 } 0 .. 1023 ]
            };
    }
    $data{'acquire'}{'embed'}{'job'} = {
        'id'      => $transcript->{'id'},
        'model'   => 'bge-m3',
        'source'  => \@source_windows,
        'windows' => [],
        'next'    => $next,
        'pending' => scalar @data,
        'retries' => 0
        }
        if not defined $data{'acquire'}{'embed'}{'job'};
    $data{'acquire'}{'embed'}{'job'}{'pending'} = scalar @data;
    $code{'acquire.embed.response'}->(
        {   'ok'   => TRUE,
            'body' => JSON::PP::encode_json( { 'data' => \@data } )
        }
    );
    $next = $last + 1;
    if ( $next == 8 ) {
        $code{'acquire.embed.start'}->( $transcript->{'id'} );
        my $job = $data{'acquire'}{'embed'}{'job'};
        die "restart did not resume after the partial batches\n"
            if $job->{'next'} != 8
            or @{ $job->{'windows'} } != 8;
        print "resume : 8 windows restored after the second batch\n";
    }
}
die "simulated responses did not finalize the transcript\n"
    if not -f $final_path or -f $partial_path;
print "response : partial batches resumed and finalized successfully\n";

#,,.,,,.,,,,,,..,,.,,,,..,..,,..,,,.,,,,,.,.,,,..,,...,...,..,,.,,,.,,,.,,,.,

#,,,,,,.,,,.,,,,,,...,,,,,..,,,..,...,,.,,,,,,..,,...,..,,,.,,,..,...,,,.,...,
#Y2UT53Y2IWXVJY75XAIAS6UKPQXTHJLXFOXZ4JE6LF4BV3FP7USLEMYATHT4KKACPK2LK6ZVE3OX4
#\\\|YA23KHGJI3RUIGR276YTZZCNS6ARFIOIKEPPRHDUZFX5OX6FKZO \ / AMOS7 \ YOURUM ::
#\[7]U3NT4GDJJVJ3JS7LINPK3P3TWYR43BFHGTKEWUZDQYCJX46NKKCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
