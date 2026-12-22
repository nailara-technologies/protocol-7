#!/usr/bin/perl
## test-kimi-error-cause.pl -- the failure cause kimi_dispatch \ kimi_continue
## \ kimi_check_status put into the reply, from fixture wire \ log files
##
## the helper block of bin/mcp-server-p7 is cut out by its markers and
## evaluated here, nothing is dispatched and no server is started
##
## usage : perl bin/test-scripts/test-kimi-error-cause.pl

use strict;
use warnings;
use English;
use JSON;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use Test::More;

my $root   = $ENV{'PROTOCOL_7_ROOT'} // '/data/projects/protocol-7';
my $server = "$root/bin/mcp-server-p7";

open( my $sfh, '<:encoding(UTF-8)', $server ) or die "no server : $OS_ERROR";
local $INPUT_RECORD_SEPARATOR = undef;
my $src = <$sfh>;
close $sfh;
my ($block)
    = $src
    =~ m{(## \[ begin kimi failure cause \].*?## \[ end kimi failure cause \] ##)}s;
die 'helper block not found' if not defined $block;

our $json = JSON->new->utf8->canonical;
{

    package main;
    use English;
    ## the block calls the server's own $json, the same object kind ##
    my $code = "no strict 'vars'; our \$json; $block\n; 1";
    eval $code or die "block does not compile : $EVAL_ERROR";
}

my $tmp = tempdir( CLEANUP => 1 );

sub make_session {
    my ( $name, $wire_lines, $log_lines ) = @ARG;
    my $dir = "$tmp/$name";
    make_path( "$dir/agents/main", "$dir/logs" );
    open( my $w, '>', "$dir/agents/main/wire.jsonl" ) or die;
    print $w "$ARG\n" for @{$wire_lines};
    close $w;
    open( my $l, '>', "$dir/logs/kimi-code.log" ) or die;
    print $l "$ARG\n" for @{ $log_lines // [] };
    close $l;
    return $dir;
}

sub failed_turn {
    my ($error) = @ARG;
    return $json->encode(
        {   'type'   => 'turn.ended',
            'reason' => 'failed',
            'turnId' => 0,
            ( $error ? ( 'error' => $error ) : () ),
        }
    );
}

my $noise = '{"type":"context.append_loop_event","agentId":"main"}';

## usage limit, 5 hour window, no reset time given ##
my $d = make_session(
    'quota5',
    [   $noise,
        failed_turn(
            {   'code'    => 'provider.api_error',
                'name'    => 'APIProviderQuotaExhaustedError',
                'message' => "You've reached your 5-hour usage limit. Your "
                    . 'quota will reset when the current 5-hour window ends.',
                'details' => { 'statusCode' => 429 },
            }
        ),
    ]
);
my $c = _kimi_failure_cause($d);
like( $c->{'line'}, qr{usage limit \[ 5-hour \]}, 'quota : window named' );
like( $c->{'line'}, qr{window ends},  'quota : no reset time, said so' );
like( $c->{'line'}, qr{http 429},     'quota : status shown' );
like( $c->{'log'},  qr{wire\.jsonl$}, 'quota : log path is the wire file' );
unlike( $c->{'line'}, qr{ ; }, 'no spaced semicolon in reply text' );

## usage limit weekly, with a reset time ##
$d = make_session(
    'quotaweek',
    [   failed_turn(
            {   'code'    => 'provider.api_error',
                'name'    => 'APIProviderQuotaExhaustedError',
                'message' => 'weekly (7-day) usage limit reached. Quota '
                    . 'will reset at 2026-12-23 04:00 UTC.',
                'details' => { 'statusCode' => 429 },
            }
        )
    ]
);
$c = _kimi_failure_cause($d);
like( $c->{'line'}, qr{\[ weekly \]},                'weekly window' );
like( $c->{'line'}, qr{resets 2026-12-23 04:00 UTC}, 'reset time kept' );

## auth ##
$d = make_session(
    'auth',
    [   failed_turn(
            {   'code'    => 'provider.auth_error',
                'name'    => 'OAuthUnauthorizedError',
                'message' => 'No token for kimi-code. Run /login',
                'details' => { 'statusCode' => 401 },
            }
        )
    ]
);
$c = _kimi_failure_cause($d);
like( $c->{'line'}, qr{cause: auth : login needed}, 'auth class' );

## network ##
$d = make_session(
    'net',
    [   failed_turn(
            {   'code'    => 'provider.network_error',
                'name'    => 'APIConnectionError',
                'message' => 'fetch failed ECONNRESET',
                'details' => {},
            }
        )
    ]
);
$c = _kimi_failure_cause($d);
like( $c->{'line'}, qr{cause: network}, 'network class' );

$d = make_session(
    'gateway',
    [   failed_turn(
            {   'code'    => 'provider.api_error',
                'name'    => 'APIStatusError',
                'message' => 'bad gateway',
                'details' => { 'statusCode' => 502 },
            }
        )
    ]
);
like(
    _kimi_failure_cause($d)->{'line'},
    qr{cause: network.*http 502},
    'a 5xx is a provider \ network failure'
);

## session state : internal error, and a turn with no error record at all ##
$d = make_session(
    'internal',
    [   failed_turn(
            {   'code'    => 'internal',
                'name'    => 'Error',
                'message' => 'cannot resume session context',
            }
        )
    ]
);
like(
    _kimi_failure_cause($d)->{'line'},
    qr{cause: session state},
    'internal error is session state'
);

$d = make_session( 'bare', [ $noise, failed_turn(undef) ] );
$c = _kimi_failure_cause($d);
like( $c->{'line'}, qr{session state.*no error record}, 'no error record' );

## no wire error : the session log line is used ##
$d = make_session(
    'logonly',
    [ $noise, failed_turn(undef) ],
    [   '2026-12-22T04:05:00.593Z WARN  llm request failed  turnStep=1.1 '
            . 'model=kimi-code/k3.1-pro errorName=quota_exhausted '
            . 'errorMessage="You\'ve reached your 5-hour usage limit. Quota '
            . 'resets at 09:10." statusCode=429',
    ]
);
$d = make_session(
    'logonly2',
    [$noise],
    [   '2026-12-22T04:05:00.593Z WARN  llm request failed  turnStep=1.1 '
            . 'model=kimi-code/k3.1-pro errorName=quota_exhausted '
            . 'errorMessage="You\'ve reached your 5-hour usage limit. Quota '
            . 'resets at 09:10." statusCode=429',
    ]
);
$c = _kimi_failure_cause($d);
like(
    $c->{'line'},
    qr{usage limit \[ 5-hour \].*resets 09:10},
    'session log fallback with reset time'
);
like( $c->{'log'}, qr{kimi-code\.log$}, 'log fallback names the log' );

## a turn that ended well is no failure, even after an earlier failed one ##
$d = make_session(
    'recovered',
    [   failed_turn( { 'code' => 'internal', 'message' => 'x' } ),
        '{"type":"turn.ended","reason":"completed","turnId":1}',
    ]
);
is( _kimi_failure_cause($d), undef, 'last turn completed : no failure' );

## the shared log as the last resort for a run without a session dir ##
my $shared = "$tmp/shared.log";
open( my $sh, '>', $shared ) or die;
print $sh '2026-12-22T04:15:22.661Z WARN  llm request failed  turnStep=2.1 '
    . 'errorName=quota_exhausted errorMessage="weekly (7-day) usage limit" '
    . "statusCode=429\n";
close $sh;
$c = _kimi_failure_cause( undef, $shared );
like( $c->{'line'}, qr{\[ weekly \]}, 'shared log fallback' );
is( _kimi_failure_cause( undef, undef ), undef, 'nothing known : undef' );

done_testing();

#,,,,,...,,,,,..,,.,.,,.,,,,,,...,..,,.,.,,..,..,,...,...,..,,.,,,,,,,.,.,.,,,
#TYLZNJ7LOFHGOLO4MYLZZRFYBBB4F3TCEEEME24OBQVS746DZB7UUTOQJMY47R2W555U2GYVK3S2W
#\\\|HOOWOE2E5QABRSADNSTKYRG4ZYN4NPZFMASH3GZ4HUSGE7B5GZA \ / AMOS7 \ YOURUM ::
#\[7]EUP7HLOKUC73LXPQVESRGU4JPLSWCUEAYMBUZ37HUPAWH5MOFYAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
