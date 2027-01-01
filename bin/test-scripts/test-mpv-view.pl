#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use bytes      ();
use FindBin    qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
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

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

## mpv.view : data beside the media is used, else the audio zenka makes it ##

my ( @sent, @asked, @answered );
my $reachable = TRUE;
$code{'mpv.send_command'}        = sub { push @sent,     [@ARG] };
$code{'base.callback.cmd_reply'} = sub { push @answered, [@ARG] };
$code{'protocol-7.route-send'}   = sub {
    push @asked, shift;
    return $reachable;
};
load_module($ARG) foreach qw| mpv.cmd.view mpv.view.load mpv.view.reply |;

my $dir  = tempdir( 'CLEANUP' => 1 );
my $file = sub {
    my $path = File::Spec->catfile( $dir, shift );
    open my $fh, '>', $path or die "cannot write $path : $OS_ERROR";
    print {$fh} qw| x |;
    close $fh;
    return $path;
};
my $view = sub {
    $call = { 'args' => shift, 'reply_id' => shift };
    @sent = @asked = @answered = ();
    return $code{'mpv.cmd.view'}->();
};
my $shown = sub {
    my $path = shift;
    return
        scalar grep { $ARG->[0] eq 'loadfile' and $ARG->[1] eq $path } @sent;
};
$data{'system'}{'root_path'} = $root;
$data{'mpv'}{'reply_ids'}    = [];

my $with = $file->('with.mp3');
$file->('with.disc');
my $without = $file->('with out.mp3');

my $reply = $view->( "disc $with", 1 );
ok( $reply->{'mode'} eq 'deferred' && $shown->($with) && !@asked,
    'data beside the media : shown at once' );

$reply = $view->( "disc $without", 2 );
ok( $reply->{'mode'} eq 'deferred' && !@sent && @asked == 1,
    'no data : asked for, nothing is played yet'
);
ok( $asked[0]{'command'} eq 'audio.mix-disc'
        && $asked[0]{'call_args'}{'args'} eq $without,
    'the audio zenka gets the path of the media'
);
my $params = $asked[0]{'reply'}{'params'};
my $made   = $file->('made.disc');
my $answer = sub {
    @sent = @answered = ();
    $code{'mpv.view.reply'}->(
        {   'cmd'       => shift,
            'call_args' => { 'args' => shift },
            'params'    => $params
        }
    );
};
$answer->( 'TRUE', $made );
ok( $shown->($without)
        && $sent[0][-1] eq "p7-view-disc-data=$made"
        && $data{'mpv'}{'reply_ids'}[-1] == 2,
    'its answer is shown, for the one who asked'
);

$answer->( 'FALSE', "not readable : $without" );
ok( !@sent
        && $answered[0][0] == 2
        && $answered[0][1]{'mode'} eq 'false'
        && $answered[0][1]{'data'} =~ m{not readable},
    'a refusal is passed on with its reason'
);
$answer->( 'TRUE', "$dir/nowhere.disc" );
ok( !@sent && $answered[0][1]{'mode'} eq 'false', 'missing data is refused' );

$view->( "disc $with", 3 );
$answer->( 'TRUE', $made );
ok( !@sent && $answered[0][1]{'mode'} eq 'false',
    'a later view is not replaced by an earlier one'
);

$reachable = FALSE;
$reply     = $view->( "disc $without", 4 );
ok( $reply->{'mode'} eq 'false', 'audio zenka out of reach : said so' );

say "mpv view : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,.,,,,.,,.,.,,.,,,.,,..,,.,.,...,..,,,,,,..,,...,...,,.,,..,,.,.,..,,..,,
#5PPVOWZSB5GBTVM6ZVAPKGRY7FSDUB6S7U5ZAXJKZQ6XVSK44AEWKQB4EORGGJS2IRWNNCXUPULYE
#\\\|44SMMZJMZOHZSQ2FSHDC6W5H7UPU3XSVXRC35N7CRZZQ3W2NHW7 \ / AMOS7 \ YOURUM ::
#\[7]4ZLAONUOUIYDIS5P2URJGQ4P5NKCU4HCRT46NL6HOBDNTU7ALODQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
