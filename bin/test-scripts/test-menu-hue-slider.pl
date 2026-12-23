#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

use constant { TRUE => 5, FALSE => 0 };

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
our $call;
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

sub near {
    my ( $got, $expected ) = @ARG;
    return ( defined $got and abs( $got - $expected ) < 0.0001 );
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $compiled;
}

my @modules = qw|
    protocol-7-menu.hue-color
    protocol-7-menu.hue-settings
    protocol-7-menu.hue-pending
    protocol-7-menu.hue-provider
    protocol-7-menu.cmd.hue
    protocol-7-menu.cmd.hue-set
    protocol-7-menu.hue-changed
    protocol-7-menu.cmd.subscribe-hue-change
    protocol-7-menu.range-item
    protocol-7-menu.add-provider-items
    protocol-7-menu.update-provider-items
    protocol-7-menu.remove-provider-items
    protocol-7-menu.structure-changed
    protocol-7-menu.init_code
    protocol-7-menu.graphical-menu-init
    protocol-7-menu.graphical-startup-init
    |;
my %module = map { $ARG => compile_module($ARG) } @modules;
$code{$ARG}                           = $module{$ARG} for keys %module;
$code{'base.log'}                     = sub {TRUE};
$code{'base.logs'}                    = sub {TRUE};
$code{'base.ntime'}                   = sub {13};
$code{'protocol-7-menu.style.update'} = sub {TRUE};
ok( TRUE,
    'hue provider and range modules compile through the p7 translator' );

## the zenka loads the shared color module through base.perlmod.autoload ##
$code{'base.perlmod.autoload'} = sub {
    my ($name) = @ARG;
    ( my $file = "$name.pm" ) =~ s|::|/|g;
    require $file;
    return TRUE;
};
my $color = $module{'protocol-7-menu.hue-color'};
ok( near( $color->( qw| curve |, 0.5 ), 0.5**2.2 )
        and $color->( qw| curve |, 0 ) == 0
        and $color->( qw| curve |, 1 ) == 1
        and $color->( qw| curve |, 0.1 ) < 0.1,
    'the shared curve uses exponent 2.2 and preserves both endpoints'
);
$data{'protocol-7-menu'}{'cfg'}{'color_hue.intensity_exponent'} = 3;
ok( near( $color->( qw| curve |, 0.5 ), 0.125 ),
    'the curve exponent comes from native zenka configuration' );
$data{'protocol-7-menu'}{'cfg'}{'color_hue.intensity_exponent'} = 2.2;

my $base_hex      = '#071B4B';
my $target_hex    = '#00FF9C';
my $middle_hex    = $color->( qw| blend |,  $base_hex, $target_hex, 0.5 );
my $base_chroma   = $color->( qw| chroma |, $base_hex );
my $target_chroma = $color->( qw| chroma |, $target_hex );
my $middle_chroma = $color->( qw| chroma |, $middle_hex );
my $lower_chroma
    = $base_chroma < $target_chroma ? $base_chroma : $target_chroma;
ok( $color->( qw| blend |, $base_hex, $target_hex, 0 ) eq $base_hex
        and $color->( qw| blend |, $base_hex, $target_hex, 1 ) eq $target_hex,
    'OKLCH blending preserves the exact dark and fluorescent endpoints'
);
ok( $middle_chroma >= $lower_chroma and $middle_chroma > 0,
    'the OKLCH dark blue to neon green midpoint is not greyer than either end'
);

## OKLCH against a straight OKLab line : midpoint chroma per target ##
require AMOS7::Desktop::Color;
my $straight_mid = sub {
    my ( $from, $to ) = @ARG;
    my $a = AMOS7::Desktop::Color::oklab($from);
    my $b = AMOS7::Desktop::Color::oklab($to);
    my @m = map { ( $a->[$ARG] + $b->[$ARG] ) / 2 } 0 .. 2;
    return sqrt( $m[1]**2 + $m[2]**2 );
};
foreach my $case (
    [ 'blue -> green',    '#00FF9C' ],
    [ 'blue -> yellow',   '#FFF000' ],
    [ 'blue -> hot pink', '#FF00E6' ]
) {
    my ( $label, $target ) = $case->@*;
    my $mid      = $color->( qw| blend |, $base_hex, $target, 0.5 );
    my $mid_c    = $color->( qw| chroma |, $mid );
    my $line_c   = $straight_mid->( $base_hex, $target );
    my $ends_min = $base_chroma;
    my $tc       = $color->( qw| chroma |, $target );
    $ends_min = $tc if $tc < $ends_min;
    say sprintf '     : %-16s midpoint %s chroma '
        . '%.4f [ straight OKLab %.4f ]',
        $label, $mid, $mid_c, $line_c;
    ok( $mid_c >= $ends_min,
        "$label : OKLCH midpoint chroma is not below the lower-chroma end" );
    ok( $mid_c >= $line_c - 1e-3,
        "$label : OKLCH midpoint keeps at least the straight OKLab chroma" );
}
my $line_yellow = $straight_mid->( $base_hex, '#FFF000' );
ok( $line_yellow < 0.06,
    sprintf 'the straight OKLab blue -> yellow '
        . 'midpoint is near grey [ %.4f ]',
    $line_yellow
);

my $stored = '';
my $writes = 0;
my $write_mode;
my $write_path;
$code{'file.zenka_dir.load'} = sub {
    my ($path) = @ARG;
    return \$stored if $path eq 'data/color-hue.p7' and length $stored;
    return undef;
};
$code{'file.zenka_dir.write'} = sub {
    my ( $path, $content, undef, $mode ) = @ARG;
    $write_path = $path;
    $write_mode = $mode;
    $stored     = $$content;
    $writes++;
    return length $stored;
};
$code{'base.session.user'} = sub {
    my ($sid) = @ARG;
    return $data{'session'}{$sid}{'user'} // '';
};
$code{'base.log'}       = sub { return TRUE };
$code{'base.logs'}      = sub { return TRUE };
$code{'base.ntime.b32'} = sub { return ++$data{'test'}{'ntime'} };

my $settings = $module{'protocol-7-menu.hue-settings'};
$data{'session'}{1}{'user'} = 'alice';
$data{'session'}{2}{'user'} = 'bob';
my $alice = $settings->( qw| current |, 1 );
ok( $alice->{'hue'} == 0
        and $alice->{'s'} == 0
        and $alice->{'intensity'} == 0,
    'a new user starts at hue zero and the dark intensity zero base'
);

$alice = $settings->( qw| set |, 1, 's', 0.345 );
ok(
    (           near( $alice->{'s'}, 0.35 )
            and near( $alice->{'intensity'}, 0.35**2.2 )
            and $write_path eq 'data/color-hue.p7'
            and $write_mode == 0600
            and $stored eq "user.alice.hue = 0\nuser.alice.s = 0.35\n"
    ),
    'slider position uses stepped native p7 persistence with mode 0600'
);
$alice = $settings->( qw| set |, 1, 'hue', 37.4 );
my $bob = $settings->( qw| current |, 2 );
ok( $alice->{'hue'} == 37 and $bob->{'hue'} == 0 and $bob->{'intensity'} == 0,
    'one user setting does not alter another user defaults'
);
$bob = $settings->( qw| set |, 2, 'hue', -42 );
$bob = $settings->( qw| set |, 2, 's',    1 );
ok( $stored eq "user.alice.hue = 37\nuser.alice.s = "
        . "0.35\nuser.bob.hue = -42\nuser.bob.s = 1.00\n",
    'the native file retains deterministic records for every user'
);

my $before_invalid    = $writes;
my $invalid           = $settings->( qw| set |, 1, 'hue',  181 );
my $invalid_intensity = $settings->( qw| set |, 1, 's',   -0.01 );
ok( !$invalid
        and !$invalid_intensity
        and $writes == $before_invalid
        and $settings->( qw| normalize |, 'hue', -180 ) == -180
        and $settings->( qw| normalize |, 'hue',  180 ) == 180
        and near( $settings->( qw| normalize |, 's', 0 ), 0 )
        and near( $settings->( qw| normalize |, 's', 1 ), 1 ),
    'out-of-range values fail without writes and both endpoints are valid'
);

$settings->(qw| load |);
delete $data{'protocol-7-menu'}{'color-hue'};
$settings->(qw| load |);
$alice = $settings->( qw| current |, 1 );
$bob   = $settings->( qw| current |, 2 );
ok(
    (           $alice->{'hue'} == 37
            and near( $alice->{'s'},         0.35 )
            and near( $alice->{'intensity'}, 0.35**2.2 )
            and $bob->{'hue'} == -42
            and near( $bob->{'s'},         1 )
            and near( $bob->{'intensity'}, 1 )
    ),
    'a fresh in-memory state restores both users from the native file'
);

$call = { 'session_id' => 1 };
my $reply = $module{'protocol-7-menu.cmd.hue'}->();
my $expected_hue_reply
    = sprintf( "user = alice\nhue = 37\ns = %.2f\nintensity = %.6f\n",
    0.35, 0.35**2.2 );
ok(
    (           $reply->{'mode'} eq 'size'
            and $reply->{'data'} eq $expected_hue_reply
    ),
    'the hue command returns the current caller setting as native p7 config'
);

my $os_user = ( getpwuid($REAL_USER_ID) )[0];
$data{'session'}{3}{'user'} = 'cube';
$call = { 'session_id' => 3 };
my $routed = $settings->( qw| current |, 3 );
ok( $routed->{'user'} eq $os_user,
    'a cube-routed call reads the logged-in desktop user setting' );
$call->{'param'}{'route_source'} = 'alice';
$routed = $settings->( qw| current |, 3 );
ok( $routed->{'user'} eq $os_user,
    'a route_source param names no hue user, the dead fallback is gone' );
$data{'session'}{4}{'user'} = "unix-$os_user";
$call                       = { 'session_id' => 4 };
$routed                     = $settings->( qw| current |, 4 );
ok( $routed->{'user'} eq $os_user,
    'a direct unix session resolves to the same native desktop user' );

$data{'protocol-7-menu'}{'menu-structure'} = { 'providers' => {} };
my $desktop_current = $settings->( qw| current |, undef );
my $provider        = $module{'protocol-7-menu.hue-provider'}->();
ok(
    (           $provider->{'items'}{'hue'}{'type'} eq 'range'
            and $provider->{'items'}{'hue'}{'min'} == -180
            and $provider->{'items'}{'hue'}{'max'} == 180
            and $provider->{'items'}{'hue'}{'value'}
            == $desktop_current->{'hue'}
            and $provider->{'items'}{'intensity'}{'min'} == 0
            and $provider->{'items'}{'intensity'}{'max'} == 1
            and near(
            $provider->{'items'}{'intensity'}{'value'},
            $desktop_current->{'s'}
            )
    ),
    'the color provider exposes the desktop user hue and intensity ranges'
);

my @events;
my @closed;
$code{'base.stream.push'} = sub {
    my ( $handle, $payload ) = @ARG;
    push @events, $$payload;
    return $handle->{'open'};
};
$code{'base.stream.close'} = sub {
    push @closed, shift;
    return TRUE;
};
$code{'base.stream.open'} = sub {
    my ($args) = @ARG;
    return {
        'sid'  => $args->{'sid'},
        'id'   => $args->{'cmd_id'},
        'open' => TRUE,
    };
};
$code{'base.callback.cmd_reply'} = sub { return TRUE };
$call = {
    'session_id' => 1,
    'command_id' => 9,
    'reply_id'   => 13,
    'args'       => 'subscribe',
};
$reply = $module{'protocol-7-menu.cmd.subscribe-hue-change'}->();
ok( $reply->{'mode'} eq 'deferred'
        and
        scalar( @{ $data{'protocol-7-menu'}{'hue-change-listeners'} // [] } )
        == 1,
    'the hue change subscription opens one deferred event stream'
);

$data{'protocol-7-menu'}{'style'}{'settings-active'} = FALSE;
$code{'protocol-7.route-send'}                       = sub {TRUE};
$call = { 'session_id' => 1, 'args' => 's 0.75' };
my $before_set_ntime = $data{'test'}{'ntime'};
$reply = $module{'protocol-7-menu.cmd.hue-set'}->();
my $expected_event
    = sprintf( "event = hue-changed\nuser = alice\nhue "
        . "= 37\ns = %.2f\nintensity = %.6f\n",
    0.75, 0.75**2.2 );
ok(
    (           $reply->{'mode'} eq 'true'
            and @events == 1
            and $events[0] eq $expected_event
            and $data{'test'}{'ntime'} > $before_set_ntime
            and near( $settings->( qw| current |, 1 )->{'s'}, 0.75 )
            and
            near( $settings->( qw| current |, 1 )->{'intensity'}, 0.75**2.2 )
    ),
    'setting a value refreshes the provider and emits one native change event'
);
$call = { 'session_id' => 1, 'args' => 's 0.75' };
$module{'protocol-7-menu.cmd.hue-set'}->();
ok( @events == 1, 'an unchanged value does not republish a change event' );
$data{'protocol-7-menu'}{'hue-change-listeners'}[0]{'open'} = FALSE;
$call = { 'session_id' => 1, 'args' => 'hue -13' };
$module{'protocol-7-menu.cmd.hue-set'}->();
ok( @closed == 1 and !@{ $data{'protocol-7-menu'}{'hue-change-listeners'} },
    'a closed event consumer is closed and removed from the listener set'
);

{

    package MockWidget;
    sub new { return bless {}, shift }
    sub signal_connect { $_[0]->{'signals'}{ $_[1] } = $_[2] }
    sub add { $_[0]->{'child'} = $_[1] }

    sub append {
        push $_[0]->{'children'}->@*, $_[1];
        $_[1]->{'parent'} = $_[0];
    }

    sub remove {
        my ( $self, $child ) = @ARG;
        $self->{'children'}
            = [ grep { $ARG ne $child } $self->{'children'}->@* ];
        $child->{'parent'} = undef;
    }
    sub get_parent   { return $_[0]->{'parent'} }
    sub get_children { return $_[0]->{'children'}->@* }
    sub set_submenu  { $_[0]->{'submenu'} = $_[1] }
    sub show_all     { return 5 }
    sub set_label    { $_[0]->{'label'} = $_[1] }
    sub get_label    { return $_[0]->{'label'} // '' }

    package Gtk3::MenuItem;
    our @ISA = qw| MockWidget |;

    sub new_with_label {
        my $self = shift->new;
        $self->set_label(shift);
        return $self;
    }

    package Gtk3::Menu;
    our @ISA = qw| MockWidget |;

    package Gtk3::Box;
    our @ISA = qw| MockWidget |;
    sub pack_start { push $_[0]->{'packed'}->@*, $_[1] }

    package Gtk3::Label;
    our @ISA = qw| MockWidget |;
    sub new_with_text { return shift->new }
    sub set_xalign    { return 5 }
    sub set_text      { $_[0]->{'text'} = $_[1] }

    package Gtk3::Adjustment;
    our @ISA = qw| MockWidget |;

    package Gtk3::Scale;
    our @ISA = qw| MockWidget |;
    sub set_size_request { return 5 }
    sub set_draw_value   { return 5 }
    sub set_value_pos    { return 5 }
    sub set_digits       { $_[0]->{'digits'} = $_[1] }
    sub get_value        { return $_[0]->{'value'} // 0 }

    sub set_value {
        my ( $self, $value ) = @ARG;
        my $old = $self->get_value;
        $self->{'value'} = $value;
        $self->{'signals'}{'value-changed'}->($self)
            if $old != $value and $self->{'signals'}{'value-changed'};
        return 5;
    }
}

package main;

$data{'protocol-7-menu'}{'init-graphical'} = TRUE;
my $root_menu = Gtk3::Menu->new;
$data{'protocol-7-menu'}{'graphical-menu'}     = $root_menu;
$data{'protocol-7-menu'}{'menu-structure'}     = { 'providers' => {} };
$data{'protocol-7-menu'}{'gui-provider-items'} = {};
$provider = $module{'protocol-7-menu.hue-provider'}->();
$module{'protocol-7-menu.add-provider-items'}->( 'color', $provider );
my $gui = $data{'protocol-7-menu'}{'gui-provider-items'}{'color'};
ok( defined $gui->{'items'}{'hue'}{'range'}
        and defined $gui->{'items'}{'intensity'}{'range'}
        and $gui->{'items'}{'intensity'}{'range'}{'digits'} == 2,
    'the gtk provider creates two live scale widgets with value displays'
);

my $range_events = @events;
$gui->{'items'}{'intensity'}{'updating'} = TRUE;
$gui->{'items'}{'intensity'}{'range'}->set_value(0.9);
$gui->{'items'}{'intensity'}{'updating'} = FALSE;
ok( @events == $range_events,
    'programmatic range updates are guarded against setter feedback' );

my $desktop_user = ( getpwuid($REAL_USER_ID) )[0];
$data{'protocol-7-menu'}{'hue-change-listeners'} = [ { 'open' => TRUE } ];
$gui->{'items'}{'hue'}{'range'}->set_value(21);
my $desktop = $settings->( qw| current |, undef );
ok(
    (           $desktop->{'user'} eq $desktop_user
            and $desktop->{'hue'} == 21
            and @events == $range_events + 1
    ),
    'dragging a scale directly saves the desktop user and publishes the event'
);

my $old_provider = $provider;
$provider = $module{'protocol-7-menu.hue-provider'}->();
$data{'protocol-7-menu'}{'prev-structure'}
    = { 'providers' => { 'color' => $old_provider } };
my $updated = $data{'protocol-7-menu'}{'menu-structure'};
$updated->{'providers'}{'color'}{'items'}{'intensity'}{'value'} = 0.66;
$module{'protocol-7-menu.structure-changed'}->();
ok(
    (   near( $gui->{'items'}{'intensity'}{'range'}->get_value, 0.66 )
            and
            $data{'protocol-7-menu'}{'prev-structure'}{'providers'}{'color'}
            {'items'}{'intensity'}{'value'} == 0.66
    ),
    'provider snapshots preserve diffs and update an existing scale in place'
);

$module{'protocol-7-menu.remove-provider-items'}->('color');
ok(
    (   !exists $data{'protocol-7-menu'}{'gui-provider-items'}{'color'}
            and !grep { $ARG eq $gui->{'menu_item'} }
            $root_menu->get_children
    ),
    'removing the provider removes its menu and live widget references'
);

my $startup_path = File::Spec->catfile( $main::root_path,
    'src', 'protocol-7-menu.style.css' );
open( my $startup_fh, '<:raw', $startup_path ) or die 'cannot read startup';
my $startup = join( '', <$startup_fh> );
close($startup_fh);
ok(
    (           $startup =~ m|scale trough|
            and $startup =~ m|071B4B|
            and $startup =~ m|scale trough highlight|
            and $startup =~ m|00E5FF|
            and $startup =~ m|scale slider|
            and $startup =~ m|B14CFF|
    ),
    'range troughs highlights and handles stay on saturated dark colors'
);

my @source_names;
opendir( my $src_dir, File::Spec->catdir( $main::root_path, 'src' ) )
    or die 'cannot read src';
@source_names = readdir($src_dir);
closedir($src_dir);
my $runtime_path
    = File::Spec->catfile( $main::root_path, 'bin', 'Protocol-7' );
open( my $runtime_fh, '<:raw', $runtime_path ) or die 'cannot read runtime';
my $runtime_source = join( '', <$runtime_fh> );
close($runtime_fh);
my %missing;

for my $name (@modules) {
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    while ( $source =~ m|<\[\s*([^]\s]+)\s*\]>|g ) {
        my $called = $1;
        next
            if grep { $ARG eq $called or $ARG =~ m|[.]\Q$called\E$| }
            @source_names;
        next if index( $runtime_source, "'$called'" ) >= 0;
        $missing{$called} = 1;
    }
}
ok( !keys %missing,
    'every hue provider runtime helper resolves to an existing module' );
say 'missing : ' . join( ' ', sort keys %missing ) if keys %missing;

say '';
say sprintf ':: %d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,..,.,,,..,,.,.,,,,,...,.,.,..,,...,,..,...,..,,...,...,,,.,,..,,.,,,,.,,..,
#4ZEK53VK7S5P7ZSMGAG4SS34UCYLJUZP7BGCPR2AHLUGLWJ5IYYDAUQEBKRGSIFD6XIQNXKNNODAM
#\\\|7BWVXRZU2JDIU5WPOZK36EEVZQYF5WC6QH4X3UKZIHYE6ZY5MJO \ / AMOS7 \ YOURUM ::
#\[7]SLXUWXDAJNXXOKGJ5PPONIXDSA76OJGPL4EWODZ3764YLZSKPEBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
