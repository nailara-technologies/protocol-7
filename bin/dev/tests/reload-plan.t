#!/usr/bin/env perl

## brief 120 : bin/dev/reload-plan, the pure parts -- the decision table, a ##
## stopped zenka is never reloaded, central zenki are never applied, a      ##
## range with only docs is nothing. no git, no p7c, no dep-graph            ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

my $root = abs_path( catfile( $RealBin, qw| .. .. .. | ) );
require( catfile( $root, qw| bin dev reload-plan | ) );

use constant TRUE  => 5;
use constant FALSE => 0;

## the decision table ##
my @table = (
    [ qw| httpd |,    TRUE,  FALSE, FALSE, qw| running reload | ],
    [ qw| httpd |,    TRUE,  TRUE,  FALSE, qw| running restart | ],
    [ qw| httpd |,    TRUE,  FALSE, TRUE,  qw| running config | ],
    [ qw| httpd |,    FALSE, FALSE, FALSE, qw| stopped nothing | ],
    [ qw| httpd |,    FALSE, TRUE,  FALSE, qw| stopped nothing | ],
    [ qw| cube |,     TRUE,  FALSE, FALSE, qw| central nothing | ],
    [ qw| v7-zenki |, TRUE,  TRUE,  FALSE, qw| central nothing | ],
);

foreach my $case (@table) {
    my ( $zenka, $running, $restart, $cfg_only, $class, $action ) = @{$case};
    my $got = main::decide( $zenka, $running, $restart, $cfg_only );
    is( "$got->{'class'} $got->{'action'}",
        "$class $action",
        "decide $zenka r=$running s=$restart c=$cfg_only"
    );
}

## path classes ##
is( main::classify_path('src/httpd.http_get')->{'kind'}, 'sub',    'src' );
is( main::classify_path('data/md/x.md')->{'kind'},       'none',   'doc' );
is( main::classify_path('bin/c_src/p7c.c')->{'kind'},    'binary', 'p7c' );
is( main::classify_path('cfg/zenki/httpd/zenka.v7')->{'restart'},
    TRUE, 'zenka.v7 restarts' );
is( main::classify_path('cfg/zenki/httpd/access.usr')->{'restart'},
    FALSE, 'access cfg reloads config' );
ok( main::is_restart_sub('httpd.init_code'), 'init_code restarts' );
ok( !main::is_restart_sub('httpd.http_get'), 'plain sub reloads' );

## a range with only docs = nothing ##
{
    my $input = main::collect(qw| data/md/a.md README.md data/scratchpad/b |);
    my $rows  = main::build_plan( $input, [], [], {} );
    is( scalar @{$rows},               0, 'docs only : no zenka' );
    is( scalar @{ $input->{'notes'} }, 0, 'docs only : no notes' );
    like(
        main::summary_line( 'r', 3, $rows ),
        qr|nothing to do|,
        'docs only : summary says nothing'
    );
}

## the whole plan : stopped never reloaded, central never acted on ##
{
    my $input = main::collect(
        qw| src/base.x src/httpd.init_code cfg/zenki/weather/zenka.v7
            cfg/zenki/calc/access.usr bin/c_src/p7c.c |
    );
    my $rows = main::build_plan( $input, [qw| cube httpd mpv tts calc |],
        [qw| httpd |], { map { $ARG => TRUE } qw| cube httpd mpv calc | } );
    my %by = map { $ARG->{'zenka'} => $ARG } @{$rows};
    is( $by{'cube'}->{'class'},    'central', 'cube central' );
    is( $by{'httpd'}->{'action'},  'restart', 'init_code -> restart' );
    is( $by{'mpv'}->{'action'},    'reload',  'src -> reload' );
    is( $by{'tts'}->{'action'},    'nothing', 'stopped -> nothing' );
    is( $by{'weather'}->{'class'}, 'stopped', 'stopped zcfg -> stopped' );
    is( $by{'calc'}->{'action'},
        'reload', 'src + non-start cfg -> reload [ reload covers config ]' );

    foreach my $row ( @{$rows} ) {
        my $cmd = main::action_command( $row->{'zenka'}, $row->{'action'} );
        ok( !defined $cmd, "no command for $row->{'zenka'}" )
            if $row->{'class'} ne 'running';
    }
    is_deeply( $input->{'notes'},
        ['p7c binary : installed at the next v7-zenki start'],
        'p7c note' );
}

## cfg-only change of a running zenka -> reload config ##
{
    my $input = main::collect(qw| cfg/zenki/calc/access.usr |);
    my $rows  = main::build_plan( $input, [], [], { calc => TRUE } );
    is( $rows->[0]->{'action'}, 'config', 'cfg only -> reload config' );
}

## apply never touches stopped \ central : nothing to run ##
{
    no warnings qw| redefine once |;
    my @sent;
    local *main::p7c = sub { push @sent, "@ARG"; return ( '', 0 ) };
    my $rows = [
        { zenka => 'cube', class => 'central', action => 'nothing' },
        { zenka => 'tts',  class => 'stopped', action => 'nothing' },
    ];
    my $out = '';
    {
        open( my $fh, '>', \$out ) or die;
        my $old = select $fh;
        main::apply_rows( $rows, TRUE );
        select $old;
    }
    is( scalar @sent, 0, 'apply : no command for stopped \ central' );

    ## no probe, no -assume-idle : listed, not touched ##
    @sent = ();
    main::apply_rows(
        [ { zenka => 'zz-none', class => 'running', action => 'reload' } ],
        FALSE );
    is( scalar @sent, 0, 'apply : unprobed zenka not touched' );

    ## assume idle : reload, then the presence check ##
    @sent = ();
    main::apply_rows(
        [ { zenka => 'zz-none', class => 'running', action => 'reload' } ],
        TRUE );
    is_deeply(
        \@sent,
        [ 'zz-none.reload', 'v7-zenki.notify_online zz-none' ],
        'apply : reload then presence'
    );
}

## parsers ##
{
    my $sessions = <<'END';
 : usid :.  : protocol :.  : type :.  : mode :.  : uname :.    : since :.
---------------------------------------------------------------------------
  2454350    protocol-7      unix      server        ---           38'28"
  7375145    protocol-7      unix      client     v7-zenki         38'27"
  7950477    protocol-7      unix      client      p7-log          38'22"
END
    is_deeply( [ sort keys %{ main::parse_sessions($sessions) } ],
        [qw| p7-log v7-zenki |], 'list sessions -> running' );
    is_deeply( main::parse_affected("httpd : 2 subs\nmpv [ stored list ]\n"),
        [qw| httpd mpv |], 'affected output' );
    is_deeply( main::parse_affected(':: no zenka reaches x'),
        [], 'no zenka reaches' );
    my $probe = main::parse_busy_cfg("# c\nmpv = mpv.status :: playing\n");
    is( $probe->{'mpv'}->{'busy'}, 'playing', 'busy cfg' );
}

done_testing();

#,,,,,.,.,,.,,,.,,..,,...,.,,,,,,,.,.,.,,,,.,,..,,...,...,,,.,..,,,.,,,..,.,.,
#HGKDLGSJCCE6PS3MEYQUQKHHJDD34RXRRS3TZZPHODPKJXGSJXGGGOASHWLJLMASUKQABIANFN42Q
#\\\|CPIHOQM545VXJBDWVKZW43TSINT7A4YTMJQ5HPYQ7BP5N7EIOPP \ / AMOS7 \ YOURUM ::
#\[7]FNGLQZSUZD3COJJRNAXXLHJ77SEOUQKVT6TNUAVVWDLP3J6E7QCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
