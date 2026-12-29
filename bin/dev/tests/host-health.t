#!/usr/bin/env perl

## host-health, brief 122 : v7-zenki.health.areas over a stubbed v7-zenki ##
## state, the plain face of v7-zenki.cmd.host-health, failed starts from  ##
## v7-zenki.zenka.change_status, the console-note caller from the cube    ##
## caller field                                                           ##

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

our ( %data, %code );
use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::Console::Notes     ();

binmode( Test::More->builder->$ARG, ':encoding(UTF-8)' )
    for qw| output failure_output todo_output |;

sub compile_module {
    my $name = shift;
    open( my $fh, '<:encoding(UTF-8)', "$root/src/$name" ) or die $OS_ERROR;
    my $src = join( '', <$fh> );
    close($fh);
    my $perl = p7_syntax__translate($src);
    my $head
        = $name =~ m|\.cmd\.|
        ? 'my $call = ref $ARG[0] eq q|HASH| ? $ARG[0] : { args => $ARG[0] };'
        : '';
    $code{$name} = eval "no bytes; sub { $head\n# line 1 \"$name\"\n$perl\n}"
        // die "compile $name : $EVAL_ERROR";
}

compile_module($ARG) for qw| v7-zenki.health.areas v7-zenki.cmd.host-health
    v7-zenki.zenka.change_status |;

my $tmp = tempdir( CLEANUP => 1 );
my $now = 1_000_000;

## runtime stubs ##
my %enabled = map { $ARG => TRUE } qw| cube p7-log httpd system tts |;
my @pactl;
my $pulse_answer = TRUE;
my $selection = { 'server' => 'unix:/mnt/wslg/PulseServer', 'wslg' => TRUE };
$code{'base.time'}             = sub {$now};
$code{'zenka.is_enabled'}      = sub { $enabled{ $ARG[0] } };
$code{'base.cfg_bool'}         = sub { ( $ARG[0] // '' ) =~ m{^(yes|1|5)$} };
$code{'base.perlmod.autoload'} = sub {TRUE};
$code{'pulse.wsl.select_server'} = sub {
    my $args = shift;
    return { 'server' => $args->{'explicit'}, 'explicit' => TRUE }
        if length( $args->{'explicit'} // '' );
    return $selection;
};
$code{'base.exec.with_timeout'} = sub {
    push @pactl, $ENV{'PULSE_SERVER'};
    return $pulse_answer ? "Server Name: pulseaudio\n" : undef;
};
$code{'chk-sum.bmw.filesum'} = sub {
    my $path = $ARG[1];
    open( my $fh, '<', $path ) or return '';
    my $text = join '', <$fh>;
    return 'SUM' . length $text;
};
$code{'v7-zenki.bin_p7c_comp_chksum'} = sub {
    my ( $bin, $sum ) = @ARG;
    open( my $fh, '<', $bin ) or return 0;
    return index( join( '', <$fh> ), $sum ) >= 0 ? 1 : 0;
};
$code{'v7-zenki.bin_p7r_comp_chksum'} = $code{'v7-zenki.bin_p7c_comp_chksum'};

## a source + a binary that carries its checksum ##
mkdir "$tmp/bin";
sub spew { open( my $fh, '>', $ARG[0] ) or die; print $fh $ARG[1]; close $fh }
spew( "$tmp/bin/p7c.c", 'int main(){}' );
spew( "$tmp/p7c",       'ELF...SUM12...' );
chmod 0755, "$tmp/p7c";
$data{'system'}{'root_path'}                = $tmp;
$data{'system'}{'bin_p7c_src_path'}         = 'bin/p7c.c';
$data{'v7-zenki'}{'cfg'}{'install_bin_p7c'} = 'yes';
$data{'v7-zenki'}{'cfg'}{'p7c_bin_path'}    = "$tmp/p7c";
$data{'v7-zenki'}{'cfg'}{'install_bin_p7r'} = 'no';

## all clear : always-on connected, no marks, no failed starts ##
$data{'v7-zenki'}{'zenka'}{'autostart'}
    = { map { $ARG => { 'job' => 1 } } qw| cube p7-log httpd system | };
$data{'v7-zenki'}{'online-zenki'}
    = { map { $ARG => 1 } qw| cube p7-log httpd system | };
$data{'v7-zenki'}{'zenka'}{'manually_stopped'} = {};
$data{'v7-zenki'}{'zenka'}{'hold'}             = {};

my $is_wsl = -e '/proc/sys/fs/binfmt_misc/WSLInterop';

sub by_area {
    return { map { $ARG->{'area'} => $ARG } $ARG[0]->@* };
}

my $areas = by_area( $code{'v7-zenki.health.areas'}->() );
ok( !$areas->{'always-on'}{'look'}, 'always-on : all connected' );
is( $areas->{'always-on'}{'line'}, '4 \ 4 connected', 'always-on line' );
ok( !$areas->{'marks'}{'look'},  'marks : none' );
ok( !$areas->{'failed'}{'look'}, 'failed : none' );
ok( !$areas->{'p7c'}{'look'},    'p7c : current' );
is( $areas->{'p7c'}{'line'}, 'built from the current source', 'p7c line' );
ok( !exists $areas->{'p-7-r'}, 'p-7-r : not installed by cfg, no area' );
is( exists $areas->{'sound'} ? 1 : 0,
    $is_wsl                  ? 1 : 0,
    'sound : only on wsl without an explicit server'
);

my $text = $code{'v7-zenki.cmd.host-health'}->('')->{'data'};
like( $text, qr|^: ok : all clear : \d areas\n|,
    'summary : all clear first' );
unlike( $text, qr|\bcube\b|, 'ok areas carry no names' );
like(
    $code{'v7-zenki.cmd.host-health'}->('names=1')->{'data'},
    qr|^: ok   : always-on : 4 \\ 4 connected$|m,
    'names=1 : the ok area line, no missing names'
);

## something to look at ##
delete $data{'v7-zenki'}{'online-zenki'}{'httpd'};
$data{'v7-zenki'}{'zenka'}{'manually_stopped'}{'calc'} = $now - 50;
$data{'v7-zenki'}{'zenka'}{'hold'}{'tts'}     = { 'until' => 0 };
$data{'v7-zenki'}{'zenka'}{'hold'}{'old'}     = { 'until' => $now - 1 };
$data{'v7-zenki'}{'zenka'}{'hold'}{'weather'} = { 'until' => $now + 60 };
spew( "$tmp/bin/p7c.c", 'int main(){ return 1; }' );

## failed starts : starting -> error recorded, online -> error not ##
$code{'v7-zenki.calc_prefix_lengths'}  = sub {TRUE};
$code{'v7-zenki.handler.zenka_status'} = sub {
    $data{'v7-zenki'}{'zenka'}{'instance'}{ $ARG[0] }{'status'} = $ARG[1];
};
$data{'v7-zenki'}{'zenka'}{'instance'} = {
    1 => { 'zenka_name' => 'httpd',   'status' => 'starting' },
    2 => { 'zenka_name' => 'weather', 'status' => 'online' },
};
$code{'v7-zenki.zenka.change_status'}->( 1, 'error' );
$code{'v7-zenki.zenka.change_status'}->( 2, 'error' );
$data{'v7-zenki'}{'zenka'}{'instance'}{1}{'status'} = 'starting';
$code{'v7-zenki.zenka.change_status'}->( 1, 'error' );
is_deeply( [ sort keys $data{'v7-zenki'}{'health'}{'failed_starts'}->%* ],
    ['httpd'], 'failed starts : only the start that failed' );
is( $data{'v7-zenki'}{'health'}{'failed_starts'}{'httpd'}{'count'},
    2, 'failed starts : counted' );

$areas = by_area( $code{'v7-zenki.health.areas'}->() );
ok( $areas->{'always-on'}{'look'}, 'always-on : one missing' );
is_deeply( $areas->{'always-on'}{'names'},
    ['httpd'], 'always-on : the name' );
is_deeply(
    $areas->{'marks'}{'names'},
    [qw| calc:mark tts:hold weather:hold |],
    'marks : an expired hold is no mark'
);
is_deeply( $areas->{'failed'}{'names'},
    ['httpd:2'], 'failed : name + count' );
ok( $areas->{'p7c'}{'look'}, 'p7c : older than the source' );

$text = $code{'v7-zenki.cmd.host-health'}->('')->{'data'};
like(
    $text,
    qr|^: look : 4 of \d areas need a look\n|,
    'summary : the count'
);
like(
    $text,
    qr|^: look : always-on : 3 \\ 4 connected : httpd$|m,
    'always-on line with the missing name'
);
like( $text, qr|^: look : p7c +: older than the source|m, 'p7c line' );
unlike( $text, qr| ; |, 'no semicolon separators' );

## sound : an explicit server is probed with that server ##
$data{'v7-zenki'}{'cfg'}{'health'}{'pulse_server'} = 'tcp:192.0.2.1:4713';
@pactl                                             = ();
$pulse_answer                                      = FALSE;
$areas = by_area( $code{'v7-zenki.health.areas'}->() );
ok( $areas->{'sound'}{'look'}, 'sound : no answer needs a look' );
is_deeply( \@pactl, ['tcp:192.0.2.1:4713'],
    'sound : the explicit server probed' );
$pulse_answer = TRUE;
$areas        = by_area( $code{'v7-zenki.health.areas'}->() );
is( $areas->{'sound'}{'line'},
    'tcp:192.0.2.1:4713 answers',
    'sound : answers'
);

## the console-note caller : the cube caller field, cube without it ##
{
    require AMOS7::NTIME;
    my $var = tempdir( CLEANUP => 1 );
    my $log = "$var/console.ABCDEFG";
    spew( $log, "x\n" );
    $data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $var;
    $data{'system'}{'zenka'}{'name'}                = 'v7-zenki';
    $data{'v7-zenki'}{'stdout_log'}{'path'}         = $log;
    $code{'base.perlmod.load'}   = sub { eval "require $ARG[0]"; TRUE };
    $code{'base.perlmod.loaded'} = sub {TRUE};
    $code{'base.path-set-up.check-zenka-paths'} = sub {
        mkdir("$var/v7-zenki");
        mkdir("$var/v7-zenki/$ARG[4]");
        return TRUE;
    };
    $code{'base.session.user'} = sub {'cube'};
    my $tick = 0;
    $code{'base.ntime.b32'}
        = sub { AMOS7::NTIME::ntime_to_b32( 2_000_000 + $tick++ ) };
    $code{'base.log.forced_console'} = sub {TRUE};
    $code{'base.logs'}               = sub {TRUE};
    $code{'base.str.os_err'}         = sub {"$OS_ERROR"};
    compile_module($ARG)
        for qw| v7-zenki.console-notes.store v7-zenki.cmd.console-note |;

    sub caller_of {
        my $id    = shift;
        my $notes = $code{'v7-zenki.console-notes.store'}->('load');
        my $note  = AMOS7::Console::Notes::find_note( $notes, $id ) // {};
        return $note->{'caller'};
    }
    my $r = $code{'v7-zenki.cmd.console-note'}->(
        {   args        => 'routed a routed note',
            session_id  => 'x',
            cube_caller => { name => 'unix-taeki', sid => 7, cmd_id => 1 }
        }
    );
    my ($id) = $r->{'data'} =~ m|^: note : ([A-Z2-7]+) :|;
    is( caller_of($id), 'unix-taeki', 'console-note : the routed caller' );

    $r = $code{'v7-zenki.cmd.console-note'}
        ->( { args => 'agent=claude plain no field', session_id => 'x' } );
    ($id) = $r->{'data'} =~ m|^: note : ([A-Z2-7]+) :|;
    is( caller_of($id), 'cube:agent:claude',
        'console-note : no field, cube' );

    $r = $code{'v7-zenki.cmd.console-note'}->(
        {   args        => 'bad a bad field',
            session_id  => 'x',
            cube_caller => { name => 'a b' }
        }
    );
    ($id) = $r->{'data'} =~ m|^: note : ([A-Z2-7]+) :|;
    is( caller_of($id), 'cube', 'console-note : a malformed field ignored' );
}

done_testing();

#,,..,,,,,...,,,,,,.,,...,...,.,,,,,.,.,,,,..,..,,...,..,,.,,,,.,,,..,,,,,,,,,
#WEOFIRIWGK2CDEXKWUJZS6OCZVETAGGK2JNPR6KSQWDA432HEUQ7JFOFZ4DI7QD3PCLCCNCDBKZDC
#\\\|UCHYWHQFHHMOY6JLWJXII5R5JDCDJCXKSW6OUR4O3AJBJZBQRHN \ / AMOS7 \ YOURUM ::
#\[7]CRL4GL5NSWCJG26X6PB44GCR5X4PQYJPOTVPWI32QWCQYMPXZUBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
