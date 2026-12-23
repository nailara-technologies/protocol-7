#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## routing to an on-demand zenka [ 'client not present' for tts ] : the    ##
## cube starts an on-demand zenka only when v7-zenki registered it         ##
## [ cube.ondemand-zenka add ]. v7-zenki read start.cfg files at init only ##
## : a zenka added later stayed unregistered.  this test compiles the real ##
## modules and drives them with stubs, no zenka started :                  ##
## base.handler.command.route_to_target + base.zenki.ondemand_registered   ##
## v7-zenki.load_new_zenka_startup_cfgs + set_up_ondemand_zenki +          ##
## register_ondemand_zenki                                                 ##

use File::Spec;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

BEGIN {
    $main::root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
}

use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

my $root_path = $main::root_path;

our %data;
our %code;

sub catfile { return File::Spec->catfile(@ARG) }

## module loader : translate p7 syntax, compile as anonymous sub ##

sub translate_code {
    my $code = shift;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    my $sub        = eval "sub { my \$call = \$ARG[0] ; $translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
    return $sub;
}

load_module($_) for qw|
    base.handler.command.route_to_target
    base.zenki.ondemand_registered
    v7-zenki.load_new_zenka_startup_cfgs
    v7-zenki.set_up_ondemand_zenki
    v7-zenki.register_ondemand_zenki
    v7-zenki.init_start_setup
    |;

my $fail_count = 0;

sub check {
    my ( $ok, $label ) = @ARG;
    if   ($ok) { printf "ok   : %s\n", $label }
    else       { printf "FAIL : %s\n", $label; $fail_count++ }
}

## shared stubs ##

my @log_lines;
my @sent;    ## protocol-7.command.send.local calls ##

$code{'base.logs'} = sub {
    my $level = shift;
    if ( $level !~ m|^\d+$| ) { unshift @ARG, $level; $level = 1 }
    my $fmt = shift // '';
    push @log_lines, sprintf $fmt, @ARG;
    return 1;
};
$code{'base.log'}  = $code{'base.logs'};
$code{'base.logt'} = sub { push @log_lines, join ' ', @ARG; 1 };
$code{'base.sprint_t'}
    = sub { my ( $t, $id ) = @ARG; "${id}FALSE client not present\n" };
$code{'base.ntime'}                    = sub {1};
$code{'event.add_timer'}               = sub { return { 'timer' => shift } };
$code{'protocol-7.command.send.local'} = sub { push @sent, shift; 1 };
$code{'base.sort'}  = sub { my $h = shift; sort keys $h->%* };
$code{'base.cnt_s'} = sub { $ARG[0] == 1 ? $ARG[2] : $ARG[1] };

$data{'regex'}{'base'} = {
    'sid'          => qr|^\d{7}$|,
    'sid_str'      => '\d{7}',
    'usr_str'      => '[a-z][a-z0-9\-_]{0,31}',
    'usr_subn_str' => '[a-z][a-z0-9\-_]{0,31}\[[\w\-]+\]',
    'cmd_str'      => '[a-z][\w\-]*',
    'subname'      => '[\w\-]+',
};
$data{'regex'}{'base'}{'subname'} = '[\w\-]+';

##[ 1 : routing decision at the cube ]########################################

sub route {
    my $cmd    = shift;
    my $output = '';
    my $rv     = $code{'base.handler.command.route_to_target'}->(
        {   'id'           => 1234567,
            'user'         => 'taeki',
            'cmd'          => $cmd,
            'cmd_id'       => 7,
            'cmd_id_str'   => '[7] ',
            'call_args'    => {},
            'args_orig'    => '',
            'command_mode' => 1,
            'output'       => \$output,
        }
    );
    return ( $rv, $output );
}

$data{'zenki'}{'virtual'}            = {};
$data{'user'}{'v7-zenki'}{'session'} = { 7705724 => 1 };
$data{'session'}{7705724}{'mode'}    = 'client';

my ( $rv, $out ) = route('tts.status');
check( $out =~ m|client not present|,
    'unregistered on-demand name : client not present' );
check( !@sent, 'unregistered name : no start requested' );

$data{'zenki'}{'virtual'}{3}
    = { 'name' => 'tts', 'type' => 'ondemand', 'queue' => [] };

@sent = ();
( $rv, $out ) = route('tts.status');
my ( $rv2, $out2 ) = route('tts.voices');
check( $out eq '' && $out2 eq '', 'registered name : no FALSE reply' );
check( scalar $data{'zenki'}{'virtual'}{3}{'queue'}->@* == 2,
    'registered name : both commands queued' );
check(
    @sent == 1
        && $sent[0]{'command'} eq 'v7-zenki.start_once'
        && $sent[0]{'call_args'}{'args'} eq 'tts',
    'registered name : exactly one v7-zenki.start_once tts'
);

##[ 2 : v7-zenki picks up a start.cfg added after init ]######################

my $tmp = tempdir( CLEANUP => 1 );
$data{'system'}{'conf_path'} = $tmp;

sub add_zenka_cfg {
    my ( $name, $ondemand ) = @ARG;
    my $dir = File::Spec->catdir( $tmp, 'zenki', $name );
    make_path($dir);
    open my $fh, '>', File::Spec->catfile( $dir, 'start.cfg' ) or die;
    print $fh "dependencies = cube\n";
    print $fh "start.on-demand = 1\n" if $ondemand;
    close $fh;
}

add_zenka_cfg( 'cube',  0 );
add_zenka_cfg( 'early', 1 );

my $v7 = $data{'v7-zenki'} = {};
$v7->{'start_setup'}{'zenki'}{'config'} = {
    'cube'  => { 'dependencies' => 'cube' },
    'early' => { 'start'        => { 'on-demand' => 1 } },
};
$v7->{'start_setup'}{'zenki'}{'startup'}{'start_order'} = ['cube'];
$v7->{'init_state'}{'all_zenki'}                        = [ 'cube', 'early' ];
$v7->{'init_state'}{'start_zenki'}                      = ['cube'];
$v7->{'zenka'}{'instance'}{1} = { 'is-cube' => 1, 'root_sid' => 1417577 };
$v7->{'registered_at_cube'}   = { 'early' => TRUE };
$v7->{'registered_at_cube_seeded'} = TRUE;

my %disabled = ( 'offzen' => 1 );
my ( @dep_calls, @autostart );
$code{'zenka.is_disabled'} = sub { $disabled{ $ARG[0] } ? TRUE : FALSE };
$code{'file.slurp'}        = sub {
    my ( $path, $aref ) = @ARG;
    open my $fh, '<', $path or die;
    push $aref->@*, <$fh>;
    close $fh;
};
$code{'base.parse_ncfg_code'} = sub {
    my ( $name, @lines ) = @ARG;
    return [ { 'zenki' => [ { $name => [ grep {m|=|} @lines ] } ] } ];
};
## real init_start_setup : parser \ executor stubs apply 'a.b = v' lines to ##
## the config prefix, every executed prefix is recorded                     ##
my @executed;
$code{'base.parser.config'} = sub {
    my ( $lines, $prefix ) = @ARG;
    return () if ref $lines ne 'ARRAY' or not @{$lines};
    return [ $prefix, [ grep { !ref } $lines->@* ] ];
};
$code{'base.execute_zenka_code'} = sub {
    foreach my $job (@ARG) {
        next if ref $job ne 'ARRAY';
        my ( $prefix, $lines ) = $job->@*;
        push @executed, $prefix;
        my ($name) = $prefix =~ m|\{'([^']+)'\}$| or next;
        foreach my $line ( $lines->@* ) {
            next if $line !~ m|^\s*([\w.-]+)\s*=\s*(\S.*?)\s*$|;
            my ( $key, $value ) = ( $1, $2 );
            my @k = split m|\.|, $key;
            my $ref
                = $data{'v7-zenki'}{'start_setup'}{'zenki'}{'config'}{$name};
            $ref = $ref->{ shift @k } //= {} while @k > 1;
            $ref->{ $k[0] } = $value;
        }
    }
};
$code{'base.code.call_expected'} = sub {1};
$code{'base.mod.exists'}         = sub {1};
$code{'zenka.is_enabled'}        = sub {0};

$code{'v7-zenki.set_up_zenka_dependencies'}
    = sub { push @dep_calls, [@ARG] };
$code{'base.clean_hashref'}       = sub {1};
$code{'v7-zenki.start_count'}     = sub {0};
$code{'v7-zenki.autostart_zenki'} = sub { push @autostart, shift };

@sent = ();
my @added = $code{'v7-zenki.load_new_zenka_startup_cfgs'}->();
check( !@added && !@sent, 'nothing new : nothing loaded, nothing sent' );

{    ## the real tts start.cfg ##
    my $dir = File::Spec->catdir( $tmp, 'zenki', 'tts' );
    make_path($dir);
    open my $in, '<', catfile( $root_path, qw| cfg zenki tts start.cfg | )
        or die;
    open my $out, '>', catfile( $dir, 'start.cfg' ) or die;
    print $out $ARG while <$in>;
    close $in;
    close $out;
}
add_zenka_cfg( 'plain',  0 );
add_zenka_cfg( 'offzen', 1 );
@sent = ();

@added = $code{'v7-zenki.load_new_zenka_startup_cfgs'}->();
check( "@added" eq 'plain tts',
    'new start.cfg files loaded [ disabled one left out ]' );
check( !exists $v7->{'start_setup'}{'zenki'}{'config'}{'offzen'},
    'host-disabled zenka : not in the setup' );
check(
    @dep_calls == 1 && "@{ $dep_calls[0] }" eq 'plain tts',
    'dependency objects only for the new zenki'
);
check(
    "@{ $v7->{'init_state'}{'all_zenki'} }" eq 'cube early plain tts',
    'init state carries the new zenki [ no second setup on reload ]'
);
check(
    "@{ $v7->{'start_setup'}{'zenki'}{'startup'}{'start_order'} }" eq 'cube',
    'known start order kept'
);
check( "@{ $v7->{'ondemand_zenki'} }" eq 'early tts',
    'ondemand list rebuilt in full' );
check(
    !grep( { $ARG !~ m|zenki'\}\{'config'\}\{| } @executed ),
    'globals untouched : only per-zenka config code executed'
);
check(
    (   $v7->{'start_setup'}{'zenki'}{'config'}{'tts'}{'start'}{'on-demand'}
            // ''
    ) eq '1',
    'real tts start.cfg : start.on-demand = 1 in the setup'
);
my @adds = map { $ARG->{'call_args'}{'args'} } @sent;
check( "@adds" eq 'add tts', 'only tts registered at the cube' );

@sent  = ();
@added = $code{'v7-zenki.load_new_zenka_startup_cfgs'}->();
check( !@added && !@sent, 'second pass : no duplicate registration' );

printf "\n%s\n", $fail_count ? "$fail_count FAILED" : 'all ok';
exit( $fail_count ? 1 : 0 );

#,,,,,,,.,.,.,..,,...,,,.,,..,,.,,.,.,,,.,...,..,,...,...,,..,,.,,,,.,,..,...,
#S326G3VHTSW7XTK3BWVMSL76OXVHFWXGSV7CUSHZJAGVPE3E24FHOUDGAGULZ3ZQYDMPGFKXVSUQ4
#\\\|DYB5EBVEFH7XCLOMBEXSO7C3DAWGSNZMMGZ43FCN64D4WPTTNXC \ / AMOS7 \ YOURUM ::
#\[7]QTGF5ZKR64ZSFX7ZCOZ5X6FY2RV3QHWP7SSUP5CXQ7BRUSBJ6UDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
