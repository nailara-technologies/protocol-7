#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

use constant { TRUE => 5, FALSE => 0 };

## protocol-7-menu dynamic style : at scale 1 \ intensity 0 the generated ##
## css equals the fixed css of the last fixed-css                         ##
## [ 781397ba00, before the style pass ] startup and window init code,    ##
## scale grows the font, intensity tints the slider colors, settings      ##
## records and events update the state, other users are skipped           ##

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::Desktop::FontScale;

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
        = qx{git -C '$main::root_path' show 781397ba00:src/$name 2>/dev/null};
    return length $source ? $source : undef;
}

## the fixed css of HEAD : its sprintf expression, evaluated as it was ##
sub head_css {
    my ( $name, $font_size ) = @ARG;
    my $source = head_module($name) // die "no HEAD copy of $name";
    $source =~ m{'css'\s*=>\s*(sprintf\(.*?\$font_size\s*\))}s
        or die "no css sprintf in HEAD $name";
    my $css = eval $1;
    die "HEAD $name css : $EVAL_ERROR" if not defined $css;
    return $css;
}

my @modules = qw|
    protocol-7-menu.style.css protocol-7-menu.style.state
    protocol-7-menu.style.update protocol-7-menu.style.apply
    protocol-7-menu.style.font-size protocol-7-menu.hue-color
    protocol-7-menu.handler.style-get protocol-7-menu.hue-settings
    protocol-7-menu.hue-migrate protocol-7-menu.handler.settings-migrated
    |;
$code{$ARG} = compile_source( $ARG, read_module($ARG) ) for @modules;
my $real_hue_settings = $code{'protocol-7-menu.hue-settings'};
ok( TRUE, 'menu style modules compile through the p7 translator' );

## runtime stubs ##
my @logs;
my $applied = 0;
$code{'base.logs'}             = sub { push @logs, [@ARG]; return };
$code{'base.perlmod.autoload'} = sub {
    my ($name) = @ARG;
    ( my $file = "$name.pm" ) =~ s|::|/|g;
    require $file;
    return TRUE;
};
my $font_scale = 1;
$code{'desktop.font.scale'}           = sub { return $font_scale };
$code{'protocol-7-menu.hue-settings'} = sub {
    return {
        'user'      => 'desk',
        'hue'       => 0,
        's'         => 0,
        'intensity' => 0
    };
};
my $real_apply = $code{'protocol-7-menu.style.apply'};
$code{'protocol-7-menu.style.apply'} = sub { $applied++; return };

## before \ after at scale 1 and intensity 0 ##
foreach my $fs ( 0.5, 1, 1.37, 2 ) {
    my $size = AMOS7::Desktop::FontScale::scaled_size( 18, $fs, 14 );
    foreach my $hue ( 0, -120, 77 ) {
        my $startup = $code{'protocol-7-menu.style.css'}->(
            {   'font_scale' => $fs,
                'scale'      => 1,
                'hue'        => $hue,
                'intensity'  => 0,
                'sliders'    => TRUE
            }
        );
        ## the same colors and font size as before, in any order ##
        my $fixed
            = head_css( 'protocol-7-menu.graphical-startup-init', $size );
        my $values = sub {
            my %seen = map { $ARG => 1 } shift =~ m{(#[0-9A-F]{6}|\d+px)}g;
            return join ' ', sort keys %seen;
        };
        ok( $values->($startup) eq $values->($fixed),
            "startup css : colors of before [ font scale $fs, hue $hue ]" );
        ok( $startup =~ m|scale slider \{ background-image: none; |
                && $startup =~ m|scale trough \{ [^}]*border-color: #071B4B|,
            "and nothing of the theme over them [ $fs, $hue ]"
        );
        my $window = $code{'protocol-7-menu.style.css'}->(
            {   'font_scale' => $fs,
                'scale'      => 1,
                'hue'        => $hue,
                'intensity'  => 0
            }
        );
        ok( $window eq
                head_css( 'protocol-7-menu.graphical-window-init', $size ),
            "window css equals HEAD [ font scale $fs, hue $hue ]"
        );
    }
}
say "---- css at scale 1, intensity 0 [ font scale 1 ] ----";
print $code{'protocol-7-menu.style.css'}
    ->( { 'scale' => 1, 'intensity' => 0, 'sliders' => TRUE } );

## scale grows the font, intensity tints, the font size stays ##
my $big = $code{'protocol-7-menu.style.css'}
    ->( { 'scale' => 1.5, 'intensity' => 0, 'sliders' => TRUE } );
ok( $big =~ m|menu \{ font-size: 27px; \}|, 'scale 1.5 -> 27px menu font' );
my $tinted = $code{'protocol-7-menu.style.css'}->(
    { 'scale' => 1, 'hue' => 60, 'intensity' => 0.5, 'sliders' => TRUE } );
say "---- css at hue 60, intensity 0.5 ----";
print $tinted;
ok( $tinted =~ m|font-size: 18px|, 'intensity leaves the font size' );
ok( $tinted !~ m|#071B4B| && $tinted !~ m|#B14CFF|,
    'intensity 0.5 changes the slider colors'
);
my $full = $code{'protocol-7-menu.style.css'}
    ->( { 'scale' => 1, 'hue' => 0, 'intensity' => 1, 'sliders' => TRUE } );
my @full    = $full =~ m|#([0-9A-F]{6})|g;
my %palette = map { $ARG => 1 }
    qw| 4D4DFF B026FF FF00E6 FF5F1F FFF000 39FF14 00F5FF |;
ok( @full >= 5 && !grep( { !$palette{$ARG} } @full ),
    'intensity 1 = fluorescent palette colors'
);

## state, records and events ##
my $state = $code{'protocol-7-menu.style.state'}->();
ok( $state->{'user'} eq 'desk' && $state->{'scale'} == 1,
    'state seeded from the local hue store, scale 1'
);
$code{'protocol-7-menu.handler.style-get'}->(
    {   'cmd'  => 'SIZE',
        'data' => "user = desk\ndisplay.hue = 40\ndisplay.s = "
            . "0.50\ndisplay.scale = 1.25\nother.key = 3\n"
    }
);
ok( $state->{'scale'} == 1.25 && $state->{'hue'} == 40,
    'settings.get record sets scale and hue'
);
ok( abs( $state->{'intensity'} - 0.5**2.2 ) < 1e-5,
    'display.s goes through the intensity curve'
);
ok( $applied == 0, 'no apply before the window exists' );

$data{'protocol-7-menu'}{'style'}{'screen'} = 'screen';
my $other = $code{'protocol-7-menu.style.update'}
    ->("event = settings-changed\nuser = someone\ndisplay.scale = 2\n");
ok( !$other && $state->{'scale'} == 1.25, 'other users events skipped' );
my $event = $code{'protocol-7-menu.style.update'}
    ->("event = settings-changed\nuser = desk\ndisplay.scale = 2\n");
ok( $event && $state->{'scale'} == 2 && $applied == 1,
    'own event re-applies the style live' );
my $same = $code{'protocol-7-menu.style.update'}
    ->("event = settings-changed\nuser = desk\ndisplay.scale = 2\n");
ok( !$same && $applied == 1, 'unchanged value does not re-apply' );
$code{'protocol-7-menu.style.update'}
    ->("event = settings-changed\nuser = desk\ndisplay.scale = 9\n");
ok( $state->{'scale'} == 3, 'scale clamped to 3' );
$code{'protocol-7-menu.style.update'}
    ->( { 'user' => 'desk', 'hue' => -20, 's' => 0.3, 'intensity' => 0.07 } );
ok( $state->{'hue'} == -20 && $state->{'intensity'} == 0.07,
    'local hue-set hashref updates the state' );

## dialog font size follows the scale ##
package FakeScreen {
    sub new        { bless {}, shift }
    sub get_height {1080}
}
$state->{'scale'} = 1;
ok( $code{'protocol-7-menu.style.font-size'}->( FakeScreen->new, 16, 12 )
        == 16,
    'dialog font size at scale 1 = before'
);
$state->{'scale'} = 1.5;
ok( $code{'protocol-7-menu.style.font-size'}->( FakeScreen->new, 16, 12 )
        == 24,
    'dialog font size at scale 1.5'
);

## apply : provider swap and no-op on identical css [ gtk stubbed ] ##
my ( @added, @removed );
$code{'base.gtk.style'}
    = sub { my $p = 'provider' . @added; push @added, $p; return $p };
{
    no warnings 'once';
    *Gtk3::StyleContext::remove_provider_for_screen
        = sub { push @removed, $ARG[1] };
}
$code{'protocol-7-menu.style.apply'} = $real_apply;
delete $data{'protocol-7-menu'}{'style'}{'screen'};
$state->{'scale'}     = 1;
$state->{'intensity'} = 0;
$real_apply->( FakeScreen->new, TRUE );
$real_apply->();
ok( @added == 1 && !@removed, 'identical css is not re-added' );
$state->{'scale'} = 1.2;
$real_apply->();
ok( @added == 2 && "@removed" eq 'provider0',
    'changed css replaces the previous provider'
);
ok( $data{'protocol-7-menu'}{'style'}{'css-text'} =~ m|scale slider|,
    'sliders flag kept across live re-applies' );

## first settings contact : one migration and a mirrored local fallback ##
$code{'protocol-7-menu.hue-settings'} = $real_hue_settings;
my %files
    = ( 'data/color-hue.p7' => "user.desk.hue = 77\nuser.desk.s = 0.40\n" );
$code{'base.session.user'}   = sub {'desk'};
$code{'file.zenka_dir.load'} = sub {
    exists $files{ $ARG[0] } ? \( my $copy = $files{ $ARG[0] } ) : undef;
};
$code{'file.zenka_dir.write'} = sub {
    $files{ $ARG[0] } = ${ $ARG[1] };
    return length ${ $ARG[1] };
};
my @migration_routes;
$code{'protocol-7.route-send'}
    = sub { push @migration_routes, $ARG[0]; return TRUE };
delete $data{'protocol-7-menu'}{'style'};
$code{'protocol-7-menu.handler.style-get'}
    ->( { 'cmd' => 'SIZE', 'data' => "user = desk\n" } );
my $migration_route = $migration_routes[0];
ok( @migration_routes == 1
        and $migration_route->{'command'} eq 'settings.set'
        and $migration_route->{'call_args'}{'args'} eq
        'user=desk display.hue 77 display.s 0.4'
        and $files{'data/color-hue.p7'} !~ m|settings-migrated|,
    'an empty settings display record starts migration without a done marker'
);
@migration_routes = ();
$code{'protocol-7-menu.handler.settings-migrated'}->(
    { 'cmd' => 'TRUE', 'params' => $migration_route->{'reply'}{'params'} } );
ok( $files{'data/color-hue.p7'} =~ m|user.desk.settings-migrated = 1|
        and @migration_routes == 1
        and $migration_routes[0]{'command'} eq 'settings.get',
    'accepted migration writes the persistent done marker and reads settings'
);

%files = ( 'data/color-hue.p7' => "user.desk.hue = 5\nuser.desk.s = 0.10\n" );
delete $data{'protocol-7-menu'}{'style'};
@migration_routes = ();
$code{'protocol-7-menu.handler.style-get'}->(
    {   'cmd'  => 'SIZE',
        'data' => "user = desk\ndisplay.hue = -20\ndisplay.s "
            . "= 0.70\ndisplay.scale = 1.25\n",
    }
);
my $migration_state = $code{'protocol-7-menu.style.state'}->();
ok( !@migration_routes
        and $migration_state->{'hue'} == -20
        and $migration_state->{'s'} == 0.7
        and $migration_state->{'scale'} == 1.25
        and $files{'data/color-hue.p7'} =~ m|user.desk.hue = -20|
        and $files{'data/color-hue.p7'} =~ m|user.desk.s = 0.70|
        and $files{'data/color-hue.p7'} =~ m|settings-migrated = 1|,
    'an existing settings record wins and replaces the local fallback values'
);
$code{'protocol-7-menu.style.update'}
    ->( "event = settings-changed\nuser = desk\ndisplay.hue = 40\n", TRUE );
ok( $migration_state->{'hue'} == 40
        and $files{'data/color-hue.p7'} =~ m|user.desk.hue = 40|
        and $files{'data/color-hue.p7'} =~ m|user.desk.s = 0.70|,
    'settings change events keep the fallback hue file following the record'
);

delete $data{'protocol-7-menu'}{'style'};
@migration_routes = ();
$code{'protocol-7-menu.handler.style-get'}
    ->( { 'cmd' => 'SIZE', 'data' => "user = desk\n" } );
ok( !@migration_routes
        and $data{'protocol-7-menu'}{'style'}{'migration-done'},
    'the stored done marker prevents another migration after a menu restart'
);

say "---- $checks checks, $failed failed ----";
exit( $failed ? 1 : 0 );

#,,,.,..,,,..,..,,...,,,.,.,,,.,,,,.,,.,.,..,,..,,...,...,...,..,,...,...,...,
#3L3DOVPUBCYNSEL2KBGM7A7P3JNDCX7MNEYX37YYHCZRXVE3D7GSKG3MP6YKHP7HFVC3J7DUSCKRC
#\\\|52DI7JRKPKKZAKSHNS27V2EUVYZOT2MMSOXZ34VFTLSRMA6E63L \ / AMOS7 \ YOURUM ::
#\[7]DCY2GGMBMQXIIGP4LAOEY7RY52J3FHSEWFLTAXHGGSWNONUJ3GAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
