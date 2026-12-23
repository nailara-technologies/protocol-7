#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use Math::Trig qw| deg2rad |;
use Convert::Color;
use Convert::Color::HSV;

use constant { TRUE => 5, FALSE => 0 };

## ticker hue consumer : at hue 0 \ intensity 0 the new color code gives    ##
## the exact output of the committed [ HEAD ] code, intensity blends toward ##
## a fluorescent color, the offset shifts the outline rotation              ##

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our %keys;
our $ARG;
our @ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_source {
    my ( $name, $source ) = @ARG;
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $compiled;
}

sub read_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    return $source;
}

sub head_module {
    my ($name) = @ARG;
    my $source
        = qx{git -C '$main::root_path' show HEAD:src/$name 2>/dev/null};
    return length $source ? $source : undef;
}

my @modules = qw|
    ticker.calc_colors ticker.calc-col.RGB ticker.cfg.font.calc_outline_col
    ticker.hue.apply ticker.hue.fluorescent ticker.hue.blend
    ticker.handler.hue-reply protocol-7-menu.hue-color
    |;
my %new = map { $ARG => compile_source( $ARG, read_module($ARG) ) } @modules;
ok( TRUE, 'changed ticker modules compile through the p7 translator' );

my %old;
foreach my $name (qw| ticker.calc_colors ticker.cfg.font.calc_outline_col |) {
    my $source = head_module($name) // die "no HEAD copy of $name";
    $old{$name} = compile_source( "HEAD $name", $source );
}

## runtime stubs ##
my $now = 1000.25;
$code{'base.time'}     = sub { return $now };
$code{'base.cfg_bool'} = sub { return ( $ARG[0] // 0 ) ? TRUE : FALSE };
$code{'base.s_warn'}   = sub {return};
$code{'base.logs'}     = sub {return};
$code{'base.caller'}   = sub { return '' };
$code{'base.perlmod.autoload'} = sub {
    my ($name) = @ARG;
    ( my $file = "$name.pm" ) =~ s|::|/|g;
    require $file;
    return TRUE;
};

sub use_set {
    my ($set) = @ARG;
    $code{$ARG} = $set->{$ARG} for keys %{$set};
    return;
}

## live values : cfg/zenki/ticker/zenka.v7 + ticker.set_default_values + ##
## ticker.init_code, nested as the p7 config loader stores them          ##
sub reset_state {
    my ( $rotate, $direction ) = @ARG;
    %data = ();
    $data{'ticker'} = {
        'cfg' => {
            'fg_col'                 => '00003D',
            'bg_col'                 => '000047',
            'font'                   => { 'outl_value_factor' => 47 },
            'rotate_outline_col'     => $rotate,
            'outline_speed'          => 2.47,
            'outline-deg-steps'      => 14,
            'out-hue-distance-limit' => 0.63,
            'dynamic_speed'          => 1.42,
            'hue'                    => {
                'fluorescent' =>
                    '4D4DFF B026FF FF00E6 FF5F1F FFF000 39FF14 00F5FF'
            },
        },
        'outline' => { 'rotation_direction' => $direction // 'CW' },
        'outline_col_calc_time' => 850,    ## 150 s : one 360 wrap ##
    };
    return;
}

sub snapshot {
    my @outline = $code{'ticker.cfg.font.calc_outline_col'}->();
    my $t       = $data{'ticker'};
    return join '|',
        join( ',', $t->{'font'}{'color'}->@* ),
        join( ',', $t->{'bg-color'}->@* ),
        $t->{'color'}{'outline'}, $t->{'color'}{'outline_deg'},
        join( ',', $t->{'ol_col'}->@* ), map {
        join ',',
            map { sprintf '%.9f', $ARG }
            $ARG->@*
        } @outline;
}

my %old_set = ( %new, %old );
foreach my $case ( [ 0, 'CW' ], [ 1, 'CW' ], [ 1, 'CCW' ] ) {
    my ( $rotate, $direction ) = @{$case};
    my $mode = $rotate ? "rotating outline $direction" : 'single outline';

    use_set( \%old_set );
    reset_state( $rotate, $direction );
    $code{'ticker.calc_colors'}->();
    my $before = snapshot();

    use_set( \%new );
    reset_state( $rotate, $direction );
    $code{'ticker.calc_colors'}->();
    ok( snapshot() eq $before, "$mode : no hue setting = HEAD output" );

    reset_state( $rotate, $direction );
    $data{'ticker'}{'font'}{'color'} = [ 0, 0, 0 ];
    $code{'ticker.hue.apply'}->("hue = 0\ns = 0.00\nintensity = 0.000000\n");
    $code{'ticker.calc_colors'}->();
    ok( snapshot() eq $before, "$mode : hue 0 \\ intensity 0 = HEAD output" );
}

## intensity : blend toward the fluorescent color near the base hue ##
use_set( \%new );
reset_state(0);
$code{'ticker.calc_colors'}->();
$code{'ticker.hue.apply'}->("hue = 0\nintensity = 1\n");
my $full = $data{'ticker'}{'font'}{'color'};
ok( sprintf( '%02X%02X%02X', map { int( $ARG * 255 + 0.5 ) } @{$full} ) eq
        '4D4DFF',
    'intensity 1 reaches the nearest fluorescent color [ electric blue ]'
);

$code{'ticker.hue.apply'}->("hue = 0\nintensity = 0.217638\n");
my $mid = $data{'ticker'}{'font'}{'color'};
my $hsv = Convert::Color->new( sprintf 'rgb:%s,%s,%s', @{$mid} )
    ->convert_to('hsv');
my $base = Convert::Color->new('rgb:0,0,0.239')->convert_to('hsv');
ok( $hsv->value > $base->value, 'intensity raises the font brightness' );
ok( $hsv->saturation > 0.5,     'the blend keeps chroma [ never grey ]' );

## hue offset : the fluorescent target follows base hue + offset ##
$code{'ticker.hue.apply'}->("hue = 120\nintensity = 1\n");
my $shifted = sprintf '%02X%02X%02X',
    map { int( $ARG * 255 + 0.5 ) } $data{'ticker'}{'font'}{'color'}->@*;
ok( $shifted eq 'FF5F1F', 'hue offset 120 moves the target to the next hue' );

## hue offset shifts the rotation in the same sense for CW and CCW, the ##
## time base stays                                                      ##
foreach my $direction (qw| CW CCW |) {
    reset_state( 1, $direction );
    $data{'ticker'}{'outline_col_calc_time'} = 995;    ## no 360 wrap ##
    $code{'ticker.calc_colors'}->();
    my $deg0  = $data{'ticker'}{'color'}{'outline_deg'};
    my $time0 = $data{'ticker'}{'outline_col_calc_time'};
    my $ol0   = Convert::Color->new( 'rgb:' . join ',',
        $data{'ticker'}{'ol_col'}->@* )->convert_to('hsv')->hue;
    my @four0 = map {
        Convert::Color->new( 'rgb:' . join ',', @{$ARG} )
            ->convert_to('hsv')
            ->hue
    } $code{'ticker.cfg.font.calc_outline_col'}->();
    $data{'ticker'}{'hue'} = { 'offset' => 90, 'intensity' => 0 };
    my @four90 = map {
        Convert::Color->new( 'rgb:' . join ',', @{$ARG} )
            ->convert_to('hsv')
            ->hue
    } $code{'ticker.cfg.font.calc_outline_col'}->();
    my $deg90 = $data{'ticker'}{'color'}{'outline_deg'};
    my $ol90  = Convert::Color->new( 'rgb:' . join ',',
        $data{'ticker'}{'ol_col'}->@* )->convert_to('hsv')->hue;
    my $diff = sprintf '%.3f',
        ( $deg90 - $deg0 + 360 ) % 360
        + ( $deg90 - $deg0 )
        - int( $deg90 - $deg0 );
    my $ol_diff = sprintf '%.0f',
        ( ( $ol90 - $ol0 ) + 360 )
        - 360 * int( ( ( $ol90 - $ol0 ) + 360 ) / 360 );
    ok( $diff == 90,
        "$direction : offset 90 shifts outline_deg by +90 [ $diff ]" );
    ok( abs( $ol_diff - 90 ) <= 1,
        "$direction : outline color hue shifts by +90 [ $ol_diff ]" );
    ok( join( ',', map { sprintf '%.3f', $ARG } @four0 ) ne
            join( ',', map { sprintf '%.3f', $ARG } @four90 ),
        "$direction : the four rotating outline colors follow the offset"
    );
    ok( $data{'ticker'}{'outline_col_calc_time'} == $time0,
        "$direction : the offset does not reset the rotation time base"
    );
}

## never grey : sweep offset -180..180 \ intensity 0..1, OKLab chroma of ##
## the font color stays well above grey                                  ##
{
    use_set( \%new );
    reset_state(0);
    $code{'ticker.calc_colors'}->();
    my $chroma = $new{'protocol-7-menu.hue-color'};
    my $base_c = $chroma->( 'chroma', '00003D' );
    my ( $min_c, $at ) = ( 9, '' );
    for ( my $offset = -180; $offset <= 180; $offset += 15 ) {
        for my $step ( 1 .. 20 ) {
            my $i = $step / 20;
            $data{'ticker'}{'hue'}
                = { 'offset' => $offset, 'intensity' => $i };
            $code{'ticker.calc_colors'}->();
            my $hex = sprintf '%02X%02X%02X',
                map { int( $ARG * 255 + 0.5 ) }
                $data{'ticker'}{'font'}{'color'}->@*;
            my $c = $chroma->( 'chroma', $hex );
            ( $min_c, $at ) = ( $c, "offset $offset intensity $i $hex" )
                if $c < $min_c;
        }
    }
    ## grey sits below ~0.02 OKLab chroma. the sRGB gamut clips some    ##
    ## mid-blend colors [ dark teal on the blue -> yellow arc ], so the ##
    ## floor is absolute, not the base chroma                           ##
    ok( $min_c >= 0.06,
        sprintf 'no grey in the sweep [ min chroma %.4f at %s, base %.4f ]',
        $min_c, $at, $base_c
    );
}

## SIZE reply of protocol-7-menu.hue and the user filter ##
reset_state(0);
$code{'ticker.calc_colors'}->();
$code{'ticker.handler.hue-reply'}->(
    {   'cmd'  => 'SIZE',
        'data' => "user = alice\nhue = 30\ns = 0.50\nintensity = 0.217638\n"
    }
);
ok( $data{'ticker'}{'hue'}{'offset'} == 30
        && $data{'ticker'}{'hue'}{'user'} eq 'alice',
    'the SIZE reply of protocol-7-menu.hue is applied, the user remembered'
);
$code{'ticker.hue.apply'}->( "event = hue-changed\nuser = bob\nhue "
        . "= 99\ns = 1.00\nintensity = 1.000000\n" );
ok( $data{'ticker'}{'hue'}{'offset'} == 30,
    'another user\'s hue-changed event is skipped'
);
$code{'ticker.hue.apply'}->( "event = hue-changed\nuser = alice\nhue "
        . "= 60\ns = 1.00\nintensity = 1.000000\n" );
ok( $data{'ticker'}{'hue'}{'offset'} == 60,
    'the own user\'s hue-changed event is applied'
);
delete $data{'ticker'}{'hue'}{'user'};

## record parsing ##
ok( !$code{'ticker.hue.apply'}->("event = other\n"),
    'a record without hue \\ intensity is ignored'
);
$code{'ticker.hue.apply'}->("hue = 400\nintensity = 3\n");
ok( $data{'ticker'}{'hue'}{'offset'} == 180
        && $data{'ticker'}{'hue'}{'intensity'} == 1,
    'out of range values are clamped'
);

## the menu and the ticker share one OKLCH blend [ AMOS7::Desktop::Color ] ##
foreach my $target (qw| 00FF9C FFF000 FF00E6 |) {
    my $ticker = $new{'ticker.hue.blend'}->( '071B4B', $target, 0.5 );
    my $menu   = $new{'protocol-7-menu.hue-color'}
        ->( 'blend', '#071B4B', "#$target", 0.5 );
    ok( defined $ticker and "#$ticker" eq $menu,
        "ticker and menu blend 071B4B -> $target alike [ $ticker ]" );
}

## resubscribe after a provider restart : protocol-7-menu \ X-11 ##
{
    my %sub = map { $ARG => compile_source( $ARG, read_module($ARG) ) } qw|
        ticker.hue.subscribe ticker.hue.resubscribe ticker.handler.hue-online
        ticker.handler.hue-strm-open ticker.subscribe-screen-change
        ticker.screen-change.resubscribe
        ticker.handler.screen-change_strm_open
        |;
    use_set( \%sub );
    %data = ();
    my ( @sent, @restart, @cancel, %consumer, @timers );
    my $x11_sid;
    $code{'protocol-7.route-send'} = sub { push @sent, $ARG[0]; return 1 };
    $code{'base.zenka.on_restart'}
        = sub { push @restart, $ARG[0]; return TRUE };
    $code{'strm.local.cancel'} = sub {
        push @cancel, $ARG[0];
        delete $consumer{ $ARG[0] };
    };
    $code{'strm.local.register'} = sub { $consumer{ $ARG[0] } = $ARG[1] };
    $code{'base.log'}            = sub {return};
    $code{'base.interval.next'}  = sub { return 1.3 };
    $code{'event.add_timer'}     = sub { push @timers, $ARG[0] };
    $code{'base.zenki.resolve_primary_sid'}
        = sub { $ARG[1]->($x11_sid) };

    $code{'ticker.hue.subscribe'}->();
    ok( $sent[-1]{'command'} eq 'v7-zenki.notify_online' && !@restart,
        'hue subscribe waits for the menu, no restart hook while it is absent'
    );
    $code{'ticker.handler.hue-online'}->( { 'cmd' => 'FALSE' } );
    ok( !@restart && $timers[-1]{'handler'} eq 'ticker.hue.subscribe',
        'refused wait : retry timer, still no restart hook'
    );
    $code{'ticker.handler.hue-online'}->( { 'cmd' => 'TRUE' } );
    ok( $sent[-1]{'command'} eq 'protocol-7-menu.subscribe-hue-change'
            && @restart == 1
            && $restart[0]{'publisher'} eq 'protocol-7-menu'
            && $restart[0]{'handler'} eq 'ticker.hue.resubscribe',
        'menu online : the hue stream is requested, one restart hook armed'
    );
    $code{'ticker.handler.hue-strm-open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 11 } );
    ok( $consumer{11}, 'the first hue consumer is registered' );

    @sent = ();
    $code{'ticker.hue.resubscribe'}->();
    ok( ( grep { $ARG == 11 } @cancel )
            && $sent[0]{'command'} eq 'v7-zenki.notify_online',
        'menu restart : the dead consumer is cancelled, the wait runs again'
    );
    $code{'ticker.handler.hue-online'}->( { 'cmd' => 'TRUE' } );
    $code{'ticker.handler.hue-strm-open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 12 } );
    ok( $consumer{12} && !$consumer{11},
        'the new hue consumer replaces the old one' );

    ## screen-change : X-11 absent first, then present, then restarted ##
    @sent = ();
    $code{'ticker.subscribe-screen-change'}->();
    ok( !@sent
            && @timers
            && $timers[-1]{'after'} == 1.3
            && $timers[-1]{'handler'} eq 'ticker.subscribe-screen-change'
            && !grep( { $ARG->{'publisher'} eq 'X-11' } @restart ),
        'no X-11 session : retry through base.interval.next, no restart hook'
    );
    $x11_sid = 'X-11';
    $code{'ticker.subscribe-screen-change'}->();
    my @x11_hooks = grep { $ARG->{'publisher'} eq 'X-11' } @restart;
    ok( $sent[-1]{'command'} eq 'X-11.subscribe-screen-change'
            && @x11_hooks == 1
            && $x11_hooks[0]{'handler'} eq 'ticker.screen-change.resubscribe',
        'X-11 present : the stream is requested, one restart hook armed'
    );
    $code{'ticker.handler.screen-change_strm_open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 21 } );
    $data{'zenki'}{'resolve_cache'}{'X-11'} = { 'sid' => 'old', 'ts' => 0 };
    $code{'ticker.screen-change.resubscribe'}->();
    ok( !exists $data{'zenki'}{'resolve_cache'}{'X-11'},
        'X-11 restart : the cached dead session is dropped'
    );
    $code{'ticker.handler.screen-change_strm_open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 22 } );
    ok( ( grep { $ARG == 21 } @cancel ) && $consumer{22} && !$consumer{21},
        'X-11 restart : old screen-change '
            . 'consumer cancelled, new one registered'
    );
}

## settings display values take precedence, the menu remains the fallback ##
{
    my %settings = map { $ARG => compile_source( $ARG, read_module($ARG) ) }
        qw| ticker.settings.subscribe ticker.settings.resubscribe
        ticker.handler.settings-online ticker.handler.settings-get
        ticker.handler.settings-strm-open |;
    use_set( \%settings );
    %data                        = ();
    $data{'system'}{'AMOS-user'} = 'alice';
    $data{'ticker'}{'hue'}       = { 'offset' => 5, 'intensity' => 0.1 };
    my ( @sent, @restart, @cancel, @timers, %consumer );
    $code{'protocol-7.route-send'} = sub { push @sent, $ARG[0]; return 1 };
    $code{'base.zenka.on_restart'}
        = sub { push @restart, $ARG[0]; return TRUE };
    $code{'strm.local.cancel'} = sub {
        push @cancel, $ARG[0];
        delete $consumer{ $ARG[0] };
    };
    $code{'strm.local.register'} = sub { $consumer{ $ARG[0] } = $ARG[1] };
    $code{'base.interval.next'}  = sub { return 1.3 };
    $code{'event.add_timer'}     = sub { push @timers, $ARG[0] };

    $code{'ticker.settings.subscribe'}->();
    ok( $sent[-1]{'command'} eq 'v7-zenki.notify_online'
            && $sent[-1]{'call_args'}{'args'} eq 'settings',
        'settings display subscription waits for the settings zenka'
    );
    $code{'ticker.handler.settings-online'}->( { 'cmd' => 'FALSE' } );
    ok( !$data{'ticker'}{'hue'}{'settings_active'}
            && $timers[-1]{'after'} == 1.3
            && $timers[-1]{'handler'} eq 'ticker.settings.subscribe',
        'settings absent : menu fallback stays active, retry uses the rhythm'
    );

    $code{'ticker.handler.settings-online'}->( { 'cmd' => 'TRUE' } );
    my @get = grep { $ARG->{'command'} eq 'settings.get' } @sent;
    ok( $data{'ticker'}{'hue'}{'settings_active'}
            && @get == 1
            && $get[0]{'call_args'}{'args'} eq 'user=alice'
            && $restart[-1]{'publisher'} eq 'settings'
            && $restart[-1]{'handler'} eq 'ticker.settings.resubscribe',
        'settings online : own record read, stream and restart hook requested'
    );
    $code{'ticker.handler.hue-reply'}->(
        {   'cmd'  => 'SIZE',
            'data' => "user = alice\nhue = 99\nintensity = 1\n"
        }
    );
    ok( $data{'ticker'}{'hue'}{'offset'} == 5,
        'a menu reply is ignored while settings is active' );
    $code{'ticker.handler.settings-get'}->(
        {   'cmd'  => 'SIZE',
            'data' => "user = alice\ndisplay.hue = 40\ndisplay.s = 0.5\n"
        }
    );
    ok( $data{'ticker'}{'hue'}{'offset'} == 40
            && $data{'ticker'}{'hue'}{'s'} == 0.5
            && abs( $data{'ticker'}{'hue'}{'intensity'} - 0.5**2.2 ) < 1e-6,
        'settings.get applies display hue and s through the intensity curve'
    );

    $code{'ticker.handler.settings-strm-open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 31 } );
    ok( $consumer{31}, 'the settings display consumer is registered' );
    $consumer{31}{'watcher'}->(
        {   'buf' => "event = settings-changed\nuser = alice\ndisplay.s = 1\n"
        }
    );
    ok( $data{'ticker'}{'hue'}{'s'} == 1
            && $data{'ticker'}{'hue'}{'intensity'} == 1,
        'a settings-changed event updates s and intensity'
    );

    $code{'ticker.handler.hue-strm-open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 11 } );
    $consumer{11}{'watcher'}->(
        {         'buf' => "event = hue-changed\nuser = "
                . "alice\nhue = 99\nintensity = 1\n"
        }
    );
    ok( $data{'ticker'}{'hue'}{'offset'} == 40,
        'a menu event is discarded while settings is active' );

    $code{'ticker.settings.resubscribe'}->();
    ok( !$data{'ticker'}{'hue'}{'settings_active'}
            && ( grep { $ARG == 31 } @cancel )
            && $sent[-1]{'command'} eq 'v7-zenki.notify_online',
        'settings restart : consumer cancelled, fallback restored, wait rerun'
    );
    $consumer{11}{'watcher'}->(
        {         'buf' => "event = hue-changed\nuser = "
                . "alice\nhue = 60\nintensity = 0.5\n"
        }
    );
    ok( $data{'ticker'}{'hue'}{'offset'} == 60
            && $data{'ticker'}{'hue'}{'intensity'} == 0.5,
        'the existing menu stream supplies events while settings is absent'
    );
    $code{'ticker.handler.settings-online'}->( { 'cmd' => 'TRUE' } );
    $code{'ticker.handler.settings-strm-open'}
        ->( { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 32 } );
    ok( $consumer{32} && !$consumer{31},
        'the new settings consumer replaces the one from before the restart'
    );
    ok( read_module('ticker.init_code')
            =~ m|'ticker\.hue\.subscribe', 'ticker\.settings\.subscribe'|,
        'ticker init requests both the settings source and menu fallback'
    );
}

say sprintf '%d checks : %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,...,..,,...,,,,,,.,,..,,.,,,,,.,,..,..,,..,,...,...,...,,..,...,.,.,...,
#WRYLA6IPWO6YW4SDA4BA6B3T4PNPGEEEJYZPOYN45MOSPSA6VFARWSRX44YDPPB7CX7Z6337T3XBA
#\\\|HQK3HETQXX6G7PZWGV4LJ6JGLMQO5D2UVFR27EBRHMYJLII5UMR \ / AMOS7 \ YOURUM ::
#\[7]U7KZSVALRA3H565EDNIAULQ6VLGGFSXUJ3RWRZJRIMSPG5LV64DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
