#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## claimed child identity matching [ no live process table required ] ##

use Test::More;
use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
}
use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %code;
our %data;
our $call;
my $current_identity;
my $ancestry = [];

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
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval "sub { ${\(join '', @seg)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

load_module($ARG) for qw| v7-zenki.sub-process.identity_match
    v7-zenki.zenka.cmd.pid-instance v7-zenki.zenka.cmd.instance-name |;
$code{'v7-zenki.instance_ids'}              = sub {7};
$code{'v7-zenki.sub-process.get_children'}  = sub { [@$ancestry] };
$code{'v7-zenki.sub-process.proc_identity'} = sub {$current_identity};

$data{'v7-zenki'}{'zenka'}{'instance'}{7} = {
    'zenka_name' => 'invoke-web',
    'process'    => { 'id' => 100, 'child' => { 4242 => 1 } },
};
$data{'v7-zenki'}{'child'}{4242} = {
    'instance_id'     => 7,
    'child_name'      => 'invokeai',
    'proc_start_time' => '111',
    'proc_cmdline'    => 'invokeai-web --root=/fake',
};
$current_identity = [ '111', 'invokeai-web --root=/fake' ];
local $call = { 'args' => 4242 };
my $reply = $code{'v7-zenki.zenka.cmd.pid-instance'}->();
is( $reply->{'mode'}, 'true',
    'an adopted claimed child matches its instance' );
is( $reply->{'data'}, 7, 'the claimed child returns the owning instance id' );

$current_identity = [ '222', 'invokeai-web --root=/fake' ];
$reply            = $code{'v7-zenki.zenka.cmd.pid-instance'}->();
is( $reply->{'mode'}, 'false', 'a reused pid fails the start-time anchor' );
is( $reply->{'data'},
    'found no matching instance',
    'identity mismatch never falls back to the claim alone'
);

$current_identity = [ '111', 'invokeai-web --root=/fake' ];
delete $data{'v7-zenki'}{'child'}{4242}{'proc_start_time'};
$reply = $code{'v7-zenki.zenka.cmd.pid-instance'}->();
is( $reply->{'mode'}, 'false',
    'a claim without a start time is not trusted' );
$data{'v7-zenki'}{'child'}{4242}{'proc_start_time'} = '111';
$ancestry = [4242];
$reply = $code{'v7-zenki.zenka.cmd.pid-instance'}->();
is( $reply->{'data'}, 7, 'the original ancestry fallback still works' );

$reply = $code{'v7-zenki.zenka.cmd.instance-name'}->();
is( $reply->{'mode'}, 'false',
    'instance-name expects a numeric instance id' );
local $call = { 'args' => 7 };
$reply = $code{'v7-zenki.zenka.cmd.instance-name'}->();
is( $reply->{'data'}, 'invoke-web',
    'instance-name resolves the guard owner' );

done_testing();

#,,,.,,.,,,,,,,,,,,,,,..,,.,,,,..,,,,,.,,,,,.,..,,...,...,.,,,,,,,..,,..,,...,
#U77KAFDD7CWJVTRMULCDVQREYPYMV6P2AYF6IAFWWYRA4YWB3YI2K2JMSGA24RRYWCZZT5FIV4IFM
#\\\|UAGMHLYAELP7SCDVX47ANCU5DEXZ77OPHL4LWHTI7DAM2TI3PEE \ / AMOS7 \ YOURUM ::
#\[7]F5FW6LLR3DOQX4WRMUYO7XYHHQFTBBLYKUEED2OKOZJTEQBOWWDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
