#!/usr/bin/env perl
use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

## bin/p7-host-build against test roots [ env P7_HOST_BUILD_ROOT ].
##
## part 1 [ no root ] : a stub world. lsblk, sgdisk, blkid, lvm, cryptsetup,
## mount, debootstrap, chroot .. are one stateful fake binary, and PATH holds
## ONLY its directory -- no real disk tool can run. the fake keeps its disks,
## tables, file systems, lvm and mounts in plain state files and logs every
## call. the assertions read that state, the call log and the tree on disk ;
## the printed text only for the refusal reasons.
##
## part 2 [ root only ] : the whole chain on loop devices backed by files in a
## temp dir, real sgdisk \ lvm \ mkfs \ mount. debootstrap and chroot stay
## fakes unless P7_HOST_BUILD_SLOW_TEST=1 [ then real, network needed ].
## nothing in the temp dir is removed while anything is still mounted there.

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::Path qw| make_path remove_tree |;
use File::Find qw| find |;
use POSIX      ();

use constant TRUE  => 5;
use constant FALSE => 0;

$OUTPUT_AUTOFLUSH = 1;

my $repo = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
my $tool     = "$repo/bin/p7-host-build";
my $template = "$repo/cfg/host-build/layout.template";

my ( $pass_count, $fail_count ) = ( 0, 0 );

## quick by default [ ~60 s ] : parser and safety refusals, dry runs, the
## whole chain + its second run, link-local, proxy, p7-install resume, luks,
## look, probes, real sgdisk and part 2. P7_TEST_FULL=1 adds the feature
## sections [ ~70 s more ] : fixed interface names, photonic desktop and its
## defaults, several systems per disk, network per system, wlan from the
## vault, stage 1b vault password, stage 2 trust
my $full = $ENV{'P7_TEST_FULL'} // '';

sub check {
    my ( $label, $cond ) = @ARG;
    if ($cond) {
        $pass_count++;
        say "ok   : $label";
    } else {
        $fail_count++;
        say "FAIL : $label";
    }
    return $cond;
}

sub slurp {
    my ($path) = @ARG;
    open( my $fh, '<:raw', $path ) or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $c = <$fh>;
    close($fh);
    return $c // '';
}

sub spew {
    my ( $path, $content ) = @ARG;
    my ( undef, $dir )     = File::Spec->splitpath($path);
    make_path($dir) if length $dir and not -d $dir;
    open( my $fh, '>:raw', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $content;
    close($fh);
    return TRUE;
}

## the tool with a given env, stdin from /dev/null ; [ exit, output ] ##
sub run_tool {
    my ( $env, @args ) = @ARG;
    my $pid = open( my $pipe, '-|' ) // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        %ENV = ( %ENV, %{$env} );
        open( STDERR, '>&', \*STDOUT );
        open( STDIN,  '<',  File::Spec->devnull );
        CORE::exec {$EXECUTABLE_NAME} $EXECUTABLE_NAME, $tool, @args;
        CORE::exit 127;
    }
    my $out = do { local $INPUT_RECORD_SEPARATOR = undef; <$pipe> }
        // '';
    close($pipe);
    return ( $CHILD_ERROR >> 8, $out );
}

## the tool with the first user's password on fd 3 [ a pipe ] ##
sub run_tool_pw {
    my ( $env, $pw, @args ) = @ARG;
    my $pid = open( my $pipe, '-|' ) // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        %ENV = ( %ENV, %{$env} );
        open( STDERR, '>&', \*STDOUT );
        open( STDIN,  '<',  File::Spec->devnull );
        $SYSTEM_FD_MAX = 255;    ## fd 3 stays open across exec ##
        pipe( my $r, my $wr ) or CORE::exit 126;
        print {$wr} "$pw\n";
        close($wr);
        POSIX::dup2( fileno($r), 3 ) // CORE::exit 126;
        CORE::exec {$EXECUTABLE_NAME} $EXECUTABLE_NAME, $tool, @args;
        CORE::exit 127;
    }
    my $out = do { local $INPUT_RECORD_SEPARATOR = undef; <$pipe> }
        // '';
    close($pipe);
    return ( $CHILD_ERROR >> 8, $out );
}

## every file below a dir with its content [ the 'nothing changed' view ] ##
sub tree_snapshot {
    my ($dir) = @ARG;
    my %snap;
    return \%snap if not -d $dir;
    find(
        {   qw| no_chdir | => 1,
            qw| wanted |   => sub {
                if ( -l $File::Find::name ) {
                    $snap{$File::Find::name}
                        = 'link:' . readlink($File::Find::name);
                    return;
                }
                return if not -f $File::Find::name;
                $snap{$File::Find::name} = slurp($File::Find::name);
            }
        },
        $dir
    );
    return \%snap;
}

sub count_of {
    my ( $re, $text ) = @ARG;
    my $n = () = $text =~ m|$re|g;
    return $n;
}

sub same_snapshot {
    my ( $x, $y ) = @ARG;
    return FALSE
        if join( "\0", sort keys %{$x} ) ne join( "\0", sort keys %{$y} );
    foreach my $k ( keys %{$x} ) {
        return FALSE if $x->{$k} ne $y->{$k};
    }
    return TRUE;
}

##[ the fake ]################################################################

my $FAKE = <<'FAKE_EOF';
use v5.32.0;
use strict;
use warnings;
use English;
use File::Basename qw| basename |;
use File::Path     qw| make_path |;

my $S    = $ENV{'FAKE_STATE'} // die "no FAKE_STATE\n";
my $name = basename($0);

sub rd { open( my $f, '<', "$S/$_[0]" ) or return (); my @l = grep {length} map { chomp; $_ } <$f>; close $f; return @l }
sub wr { open( my $f, '>', "$S/$_[0]" ) or die; print {$f} map {"$_\n"} @_[ 1 .. $#_ ]; close $f }
sub ap { open( my $f, '>>', "$S/$_[0]" ) or die; print {$f} "$_[1]\n"; close $f }
sub touch { my $p = shift; my ($d) = $p =~ m|\A(.*)/|; make_path($d) if not -d $d; open( my $f, '>>', $p ) or die "$p : $!"; print {$f} @_; close $f }

ap( 'calls', join ' ', $name, @ARGV );

## FAKE_FAIL=<name>[:tree] : that probe gives no answer ##
if ( my $fail = $ENV{'FAKE_FAIL'} ) {
    my ( $fname, $how ) = split m|:|, $fail;
    exit 1 if $fname eq $name and ( not $how or not grep { $_ eq '-d' } @ARGV );
}

## a mounted device's content lives in store/<device> while unmounted ##
sub store_of { ( my $e = $_[0] ) =~ s|/|_|g; "$S/store/$e" }
sub move_all {
    my ( $from, $to ) = @_;
    return if not -d $from;
    make_path($to);
    opendir( my $dh, $from ) or die;
    foreach my $e ( grep { $_ ne '.' and $_ ne '..' } readdir $dh ) { rename( "$from/$e", "$to/$e" ) or die "move $e : $!" }
    closedir $dh;
}

my %disk = map { my @f = split m/\|/; ( $f[0] => { path => $f[0], serial => $f[1], model => $f[2], size => $f[3], ro => $f[4] } ) } rd('disks');
sub sep  { $_[0] =~ m|\d\z| ? 'p' : '' }
sub dbase { ( my $b = $_[0] ) =~ s|.*/||; $b }
sub table { my $d = shift; map { [ split ' ', $_, 5 ] } rd( 'table.' . dbase($d) ) }
sub parts { my $d = shift; map { { num => $_->[0], start => $_->[1], end => $_->[2], code => $_->[3], name => $_->[4] // '', path => $d . sep($d) . $_->[0] } } table($d) }
sub fs    { my %f = map { my @x = split ' '; ( $x[0] => { type => $x[1], uuid => $x[2] } ) } rd('fs'); %f }
sub set_fs { my ( $dev, $type ) = @_; my %f = fs(); my $n = scalar( rd('uuid') ) + 1; ap( 'uuid', $n ); if ( defined $type ) { $f{$dev} = { type => $type, uuid => sprintf( '0000%04d-fake', $n ) } } else { delete $f{$dev} } wr( 'fs', map {"$_ $f{$_}{type} $f{$_}{uuid}"} sort keys %f ) }
sub pvs   { map { my @x = m|\A(.+?)\s+(\S*)\z|; ( $x[0] => $x[1] // '' ) } rd('pv') }
sub lvs   { map { [ split ' ' ] } rd('lv') }    ## vg name size active ##
sub dm    { my ( $vg, $lv ) = @_; s/-/--/g for $vg, $lv; "$vg-$lv" }
sub mounts { map { [ split ' ', $_, 2 ] } rd('mounts') }
sub mp_of { my $dev = shift; foreach my $m ( mounts() ) { return $m->[0] if $m->[1] eq $dev } return '' }
sub opened { map { [ split ' ' ] } rd('open') }    ## mapper dev ##
sub size_of {
    my $dev = shift;
    return $disk{$dev}{size} if $disk{$dev};
    foreach my $d ( keys %disk ) { foreach my $p ( parts($d) ) { return ( $p->{end} - $p->{start} + 1 ) * 512 if $p->{path} eq $dev } }
    foreach my $o ( opened() ) { return size_of( $o->[1] ) - 16 * 1024**2 if "/dev/mapper/$o->[0]" eq $dev }
    return 0;
}
sub row { my %r = @_; print join( ' ', map {qq|$_="$r{$_}"|} @{ $r{_cols} } ), "\n" }

if ( $name eq 'lsblk' ) {
    my @a = @ARGV;
    my ($cols) = map { $a[ $_ + 1 ] } grep { $a[$_] eq '-o' } 0 .. $#a;
    my @cols = split m|,|, $cols;
    my $single = grep { $_ eq '-d' } @a;
    my ($target) = grep {m|\A/dev/|} @a;
    my %fs = fs();
    my $emit = sub { my %r = @_; $r{_cols} = \@cols; $r{$_} //= '' for @cols; row(%r) };
    foreach my $d ( sort keys %disk ) {
        next if defined $target and $target ne $d;
        my $D = $disk{$d};
        $emit->( NAME => dbase($d), PATH => $d, SERIAL => $D->{serial}, MODEL => $D->{model}, SIZE => $D->{size}, RO => $D->{ro}, TYPE => 'loop', FSTYPE => '', MOUNTPOINT => mp_of($d) );
        next if $single;
        my %pv = pvs();
        foreach my $p ( parts($d) ) {
            my $t = $fs{ $p->{path} }{type} // '';
            $emit->( NAME => dbase( $p->{path} ), PATH => $p->{path}, TYPE => 'part', FSTYPE => $t, MOUNTPOINT => mp_of( $p->{path} ), SIZE => size_of( $p->{path} ) );
            my @under = ( $p->{path} );
            foreach my $o ( opened() ) {
                next if $o->[1] ne $p->{path};
                my $mp = "/dev/mapper/$o->[0]";
                $emit->( NAME => $o->[0], PATH => $mp, TYPE => 'crypt', FSTYPE => $fs{$mp}{type} // '', MOUNTPOINT => mp_of($mp) );
                push @under, $mp;
            }
            foreach my $u (@under) {
                my $vg = $pv{$u} // next;
                foreach my $lv ( lvs() ) {
                    next if $lv->[0] ne $vg or not $lv->[3];
                    my $path = '/dev/mapper/' . dm( $lv->[0], $lv->[1] );
                    $emit->( NAME => dm( $lv->[0], $lv->[1] ), PATH => $path, TYPE => 'lvm', FSTYPE => $fs{$path}{type} // '', MOUNTPOINT => mp_of($path), SIZE => $lv->[2] );
                }
            }
        }
    }
    exit 0;
}
if ( $name eq 'blockdev' ) {
    my ( $op, $dev ) = @ARGV;
    if ( $op eq '--getro' ) { print( ( $disk{$dev}{ro} // 0 ), "\n" ); }
    exit 0;
}
if ( $name eq 'sgdisk' ) {
    my $dev = $ARGV[-1];
    exit 2 if not $disk{$dev};
    if ( $ARGV[0] eq '-p' ) {
        my $sectors = $disk{$dev}{size} / 512;
        print "Disk $dev: $sectors sectors\nSector size (logical/physical): 512/512 bytes\n";
        print "Number  Start (sector)    End (sector)  Size       Code  Name\n";
        printf "   %d    %d    %d   1.0 MiB   %s  %s\n", @{$_}{qw| num start end code name |} for parts($dev);
        exit 0;
    }
    if ( $ARGV[0] eq '--zap-all' ) { wr( 'table.' . dbase($dev) ); exit 0 }
    my %p;
    my @a = @ARGV[ 0 .. $#ARGV - 1 ];
    while (@a) {
        my ( $o, $v ) = splice @a, 0, 2;
        my ($n) = $v =~ m|\A(\d+):|;
        ( my $rest = $v ) =~ s|\A\d+:||;
        $p{$n}{ { '-n' => 'n', '-t' => 't', '-c' => 'c' }->{$o} } = $rest;
    }
    my @rows = map { join ' ', @$_ } table($dev);
    my $next = 2048;
    my $last = $disk{$dev}{size} / 512 - 34;
    foreach my $n ( sort { $a <=> $b } keys %p ) {
        my ( undef, $end ) = split m|:|, $p{$n}{n};
        my $e;
        if ( $end eq '0' ) { $e = $last }
        else { my ( $num, $u ) = $end =~ m|\+(\d+)([KMGT])|; $e = $next + $num * { K => 2, M => 2048, G => 2048 * 1024, T => 2048 * 1024**2 }->{$u} - 1 }
        exit 4 if $e > $last;
        push @rows, "$n $next $e $p{$n}{t} $p{$n}{c}";
        $next = ( int( $e / 2048 ) + 1 ) * 2048;
    }
    wr( 'table.' . dbase($dev), @rows );
    exit 0;
}
if ( $name eq 'wipefs' ) {
    my $dev = $ARGV[-1];
    set_fs( $dev, undef );
    my %pv = pvs(); delete $pv{$dev}; wr( 'pv', map {"$_ $pv{$_}"} sort keys %pv );
    wr( 'luks', grep { $_ ne $dev } rd('luks') );
    exit 0;
}
if ( $name eq 'blkid' ) {
    my ($s) = map { $ARGV[ $_ + 1 ] } grep { $ARGV[$_] eq '-s' } 0 .. $#ARGV;
    my $dev = $ARGV[-1];
    my %fs = fs();
    my %pv = pvs();
    my %luks = map { $_ => 1 } rd('luks');
    my $type = $fs{$dev}{type} // ( exists $pv{$dev} ? 'LVM2_member' : $luks{$dev} ? 'crypto_LUKS' : undef );
    exit 2 if not defined $type;
    print $s eq 'TYPE' ? "$type\n" : ( $fs{$dev}{uuid} // "luks-uuid-" . length($dev) ) . "\n";
    exit 0;
}
if ( $name =~ m|\Amkfs\.(\w+)\z| or $name eq 'mkswap' ) {
    my $type = $name eq 'mkswap' ? 'swap' : $1;
    set_fs( $ARGV[-1], $type );
    exit 0;
}
if ( $name eq 'cryptsetup' ) {
    my $op = $ARGV[0];
    my %luks = map { $_ => 1 } rd('luks');
    if ( $op eq 'isLuks' ) { exit( $luks{ $ARGV[1] } ? 0 : 1 ) }
    if ( $op eq 'status' ) { exit( ( grep { $_->[0] eq $ARGV[1] } opened() ) ? 0 : 4 ) }
    if ( $op eq 'luksDump' ) {
        exit 1 if not $luks{ $ARGV[1] } or $ENV{'FAKE_DUMP_UNREADABLE'};
        my @dump = rd('dump');
        if ( not @dump ) {
            @dump = (
                'LUKS header information', 'Version:        2', '',
                'Data segments:', '  0: crypt', '        offset: 16777216 [bytes]',
                '        length: (whole device)', '        cipher: twofish-xts-plain64', '',
                'Keyslots:', '  0: luks2', '        Key:        512 bits',
                '        Cipher:     twofish-xts-plain64', '        Cipher key: 512 bits',
                '        PBKDF:      argon2id', '        Area offset:32768 [bytes]',
                '        Area length:258048 [bytes]'
            );
        }
        print "$_\n" for @dump;
        exit 0;
    }
    if ( $op eq 'luksFormat' ) {
        my $pass = do { local $/; <STDIN> } // '';
        exit 2 if not length $pass;
        ap( 'secrets', length $pass );
        ap( 'luks', $ARGV[-1] );
        exit 0;
    }
    if ( $op eq 'open' ) {
        my $pass = do { local $/; <STDIN> } // '';
        exit 2 if not length $pass;
        ap( 'open', "$ARGV[-1] $ARGV[-2]" );
        exit 0;
    }
    if ( $op eq 'close' ) { wr( 'open', map {"@$_"} grep { $_->[0] ne $ARGV[1] } opened() ); exit 0 }
    exit 1;
}
if ( $name eq 'pvs' ) { my %pv = pvs(); print "  $_:$pv{$_}\n" for sort keys %pv; exit 0 }
if ( $name eq 'pvcreate' ) { my %pv = pvs(); $pv{ $ARGV[-1] } = ''; wr( 'pv', map {"$_ $pv{$_}"} sort keys %pv ); exit 0 }
if ( $name eq 'vgcreate' ) { my %pv = pvs(); $pv{ $ARGV[-1] } = $ARGV[-2]; wr( 'pv', map {"$_ $pv{$_}"} sort keys %pv ); exit 0 }
if ( $name eq 'vgchange' ) {
    if ( my $old_key = $ENV{'FAKE_REBUILD_REMOVE_USER_SSH'} ) {
        unlink $old_key, "$old_key.pub" if -f $old_key;
    }
    my $on = ( grep { $_ eq '-ay' } @ARGV ) ? 1 : 0;
    wr( 'lv', map { $_->[0] eq $ARGV[-1] ? "$_->[0] $_->[1] $_->[2] $on" : "@$_" } lvs() );
    exit 0;
}
if ( $name eq 'lvcreate' ) {
    my %a;
    my @a = @ARGV;
    while (@a) { my $o = shift @a; $a{$o} = shift @a if $o =~ m/\A-[nLlW]\z/ }
    my $vg = $ARGV[-1];
    my %pv = pvs();
    my ($pvdev) = grep { $pv{$_} eq $vg } keys %pv;
    my $used = 0; $used += $_->[2] for grep { $_->[0] eq $vg } lvs();
    my $size = defined $a{'-L'} ? ( $a{'-L'} =~ s/b\z//r ) : size_of($pvdev) - $used - 4 * 1024**2;
    ap( 'lv', "$vg $a{'-n'} $size 1" );
    exit 0;
}
if ( $name eq 'lvs' ) { print "  $_->[1]:$_->[2]\n" for grep { $_->[0] eq $ARGV[-1] } lvs(); exit 0 }
if ( $name eq 'findmnt' ) {
    if ( $ARGV[-1] =~ m|\A/| ) { my ($m) = grep { $_->[0] eq $ARGV[-1] } mounts(); exit 1 if not $m; print "$m->[0]\n"; exit 0 }
    print "$_->[0] $_->[1]\n" for mounts();
    exit 0;
}
if ( $name eq 'mount' ) {
    my $dir = $ARGV[-1];
    exit 32 if not -d $dir;
    my $src = $ARGV[0] eq '--bind' ? $ARGV[1] : $ARGV[0] eq '-t' ? $ARGV[2] : $ARGV[0];
    ap( 'mounts', "$dir $src" );
    move_all( store_of($src), $dir ) if $src =~ m{\A/dev/(loop|mapper)};
    exit 0;
}
if ( $name eq 'umount' ) {
    my $dir = $ARGV[-1];
    my @m = mounts();
    my ($m) = grep { $_->[0] eq $dir } @m;
    exit 32 if not $m;
    wr( 'mounts', map {"@$_"} grep { $_->[0] ne $dir } @m );
    move_all( $dir, store_of( $m->[1] ) ) if $m->[1] =~ m{\A/dev/(loop|mapper)};
    exit 0;
}
if ( $name eq 'p7c' ) {
    print "power commands\n" if ( $ARGV[0] // '' ) eq 'power.commands';
    exit 0;
}
if ( $name eq 'debootstrap' ) {
    my ( $suite, $target ) = grep { !m/^--/ } @ARGV;
    print "I: Retrieving Release\nI: Retrieving Packages\nI: Validating Packages\nI: Retrieving libc6\nI: Extracting libc6\nI: Installing core packages\nI: Unpacking required packages\nI: Configuring required packages\nI: Base system installed successfully.\n";
    touch( "$target/etc/debian_version", "13.0\n" );
    touch( "$target/var/lib/dpkg/status", "" );
    touch( "$target/etc/passwd", "root:x:0:0:root:/root:/bin/bash\n" );
    touch( "$target/etc/apt/sources.list", "deb http://deb.debian.org/debian $suite main\n" );
    touch( "$target/etc/group", "root:x:0:\nsudo:x:27:\n" );
    make_path("$target/usr/bin", "$target/root");
    touch( "$target/etc/resolv.conf", $ENV{'P7_HOST_BUILD_TEST_HOST_RESOLV'} ) if defined $ENV{'P7_HOST_BUILD_TEST_HOST_RESOLV'};
    touch( "$target/var/lib/dpkg/info/isc-dhcp-client.list", '' ) if $ENV{'FAKE_ISC'};
    exit 0;
}
sub join_sudo { my ( $t, $u ) = @_; open( my $g, '<', "$t/etc/group" ) or die; my $x = do { local $/; <$g> }; close $g; $x =~ s/^(sudo:[^\n]*)$/$1$u/m; open( $g, '>', "$t/etc/group" ) or die; print {$g} $x; close $g }
sub service_on { my $d = "$_[0]/etc/systemd/system/multi-user.target.wants"; make_path($d); symlink( '/usr/lib/systemd/system/Protocol-7.service', "$d/Protocol-7.service" ) if not -l "$d/Protocol-7.service" }
if ( $name eq 'chroot' ) {
    ap( 'ownership', $ARGV[0] ) if @ARGV and $ARGV[0] =~ m|^--userspec=|;
    shift @ARGV if @ARGV and $ARGV[0] =~ m|^--userspec=|;
    my $t = shift @ARGV;
    ## env -i VAR=.. : the child sees only these [ as the real chroot ] ##
    if ( @ARGV > 1 and $ARGV[0] eq '/usr/bin/env' and $ARGV[1] eq '-i' ) { my $keep_state = $ENV{'FAKE_STATE'}; my $keep_path = $ENV{'PATH'}; %ENV = ( FAKE_STATE => $keep_state, PATH => $keep_path ); splice @ARGV, 0, 2; while ( @ARGV and $ARGV[0] =~ m|\A(\w+)=(.*)\z|s ) { $ENV{$1} = $2 if $1 ne 'PATH'; shift @ARGV } }
    shift @ARGV while @ARGV and ( $ARGV[0] =~ m|=| or $ARGV[0] eq '/usr/bin/env' or $ARGV[0] eq '-i' );
    my $cmd = shift @ARGV // exit 1;
    my $real = do { open( my $f, '<', '/proc/self/mounts' ); local $/; <$f> } // '';
    exit 3 if not grep { $_->[0] eq "$t/dev" } mounts() and index( $real, " $t/dev " ) < 0;
    if ( $cmd eq 'apt-get' ) { exit 8 if not -s "$t/etc/resolv.conf"; touch( "$t/boot/vmlinuz-6.12-fake", '' ) if grep {m|^linux-image|} @ARGV; my $purge = grep { $_ eq 'purge' } @ARGV; foreach my $p ( grep { !m/^-|^(install|purge|update)$/ } @ARGV ) { $purge ? unlink("$t/var/lib/dpkg/info/$p.list") : touch( "$t/var/lib/dpkg/info/$p.list", '' ); touch( "$t/usr/bin/openbox", '' ) if $p eq 'openbox'; chmod 0755, "$t/usr/bin/openbox" if $p eq 'openbox' } exit 0 }
    if ( $cmd eq 'grub-install' ) {
        exit 5 if grep {m|nvram|} @ARGV and not grep { $_ eq '--no-nvram' } @ARGV;
        touch( "$t/boot/efi/EFI/BOOT/BOOTX64.EFI", 'efi' ) if grep {m|x86_64-efi|} @ARGV;
        exit 0;
    }
    if ( $cmd eq 'update-grub' ) { touch( "$t/boot/grub/grub.cfg", 'menu' ); exit 0 }
    if ( $cmd eq 'grub-mkfont' ) { my ($out) = map { $ARGV[ $_ + 1 ] } grep { $ARGV[$_] eq '-o' } 0 .. $#ARGV; touch( "$t$out", 'pf2' ); exit 0 }
    if ( $cmd eq 'update-initramfs' or $cmd eq 'setupcon' ) { exit 0 }
    if ( $cmd eq 'useradd' ) { my ($b) = map { $ARGV[ $_ + 1 ] } grep { $ARGV[$_] eq '-b' } 0 .. $#ARGV; $b //= '/home'; my ($u) = map { $ARGV[ $_ + 1 ] } grep { $ARGV[$_] eq '-u' } 0 .. $#ARGV; $u //= 1000; touch( "$t/etc/passwd", "$ARGV[-1]:x:$u:$u\::$b/$ARGV[-1]:/bin/bash\n" ); join_sudo( $t, $ARGV[-1] ) if grep { $_ eq '-G' } @ARGV; exit 0 }
    if ( $cmd eq 'systemctl' ) { service_on($t); exit 0 }
    if ( $cmd eq 'usermod' and $ARGV[-2] eq 'sudo' ) { join_sudo( $t, $ARGV[-1] ); exit 0 }
    if ( $cmd eq 'usermod' ) { open( my $g, '>>', "$t/etc/group" ) or die; print {$g} "$ARGV[-2]:x:777:$ARGV[-1]\n"; close $g; exit 0 }
    if ( $cmd eq 'chpasswd' ) { my $in = do { local $/; <STDIN> }; ap( 'secrets', length $in ); open( my $f, '>>', "$S/chpasswd.in" ) or die; print {$f} $in; close $f; exit 0 }
    if ( $cmd eq 'ssh-keygen' ) {
        if ( grep { $_ eq '-t' } @ARGV ) {
            my ($path) = map { $ARGV[ $_ + 1 ] } grep { $ARGV[$_] eq '-f' } 0 .. $#ARGV;
            touch( "$t$path", "generated-private-$PID\n" );
            touch( "$t$path.pub", "ssh-ed25519 AAAAgenerated builder\@testhost\n" );
            exit 0;
        }
        make_path("$t/etc/ssh"); foreach my $k (qw| ed25519 rsa |) { touch( "$t/etc/ssh/ssh_host_${k}_key", 'secret' ); touch( "$t/etc/ssh/ssh_host_${k}_key.pub", "ssh-$k AAAAfake$k root\@build\n" ) } exit 0
    }
    if ( $cmd eq 'locale-gen' ) { exit 0 }
    if ( $cmd eq '/usr/bin/perl' ) {
        exit 6 if not -f "$t$ARGV[0]" or not -f "$t/root/p7-host-build/AMOS7/TERM/Frame.pm";
        if ( length( $ENV{'NO_COLOR'} // '' ) ) { open( my $n, '>>', "$S/no-color" ) or die; print {$n} "@ARGV\n"; close $n }
        make_path("$t/usr/local/protocol-7/.git");
        exit 110 if -e "$S/p7-install-fails";
        service_on($t) if grep { $_ eq '-enable' } @ARGV;
        touch( "$t/etc/passwd", "protocol-7:x:997:997::/var/lib/protocol-7:/usr/sbin/nologin\n" ) if index( do { open( my $f, '<', "$t/etc/passwd" ); local $/; <$f> } // '', 'protocol-7:' ) < 0;
        make_path("$t/var/lib/protocol-7");
        touch( "$t/usr/local/protocol-7/bin/p7-deps", '' );
        touch( "$t/usr/local/protocol-7/bin/p7-desktop", '' );
        if ( $ARGV[0] =~ m|/p7-deps\z| ) {
            make_path("$t/usr/local/protocol-7/var/sys-deps");
            open( my $tr, '>>', "$t/usr/local/protocol-7/var/sys-deps/tracked.yaml" );
            print {$tr} "  -\n    pkg: $ARGV[-1]\n    source: p7-deps\n    type: profile\n    zenka: ~\n";
            close($tr);
        } elsif ( $ARGV[0] =~ m|/p7-desktop\z| ) {
            touch( "$t$ARGV[-1]/.config/openbox/rc.xml", "desktop base\n" );
        } else {
            touch( "$t/usr/local/protocol-7/cfg/zenki/openbox/openbox.taeki.xml", "<command>/home/taeki/bin/rofi</command>\n<theme>amos-base</theme>\n" );
        }
        exit 0;
    }
    exit 9;
}
exit 0 if $name =~ m/\A(partprobe|udevadm|sync|swapon)\z/;
die "fake : $name not handled\n";
FAKE_EOF

my @FAKE_NAMES = qw|
    lsblk blockdev sgdisk wipefs blkid findmnt mount umount partprobe udevadm
    pvs pvcreate vgcreate lvcreate vgchange lvs cryptsetup mkfs.vfat mkfs.ext4
    mkfs.xfs mkswap debootstrap chroot sync swapon
    |;

## the commands that write : none may appear in a dry run or a second run ##
my $WRITE_RE
    = qr{^(?:sgdisk (?!-p)|wipefs|mkfs|mkswap|pvcreate|vgcreate|lvcreate|debootstrap|chroot|cryptsetup luksFormat)};

my $LAYOUT = <<'EOL';
## a test host ##
host.name      = testhost
disk.serial    = TESTSERIAL01
part.efi       = 64M vfat /boot/efi
part.boot      = 128M ext4 /boot
part.main      = rest lvm test-vg
lv.root        = 256M ext4 /
lv.rescue      = 32M ext4     [ second boot system ]
lv.data        = rest xfs /data
system.suite   : trixie
system.profile = minimal
user.name      = builder
EOL

my $GiB = 1024**3;

## a fresh stub world : fake dir, state, test root, layout ##
sub stub_world {
    my (%o) = @ARG;
    my $base = tempdir(
        qw| p7-host-build-test-XXXXXX |,
        qw| TMPDIR |  => 1,
        qw| CLEANUP | => 1
    );
    my %w = (
        qw| base |   => $base,
        qw| fake |   => "$base/fake",
        qw| state |  => "$base/state",
        qw| root |   => "$base/root",
        qw| layout | => "$base/test.layout",
    );
    make_path( @w{qw| fake state root |} );
    spew( "$w{'fake'}/fake", "#!$EXECUTABLE_NAME\n$FAKE" );
    chmod 0755, "$w{'fake'}/fake";
    symlink( "$w{'fake'}/fake", "$w{'fake'}/$ARG" ) foreach @FAKE_NAMES;
    spew(
        "$w{'state'}/disks",
        join '',
        map {"$ARG\n"}
            @{ $o{'disks'} // ["/dev/loop90|TESTSERIAL01|FAKE DISK|$GiB|0"] }
    );
    spew( $w{'layout'}, $o{'layout'} // $LAYOUT );

    foreach my $f ( keys %{ $o{'state'} // {} } ) {
        spew( "$w{'state'}/$f", $o{'state'}{$f} );
    }
    $w{'env'} = {
        qw| PATH |                           => $w{'fake'},
        qw| FAKE_STATE |                     => $w{'state'},
        qw| P7_HOST_BUILD_ROOT |             => $w{'root'},
        qw| P7_HOST_BUILD_TEST_PASSPHRASE |  => 'not-on-argv-passphrase',
        qw| NO_COLOR |                       => '',
        qw| P7_HOST_BUILD_TEST_HOST_RESOLV | => "nameserver 192.0.2.53\n",
        ## never the real ~/.n \ ~/.ssh : a test home in every world ##
        qw| HOME | => "$base/home",
    };
    $w{'target'} = "$w{'root'}/mnt/p7-host-build/testhost";
    return \%w;
}

sub calls {
    my ($w) = @ARG;
    return grep {length} split m|\n|, slurp("$w->{'state'}/calls") // '';
}

sub writes {
    my ($w) = @ARG;
    return grep { $ARG =~ $WRITE_RE } calls($w);
}
sub reset_calls { my ($w) = @ARG; spew( "$w->{'state'}/calls", '' ) }

sub state_snap {
    my ($w) = @ARG;
    my $s = tree_snapshot( $w->{'state'} );
    delete $s->{"$w->{'state'}/calls"};
    return $s;
}

##[ part 1 : no root ]########################################################

say ':';
say ':: part 1 : stub world [ no root ]';
say ':';

## the template parses as it is [ its placeholder serial on a stub disk ] ##
{
    my $t = slurp($template) // '';
    check( 'template exists', length $t );
    my ($serial) = $t =~ m|^disk\.serial\s*[=:]\s*(\S+)|m;
    my $w = stub_world(
        qw| layout | => $t,
        qw| disks |  => [ "/dev/loop90|$serial|FAKE|" . ( 64 * $GiB ) . "|0" ]
    );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, '-dry-run', '-layout', $w->{'layout'} );
    check( 'template : dry run exit 0', $exit == 0 ) or print $out;
    check( 'template : no write',       !writes($w) );
}

## parser refusals [ the reason names the line ] ##
{
    my @bad = (
        [ 'unknown key', "foo.bar = 1\n", qr|line 13 : unknown key| ],
        [   'rest not last',
            "lv.extra = 1G ext4 /extra\n",
            qr|'rest' only for the last|
        ],
        [ 'key twice', "system.suite = sid\n", qr|key twice| ],
        [   'crypt on vfat',
            "crypt.efi = luks\n",
            qr|crypt\.efi : not on vfat|
        ],
        [ 'bad size', "lv.x = 12Q ext4\n", qr|size not valid| ],
        [   'wlan config not an absolute path',
            "net.wlan_config = wlan.conf\n",
            qr|an absolute file path|
        ],
        [   'wlan config mixing vault and a path',
            "net.wlan_config = vault:a /etc/x.conf\n",
            qr|vault:<title>\[/<ssid>\]|
        ],
        [   'wlan config with networkd',
            "net.backend = networkd\nnet.wlan_config = /x/wlan.conf\n",
            qr|net\.wlan_config needs net\.backend = ifupdown|
        ],
        [   'bad link-local setting',
            "net.linklocal = maybe\n",
            qr|net\.linklocal is yes or no|
        ],
        [   'link-local with networkd',
            "net.backend = networkd\nnet.linklocal = yes\n",
            qr|net\.linklocal needs net\.backend = ifupdown|
        ],
        [   'bad wlan power saving',
            "net.wlan_powersave = maybe\n",
            qr|off or default|
        ],
        [   'bad timezone',
            "system.timezone = ../etc\n",
            qr|timezone not valid|
        ],
        [   'bad net.backend',
            "net.backend = dhcp\n",
            qr|net\.backend is ifupdown|
        ],
        [   'interface template with two %d',
            "net.names = p7wire%d%d "
                . "p7wlan%03d\nnet.mac.enp1s0 = 02:00:00:00:00:01\n",
            qr|net\.names : interface template expected.*exactly one|
        ],
        [   'interface template too long',
            "net.names = p7wire123456789%03d "
                . "p7wlan%03d\nnet.mac.enp1s0 = 02:00:00:00:00:01\n",
            qr|net\.names : interface name too long.*15 bytes|
        ],
        [   'interface template with bad characters',
            "net.names = P7wire%03d "
                . "p7wlan%03d\nnet.mac.enp1s0 = 02:00:00:00:00:01\n",
            qr|net\.names : interface template expected.*lowercase|
        ],
        [   'interface names without macs',
            "net.names = p7wire%03d p7wlan%03d\n",
            qr|net\.names needs net\.mac\.<iface> or net\.wlan_mac\.<iface>|
        ],
        [   'bad mount point',
            "lv.x = 1G ext4 /a/../b\n",
            qr|mount point not valid|
        ],
        [   'system on a mounted lv',
            "system.x.lv = lv.data\n",
            qr|lv\.data is mounted at /data|
        ],
        [   'system on no lv',
            "system.x.lv = lv.nope\n",
            qr|system\.x\.lv : no lv\.nope|
        ],
        [   'system without lv',
            "system.x.suite = sid\n",
            qr|system\.x\.lv missing|
        ],
        [ 'main suite twice', "system.main.suite = sid\n", qr|key twice| ],
        [   'bad look',
            "system.look = bright\n",
            qr|system\.look is photonic or none|
        ],
        [   'bad desktop',
            "system.desktop = bright\n",
            qr|system\.desktop is photonic or none|
        ],
    );
    foreach my $b (@bad) {
        my ( $label, $extra, $re ) = @{$b};
        my $w = stub_world( qw| layout | => $LAYOUT . $extra );
        my ( $exit, $out )
            = run_tool( $w->{'env'}, '-dry-run', '-layout', $w->{'layout'} );
        check( "parser refuses : $label", $exit != 0 && $out =~ $re )
            or print $out;
    }
    my $w = stub_world(
        qw| layout | => join '',
        grep { !m|^lv\.root| } split m|^|m, $LAYOUT
    );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, '-dry-run', '-layout', $w->{'layout'} );
    check( "parser refuses : no '/'",
        $exit != 0 && $out =~ m|no '/' mount point| );
    $w = stub_world(
        qw| layout | => join '',
        grep { !m|^user\.name| } split m|^|m, $LAYOUT
    );
    spew( $w->{'layout'},
        ( slurp( $w->{'layout'} ) // '' ) . "system.desktop = photonic\n" );
    ( $exit, $out )
        = run_tool( $w->{'env'}, '-dry-run', '-layout', $w->{'layout'} );
    check(
        'parser refuses : photonic without user.name',
        $exit != 0 && $out =~ m|photonic needs user\.name|
    );
}

## decimal sizes : exact bytes, whole MiB for sgdisk ##
{
    my $layout = $LAYOUT
        =~ s|^lv\.root        = 256M ext4|lv.root        = 42.5G ext4|mr;
    my $w = stub_world(
        qw| layout | => $layout,
        qw| disks |  =>
            [ "/dev/loop90|TESTSERIAL01|FAKE|" . ( 64 * $GiB ) . "|0" ]
    );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, '-dry-run', '-layout', $w->{'layout'} );
    check(
        'decimal size : dry run passes 43520M to the partition plan',
        $exit == 0
            && $out =~ m|lv root \.+ create \[ 43520M \]|
            && !writes($w)
    ) or print $out;
}

## safety refusals ##
my @refusals = (
    [   'wrong serial',
        { qw| disks | => [ "/dev/loop90|OTHER" . "SERIAL|FAKE|$GiB|0" ] },
        [], qr|no disk with serial TESTSERIAL01|
    ],
    [   '-wipe mismatch',
        {},
        [ '-wipe', 'OTHERSERIAL' ],
        qr|-wipe OTHERSERIAL does not match|
    ],
    [   'read-only disk',
        { qw| disks | => ["/dev/loop90|TESTSERIAL01|FAKE|$GiB|1"] },
        [], qr|read-only \[ blockdev --getro = 1 \]|
    ],
    [   'mounted disk',
        {   qw| state | => {
                'table.loop90' => "1 2048 4095 8300 old\n",
                qw| mounts |   => "/srv/elsewhere /dev/loop90p1\n"
            }
        },
        [],
        qr|/dev/loop90p1 is mounted on /srv/elsewhere|
    ],
    [   'swap in use',
        {   qw| state | => {
                'table.loop90' => "1 2048 4095 8200 sw\n",
                qw| fs |       => "/dev/loop90p1 swap u1\n",
                qw| mounts |   => "[SWAP] /dev/loop90p1\n"
            }
        },
        [],
        qr|in use as swap|
    ],
    [   'foreign lvm active',
        {   qw| state | => {
                'table.loop90' => "1 2048 2000000 8E00 x\n",
                qw| pv |       => "/dev/loop90p1 other-vg\n",
                qw| lv |       => "other-vg home 1000 1\n"
            }
        },
        [],
        qr|in use by lvm \[ vg other-vg active|
    ],
    [   'not a loop in a test root',
        { qw| disks | => ["/dev/sdz|TESTSERIAL01|FAKE|$GiB|0"] },
        [], qr|not a loop device|
    ],
    [   'layout vg on another disk',
        {   qw| disks | => [
                "/dev/loop90|TESTSERIAL0" . "1|FAKE|$GiB|0",
                "/dev/loop91|OTHER|FAKE|$GiB|0"
            ],
            qw| state | => {
                'table.loop91' => "1 2048 2000000 8E00 x\n",
                qw| pv |       => "/dev/loop91p1 test-vg\n"
            }
        },
        [ '-wipe', 'TESTSERIAL01', '-yes' ],
        qr|vg test-vg exists on /dev/loop91p1|
    ],
    [   'missing -wipe',
        {}, ['-yes'],
        qr|destructive actions planned and no -wipe TESTSERIAL01|
    ],
    [   'no terminal, no -yes',
        {},
        [ '-wipe', 'TESTSERIAL01' ],
        qr|no terminal|
    ],
);
foreach my $r (@refusals) {
    my ( $label, $world, $args, $re ) = @{$r};
    my $w      = stub_world( %{$world} );
    my $before = state_snap($w);
    my ( $exit, $out )
        = run_tool( $w->{'env'}, @{$args}, '-layout', $w->{'layout'} );
    check( "refused : $label", $exit != 0 && $out =~ $re ) or print $out;
    check( "refused : $label -- nothing written",
        not writes($w) && same_snapshot( $before, state_snap($w) ) );
}

## layout vg collisions : dry run refusals and allowed resume cases ##
{
    my $other_disk = "/dev/loop91|OTHER|FAKE|$GiB|0";
    my @cases      = (
        [   'another disk',
            {   qw| disks | =>
                    [ "/dev/loop90|TESTSERIAL01|FAKE|$GiB|0", $other_disk ],
                qw| state | => {
                    'table.loop91' => "1 2048 2000000 8E00 x\n",
                    qw| pv |       => "/dev/loop91p1 test-vg\n"
                }
            },
            FALSE,
            [qw| test-vg /dev/loop91p1 |]
        ],
        [   'the target disk',
            { qw| state | => { qw| pv | => "/dev/loop90p3 test-vg\n" } },
            TRUE, []
        ],
        [   'both disks',
            {   qw| disks | =>
                    [ "/dev/loop90|TESTSERIAL01|FAKE|$GiB|0", $other_disk ],
                qw| state | => {
                    'table.loop91' => "1 2048 2000000 8E00 x\n",
                    qw| pv |       => "/dev/loop90p3 "
                        . "test-vg\n/dev/loop91p1 test-vg\n"
                }
            },
            FALSE,
            [qw| test-vg /dev/loop90p3 /dev/loop91p1 |]
        ],
        [   'missing pv',
            {   qw| state | => {
                    qw| pv | => "unknown device test-vg\n[unknown] test-vg\n"
                }
            },
            FALSE,
            [qw| test-vg unknown device [unknown] |]
        ],
        [   'unrelated vg',
            {   qw| disks | =>
                    [ "/dev/loop90|TESTSERIAL01|FAKE|$GiB|0", $other_disk ],
                qw| state | => {
                    'table.loop91' => "1 2048 2000000 8E00 x\n",
                    qw| pv |       => "/dev/loop91p1 other-vg\n"
                }
            },
            TRUE,
            []
        ],
    );
    foreach my $case (@cases) {
        my ( $label, $world, $allowed, $named ) = @{$case};
        my $w      = stub_world( %{$world} );
        my $before = state_snap($w);
        my ( $exit, $out )
            = run_tool( $w->{'env'},
            qw| -dry-run -wipe TESTSERIAL01 -layout |,
            $w->{'layout'} );
        check(
            "vg collision dry run : $label",
            ( $allowed ? $exit == 0 : $exit != 0 )
                && not grep { index( $out, $ARG ) < 0 } @{$named}
        ) or print $out;
        check(
            "vg collision dry run : $label -- nothing written",
            not writes($w) && same_snapshot( $before, state_snap($w) )
        );
    }
}

## dry run : full plan, reads only ##
{
    my $w      = stub_world();
    my $before = state_snap($w);
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check( 'dry run : exit 0', $exit == 0 ) or print $out;
    check( 'dry run : plan lists the table and every mkfs',
        $out =~ m|table \.+ create| && count_of( qr|mkfs|, $out ) == 5 );
    check( 'dry run : no write command', !writes($w) );
    check( 'dry run : no mount',         !grep {m|^mount |} calls($w) );
    check( 'dry run : state unchanged',
        same_snapshot( $before, state_snap($w) ) );
    check( 'dry run : nothing in the test root',
        !%{ tree_snapshot( $w->{'root'} ) } && !-e "$w->{'root'}/mnt" );
}

## the whole chain, then a second run  net.wlan_config : the owner's    ##
## wpa_supplicant.conf is copied 0600, the wlan stanza goes active, the ##
## client packages come, the plan never shows the passphrase            ##
{
    my $secret   = 'pass-phrase-NOT-in-output';
    my $conf_dir = File::Temp::tempdir( CLEANUP => 1 );
    my $conf     = "$conf_dir/wpa_supplicant.conf";
    spew( $conf,
              "ctrl_interface=DIR=/run/wpa_supplicant\nnetwork={\n "
            . "   ssid=\"test-net\"\n    psk=\"$secret\"\n}\n" );
    chmod 0644, $conf;
    my $w
        = stub_world( qw| layout | => $LAYOUT . "net.wlan_config = $conf\n" );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check( 'wlan config dry run : exit 0, no passphrase in the plan',
        $exit == 0 && index( $out, $secret ) < 0 )
        or print $out;
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'wlan config chain : exit 0, no passphrase in the output',
        $exit == 0 && index( $out, $secret ) < 0 )
        or print $out;
    check( 'wlan config chain : a loose source is warned about',
        $out =~ m|readable by others| );
    my $t    = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $copy = "$t/etc/wpa_supplicant/wpa_supplicant.conf";
    check(
        'wlan config chain : copied as it is, mode 0600',
        ( slurp($copy) // '' ) eq ( slurp($conf) // 'x' )
            && ( ( stat $copy )[2] & 07777 ) == 0600
    );
    check(
        'wlan config chain : the wlan stanza is active with wpa-conf',
        ( slurp("$t/etc/network/interfaces") // '' )
            =~ m|^allow-hotplug /wl\*\nmapping wl\*\n    script /etc/network/p7-mapping\n    map p7-wlan\niface p7-wlan inet dhcp\n    wpa-conf /etc/wpa_supplicant/wpa_supplicant\.conf$|m
            && ( slurp("$t/etc/network/interfaces") // '' )
            !~ m|^# allow-hotplug|m
    );
    check(
        'wlan config chain : wpasupplicant and iw installed',
        -e "$t/var/lib/dpkg/info/wpasupplicant.list"
            && -e "$t/var/lib/dpkg/info/iw.list"
    );
}

my $chain_world;
{
    my $w = $chain_world = stub_world();
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'chain : exit 0', $exit == 0 ) or print $out;
    my @table = grep {length} split m|\n|,
        slurp("$w->{'state'}/table.loop90") // '';
    check(
        'chain : 3 partitions',
        @table == 3
            && $table[0] =~ m|EF00 efi$|
            && $table[2] =~ m|8E00 main$|
    );
    my $fs = slurp("$w->{'state'}/fs") // '';
    check( 'chain : 5 file systems', count_of( qr|\n|, $fs ) == 5 );
    check(
        'chain : lvs root rescue data',
        ( slurp("$w->{'state'}/lv") // '' ) =~ m|root.*\n.*rescue.*\n.*data|s
    );
    check( 'chain : all unmounted',
        !length( slurp("$w->{'state'}/mounts") // '' ) );
    check( 'chain : vg deactivated',
        ( slurp("$w->{'state'}/lv") // '' ) !~ m| 1$|m );
    my $t   = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $efi = "$w->{'state'}/store/_dev_loop90p1";
    check( 'chain : target left empty',
        !%{ tree_snapshot( $w->{'target'} ) } );
    my $fstab = slurp("$t/etc/fstab") // '';
    check(
        'chain : fstab by uuid',
        count_of( qr|^UUID=|m, $fstab ) == 4
            && $fstab =~ m|^UUID=\S+  /  ext4|m
    );
    check( 'chain : rescue lv not in fstab',
        $fstab !~ m|rescue| && count_of( qr|^UUID=\S+  /|m, $fstab ) == 4 );
    check( 'chain : hostname',
        ( slurp("$t/etc/hostname") // '' ) eq "testhost\n" );
    check( 'chain : locale',
        ( slurp("$t/etc/default/locale") // '' ) eq "LANG=C.UTF-8\n" );
    check( 'useradd : home directories below /users',
        ( slurp("$t/etc/default/useradd") // '' ) =~ m|^HOME=/users$|m );
    check(
        'chain : timezone Etc/UTC [ file and link ]',
        ( slurp("$t/etc/timezone") // '' ) eq "Etc/UTC\n"
            && ( readlink("$t/etc/localtime") // '' ) eq
            '/usr/share/zoneinfo/Etc/UTC'
    );
    check(
        'chain : wlan power saving untouched by default',
        !-e "$t/etc/udev/rules.d/72-p7-wlan-powersave.rules"
            && !-e "$t/var/lib/dpkg/info/iw.list"
    );
    check(
        'chain : ifupdown default, dhcp on en*, lo, no wlan, no networkd',
        ( slurp("$t/etc/network/interfaces") // '' )
            =~ m|^auto lo\niface lo inet loopback\n.*^allow-hotplug /en\*\nmapping en\*\n    script /etc/network/p7-mapping\n    map p7-wired\niface p7-wired inet dhcp$|ms
            && ( slurp("$t/etc/network/interfaces") // '' ) !~ m|wlan|
            && !-e "$t/etc/systemd/network"
            && !-e "$t/etc/systemd/system/multi-user.target.wants"
    ) or print slurp("$t/etc/network/interfaces") // '';
    check(
        'chain : ifupdown + dhcpcd-base installed, no isc-dhcp-client',
        -e "$t/var/lib/dpkg/info/ifupdown.list"
            && -e "$t/var/lib/dpkg/info/dhcpcd-base.list"
            && ( grep {m|apt-get -q -y install ifupdown dhcpcd-base|}
            calls($w) )
            && !grep {m|isc-dhcp-client|} calls($w)
    );
    check(
        'chain : link-local off by default writes and installs nothing',
        !-e "$t/etc/network/interfaces.d/000-p7-linklocal"
            && !-e "$t/etc/network/if-up.d/linklocal-address-if-up"
            && !-e "$t/var/lib/dpkg/info/iputils-arping.list"
    );
    check(
        "chain : the host's resolv.conf removed, none written",
        !-e "$t/etc/resolv.conf" && !-l "$t/etc/resolv.conf"
    );
    check(
        'chain : no password -> locked, in the report',
        !length( slurp("$w->{'state'}/secrets") // '' )
            && $out =~ m|report.*user builder \.+ created.*locked|s
    ) or print $out;
    check(
        'chain : user created [ locked in a test root ]',
        ( slurp("$t/etc/passwd") // '' ) =~ m|^builder:|m
    );
    check(
        'user ssh key : fresh ed25519 pair, private 0600, public 0644',
        ( slurp("$t/users/builder/.ssh/id_ed25519.pub") // '' )
            =~ m|^ssh-ed25519 |
            && ( ( stat("$t/users/builder/.ssh") )[2] & 07777 ) == 0700
            && ( ( stat("$t/users/builder/.ssh/id_ed25519") )[2] & 07777 )
            == 0600
            && ( ( stat("$t/users/builder/.ssh/id_ed25519.pub") )[2] & 07777 )
            == 0644
            && index( $out, slurp("$t/users/builder/.ssh/id_ed25519") ) < 0
    );
    check(
        'chain : grub-efi removable, no nvram',
        -f "$efi/EFI/BOOT/BOOTX64.EFI"
            && grep {m|grub-install .*--removable --no-nvram|} calls($w)
    );
    check(
        'chain : console look and dark readable grub files',
        ( slurp("$t/etc/default/console-setup") // '' )
            =~ m|^ACTIVE_CONSOLES="/dev/tty\[1-6\]"\nCHARMAP="UTF-8"\nCODESET="guess"\nFONTFACE="Terminus"\nFONTSIZE="16x32"$|m
            && ( slurp("$t/etc/default/grub.d/p7-look.cfg") // '' )
            =~ m|^GRUB_CMDLINE_LINUX="\$GRUB_CMDLINE_LINUX fbcon=font:TER16x32 vt\.default_red=0,204,(?:\d+,){13}\d+ vt|m
            && ( slurp("$t/etc/default/grub.d/p7-look.cfg") // '' )
            =~ m|^GRUB_FONT=/boot/grub/fonts/p7-look\.pf2\nGRUB_GFXMODE=auto$|m
            && -x "$t/etc/grub.d/06_p7-look"
            && ( slurp("$t/etc/grub.d/06_p7-look") // '' )
            =~ m|\nexec tail -n \+4 "\$0"\nset color_normal=|
            && qx|sh $t/etc/grub.d/06_p7-look|
            =~ m|\Aset color_normal=.*^set menu_color_highlight=light-magenta/blue$|ms
    );
    check(
        'chain : look packages installed',
        -e "$t/var/lib/dpkg/info/console-setup.list"
            && -e "$t/var/lib/dpkg/info/kbd.list"
            && -e "$t/var/lib/dpkg/info/fonts-dejavu-mono.list"
    );
    check(
        'chain : grub font generated by the expected call',
        -f "$w->{'state'}/store/_dev_loop90p2/grub/fonts/p7-look.pf2"
            && scalar grep {
            m|grub-mkfont -s 32 -o /boot/grub/fonts/p7-look\.pf2 /usr/share/fonts/truetype/dejavu/DejaVuSansMono\.ttf|
            } calls($w)
    );
    check(
        'chain : p7-install ran in the chroot',
        -d "$t/usr/local/protocol-7/.git"
            && grep {m|chroot .*p7-install -no-hw -profile minimal|} calls($w)
    );
    check( 'chain : report section',
        $out =~ m|report| && $out =~ m|host build \.+ ok| );
    check(
        'desktop : none by default',
        !-e "$t/etc/protocol-7/host-config/v7-zenki.cfg"
            && !-e "$t/etc/X11/Xwrapper.config"
            && !-e "$t/users/builder/.config/openbox/rc.xml"
    );

    my $before_state = state_snap($w);
    my $before_tree  = tree_snapshot( $w->{'root'} );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'second run : exit 0 without -wipe \ -yes', $exit == 0 )
        or print $out;
    check( 'second run : no write command', !writes($w) )
        or print join "\n", writes($w), '';
    check( 'second run : no confirmation', $out !~ m|destructive|i );
    check( 'second run : state unchanged',
        same_snapshot( $before_state, state_snap($w) ) );
    check( 'second run : tree unchanged',
        same_snapshot( $before_tree, tree_snapshot( $w->{'root'} ) ) );
    check( 'second run : report says none', $out =~ m|changes \.+ none| );
}

## user ssh key : default keep on a rebuild, an explicit new key replaces ##
## it                                                                     ##
{
    my $w = stub_world();
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    my $t       = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $private = "$t/users/builder/.ssh/id_ed25519";
    my $public  = "$t/users/builder/.ssh/id_ed25519.pub";
    spew( $private, "old-private-NOT-in-output\n" );
    spew( $public,  "ssh-ed25519 AAAAold builder\@old\n" );
    my $mount_old = sub {
        make_path( $w->{'target'} );
        local %ENV = ( %ENV, %{ $w->{'env'} } );
        system( "$w->{'fake'}/mount", '/dev/mapper/test--vg-root',
            $w->{'target'} ) == 0
            or die 'fake old tree mount failed';
    };
    $w->{'env'}{'FAKE_REBUILD_REMOVE_USER_SSH'}
        = "$w->{'target'}/users/builder/.ssh/id_ed25519";
    $mount_old->();
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'user ssh key : rebuild default '
            . 'keeps the old pair, no private output',
        $exit == 0
            && ( slurp($private) // '' ) eq "old-private-NOT-in-output\n"
            && ( slurp($public)  // '' ) eq
            "ssh-ed25519 AAAAold builder\@old\n"
            && index( $out, 'old-private-NOT-in-output' ) < 0
            && $out =~ m|user ssh key \.+ carried over|
            && !grep {m|ssh-keygen .*id_ed25519|} calls($w)
    ) or print $out;

    $w->{'env'}{'P7_HOST_BUILD_TEST_USER_SSH_CHOICE'} = 'new';
    $mount_old->();
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'user ssh key : explicit new generates '
            . 'ed25519 without private output',
        $exit == 0
            && ( slurp($private) // '' ) =~ m|^generated-private-|
            && ( slurp($public)  // '' ) =~ m|^ssh-ed25519 AAAAgenerated |
            && index( $out, slurp($private) ) < 0
            && grep {
            m|ssh-keygen -q -t ed25519 -N  -f /users/builder/\.ssh/id_ed25519|
            } calls($w)
    ) or print $out;
}

## link-local : the parent's post-up invokes the real-name alias contract ##
{
    my $w = stub_world( qw| layout | => $LAYOUT . "net.linklocal = yes\n" );
    my @args = ( qw| -yes -wipe TESTSERIAL01 -layout |, $w->{'layout'} );
    my ( $exit, $out ) = run_tool( $w->{'env'}, @args );
    check( 'link-local chain : exit 0', $exit == 0 ) or print $out;
    my $t         = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $conf_path = "$t/etc/network/interfaces.d/000-p7-linklocal";
    my $hook_path = "$t/etc/network/if-up.d/linklocal-address-if-up";
    my $conf      = slurp($conf_path) // '';
    check(
        'link-local chain : wired post-up uses the real parent name',
        $conf
            =~ m|^allow-hotplug /en\*\nmapping en\*\n.*^iface p7-wired inet dhcp\n    post-up env IFACE="\$IFACE:1" ADDRFAM=inet METHOD=manual PHASE=post-up /etc/network/if-up\.d/linklocal-address-if-up$|ms
            && $conf !~ m|^iface en\*|m
            && ( slurp("$t/etc/network/interfaces") // '' ) !~ m|p7-wired|
    ) or print $conf;
    check(
        'link-local chain : hook copied from the repo, mode 0755',
        ( slurp($hook_path) // '' ) eq
            ( slurp("$repo/bin/admin/linklocal-address-if-up") // 'x' )
            && ( ( stat $hook_path )[2] & 07777 ) == 0755
    );
    check(
        'link-local chain : iputils-arping installed',
        -e "$t/var/lib/dpkg/info/iputils-arping.list"
            && grep {
            m|apt-get -q -y install ifupdown dhcpcd-base iputils-arping|
            } calls($w)
    );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'link-local second run : exit 0, no writes',
        $exit == 0 && !writes($w) )
        or print $out;
}

## fixed interface names : mac order, exact stanzas and link-local hooks ##
if ($full) {
    my $conf_dir = File::Temp::tempdir( CLEANUP => 1 );
    my $conf     = "$conf_dir/wpa_supplicant.conf";
    spew( $conf,
              "ctrl_interface=DIR=/run/wpa_supplicant\nnetwork={\n   "
            . " ssid=\"named-net\"\n    psk=\"not-in-the-plan\"\n}\n" );
    my $named_layout = $LAYOUT . <<EOL;
net.linklocal = yes
net.names = p7wire%03d p7wlan%03d
net.names_true = yes
net.mac.enp1s0 = 02:00:00:00:00:01
net.mac.enp2s0 = 02:00:00:00:00:02
net.wlan_mac.wlp3s0 = 02:00:00:00:00:03
net.wlan_config = $conf
EOL
    my @cards = (
        [qw| wired enp1s0 02:00:00:00:00:01 p7wire003 |],
        [qw| wired enp2s0 02:00:00:00:00:02 p7wire005 |],
        [qw| wlan wlp3s0 02:00:00:00:00:03 p7wlan010 |],
    );
    my $w = stub_world( qw| layout | => $named_layout );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -layout |, $w->{'layout'} );
    my $plan_out = $out;
    check(
        'ifname dry run : every mac maps to its ordered true name',
        $exit == 0 && !grep { index( $out, "$ARG->[2] -> $ARG->[3]" ) < 0 }
            @cards
    ) or print $out;
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check( 'ifname chain : exit 0', $exit == 0 ) or print $out;
    my $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    ## udev applies only the first .link matching a mac : a named wired ##
    ## card's wake on lan lives in its name link, no second wol link    ##
    check(
        'ifname chain : one exact mac .link per card, wired with wake on lan',
        !grep {
            my ( $kind, $iface, $mac, $name ) = @{$ARG};
            ( slurp("$t/etc/systemd/network/10-p7-$name.link") // '' ) ne (
                $kind eq 'wired'
                ? "## written by p7-host-build [ net.names, net.mac.$iface "
                    . "]\n[Match]\nMACAddress=$mac\n\n[Link]\nName=$name\nM"
                    . "ACAddressPolicy=persistent\nWakeOnLan=magic\n"
                : "## written by p7-host-build [ net.names "
                    . "]\n[Match]\nMACAddress=$mac\n\n[Link]\nName=$name\n"
            )
        } @cards
    );
    check(
        'ifname chain : wol rows name the card by its given name',
        $out        =~ m|wol p7wire003 \.+ |
            && $out =~ m|wol p7wire005 \.+ |
            && $out !~ m|wol enp1s0|
            && $out =~ m|wol device p7wire003|
    ) or print $out;
    check(
        'ifname dry run : the planned wol rows use the given name too',
        $plan_out =~ m|wol p7wire003| && $plan_out !~ m|wol enp1s0|
    ) or print $plan_out;
    check( 'ifname chain : no separate wol link competes for a named card',
        !glob("$t/etc/systemd/network/50-p7-wol-*.link") );
    my $post
        = '    post-up env IFACE="$IFACE:1" ADDRFAM=inet METHOD=manual '
        . 'PHASE=post-up /etc/network/if-up.d/linklocal-address-if-up';
    my $wired_want
        = "## written by p7-host-build [ net.linklocal = yes ]\n" . join '',
        map {
        my ( $kind, $iface, $mac, $name ) = @{$ARG};
        ( $iface eq 'enp2s0' ? "\n" : '' )
            . "## wired [ net.mac.$iface ]\nallow-hotplug "
            . "$name\niface $name inet dhcp\n$post\n";
        } @cards[ 0, 1 ];
    my $wired = slurp("$t/etc/network/interfaces.d/000-p7-linklocal") // '';
    check( 'ifname chain : wired stanzas keep mac order and exact post-up',
        $wired eq $wired_want )
        or print $wired;
    my $interfaces = slurp("$t/etc/network/interfaces") // '';
    check(
        'ifname chain : active wlan stanza uses the exact name',
        $interfaces
            =~ m|^allow-hotplug p7wlan010\niface p7wlan010 inet dhcp\n    wpa-conf /etc/wpa_supplicant/wpa_supplicant\.conf$|m
            && $interfaces !~ m|^mapping |m
            && $interfaces !~ m|/wl\*|
    ) or print $interfaces;

    my $plain_layout
        = $named_layout =~ s|net\.names_true = yes|net.names_true = no|r;
    $w = stub_world( qw| layout | => $plain_layout );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    check(
        'ifname chain : names_true = no gives plain 0, 1, 2',
        $exit == 0
            && -e "$t/etc/systemd/network/10-p7-p7wire000.link"
            && -e "$t/etc/systemd/network/10-p7-p7wire001.link"
            && -e "$t/etc/systemd/network/10-p7-p7wlan000.link"
    ) or print $out;

    my $networkd_layout
        = $named_layout =~ s|net\.linklocal = yes|net.backend = networkd|r;
    $networkd_layout = join '',
        grep { !m|\Anet\.wlan_config\s| } split m|^|m, $networkd_layout;
    $w = stub_world( qw| layout | => $networkd_layout );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    check(
        'ifname chain : networkd matches every exact wired and wlan name',
        $exit == 0
            && (
            slurp(
                "$t/etc/systemd/network/" . '20-p7-wired-p7wire003.network'
            ) // ''
            ) =~ m|^Name=p7wire003$|m
            && (
            slurp(
                "$t/etc/systemd/network/" . '20-p7-wired-p7wire005.network'
            ) // ''
            ) =~ m|^Name=p7wire005$|m
            && (
            slurp(
                      "$t/etc/systemd/network/"
                    . '25-p7-wlan-p7wlan010.network.disabled'
            ) // ''
            ) =~ m|^Name=p7wlan010$|m
    ) or print $out;

    my $pattern_layout = join '',
        grep { !m|\Anet\.names(?:_true)?\s| } split m|^|m, $named_layout;
    $w = stub_world( qw| layout | => $pattern_layout );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    $t          = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    $wired      = slurp("$t/etc/network/interfaces.d/000-p7-linklocal") // '';
    $interfaces = slurp("$t/etc/network/interfaces")                    // '';
    check(
        'ifname chain : without net.names the pattern forms stay unchanged',
        $exit == 0
            && $wired      =~ m|^allow-hotplug /en\*\nmapping en\*|m
            && $wired      =~ m|^iface p7-wired inet dhcp$|m
            && $interfaces =~ m|^allow-hotplug /wl\*\nmapping wl\*|m
            && $interfaces =~ m|^iface p7-wlan inet dhcp$|m
            && !glob("$t/etc/systemd/network/10-p7-*.link")
    ) or print $out, $wired, $interfaces;
}

## photonic desktop : additive config, ownership, conflicts, idempotence ##
##[ what the first built host lacked ]########################################

if ($full) {
    my $layout = $LAYOUT . <<'EOL';
user.uid        = 5007
system.service  = yes
system.hardware = hw-test-laptop
EOL
    my $w    = stub_world( qw| layout | => $layout );
    my @args = ( qw| -yes -wipe TESTSERIAL01 -layout |, $w->{'layout'} );
    my ( $exit, $out ) = run_tool( $w->{'env'}, @args );
    my $t      = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $passwd = slurp("$t/etc/passwd") // '';
    my $wants  = "$t/etc/systemd/system/multi-user.target.wants";
    check( 'host gaps : exit 0',   $exit == 0 ) or print $out;
    check( 'host gaps : user.uid', $passwd =~ m|^builder:x:5007:5007:|m );
    check(
        'host gaps : sudo installed, the user is in its group',
        -e "$t/var/lib/dpkg/info/sudo.list"
            && ( slurp("$t/etc/group") // '' ) =~ m|^sudo:x:27:builder$|m
    );
    check(
        'host gaps : service = yes enables it',
        -l "$wants/Protocol-7.service"
    );
    check(
        'host gaps : hardware profile with its firmware source',
        ( slurp("$t/usr/local/protocol-7/var/sys-deps/tracked.yaml") // '' )
            =~ m|pkg: hw-test-laptop|
            && ( slurp("$t/etc/apt/sources.list") // '' )
            =~ m|^deb \S+ trixie main non-free-firmware$|m
    );
    check(
        'host gaps : the time source comes without being asked for',
        ( slurp("$t/usr/local/protocol-7/var/sys-deps/tracked.yaml") // '' )
            =~ m|pkg: time-source|
    );

    CORE::unlink( "$wants/Protocol-7.service",
        "$t/var/lib/dpkg/info/sudo.list" );
    spew( "$t/etc/group", "root:x:0:\nsudo:x:27:\n" );
    ( $exit, $out ) = run_tool( $w->{'env'}, @args );
    check(
        'host gaps : a later run repairs sudo, its group and the service',
        $exit == 0
            && -l "$wants/Protocol-7.service"
            && -e "$t/var/lib/dpkg/info/sudo.list"
            && ( slurp("$t/etc/group") // '' ) =~ m|^sudo:x:27:builder$|m
    ) or print $out;

    ## a checkout from an earlier build that predates a needed profile :  ##
    ## p7-install runs again [ it fast-forwards ], then the profile ; -nc ##
    ## reaches the child tools as NO_COLOR                                ##
    my $tracked = "$t/usr/local/protocol-7/var/sys-deps/tracked.yaml";
    spew( "$t/usr/local/protocol-7/.deps/profiles.yaml",
              "profiles:\n  minimal:\n    apt: "
            . "[]\n  hw-test-laptop:\n    apt: []\n" );
    ( my $kept = slurp($tracked) // '' )
        =~ s|^\s+- pkg: time-source\n(?:\s+\w.*\n)*||m;
    spew( $tracked, $kept );
    my $before = () = grep {m|p7-install -no-hw|} calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, @args, '-nc' );
    my $after = () = grep {m|p7-install -no-hw|} calls($w);
    check(
        'host gaps : a checkout without a needed profile -- p7-install again',
        $exit == 0
            && $out =~ m|the checkout lacks \[ time-source \]|
            && $after == $before + 1
            && ( slurp($tracked) // '' ) =~ m|pkg: time-source|
    ) or print "p7-install $before -> $after\n", $out;
    check(
        'host gaps : -nc reaches the child tools as NO_COLOR',
        ( slurp("$w->{'state'}/no-color") // '' ) =~ m|/p7-install -no-hw|
    );

    $w
        = stub_world( qw| layout | => $LAYOUT
            . "user.sudo = no\nsystem.time_source = none\n" );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    check(
        'host gaps : user.sudo = no leaves it out and says so',
        $exit == 0
            && !-e "$t/var/lib/dpkg/info/sudo.list"
            && $out =~ m|root is locked|
    );
    check(
        'host gaps : system.time_source = none leaves it out',
        ( slurp("$t/usr/local/protocol-7/var/sys-deps/tracked.yaml") // '' )
            !~ m|time-source|
    );

    foreach my $bad (
        'user.uid = 12',
        'user.sudo = maybe',
        'system.hardware = minimal',
        'system.time_source = ntp'
    ) {
        $w = stub_world( qw| layout | => "$LAYOUT$bad\n" );
        ( $exit, $out )
            = run_tool( $w->{'env'}, qw| -dry-run -layout |, $w->{'layout'} );
        check( "host gaps : refused : $bad", $exit != 0 );
    }
}

if ($full) {
    my $w = stub_world(
        qw| layout | => $LAYOUT . "system.desktop = photonic\n" );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'desktop : chain exit 0', $exit == 0 ) or print $out;
    my $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    check(
        'desktop : additional profile through the new checkout',
        grep {m|chroot .*protocol-7/bin/p7-deps install photonic-desktop|}
            calls($w)
    );
    check(
        'desktop : user joins the protocol-7 group once',
        1 == grep {m|usermod -a -G protocol-7 |} calls($w)
    );
    check( 'desktop : service enabled with photonic',
        grep {m|p7-install -no-hw -profile minimal -enable|} calls($w) );
    check(
        'desktop : debian openbox installed when absent',
        -x "$t/usr/bin/openbox" && grep {m|apt-get -q -y install openbox|}
            calls($w)
    );
    check(
        'desktop : a new overlay starts with its comment line',
        ( slurp("$t/etc/protocol-7/host-config/v7-zenki.cfg") // '' )
            =~ m|\A## added by p7-host-build|
    );
    check(
        'desktop : overlays added',
        ( slurp("$t/etc/protocol-7/host-config/v7-zenki.cfg") // '' )
            =~ m|load\.start_setup = desktop-login\nv7-zenki\.cfg\.auto_install_deps = yes\nv7-zenki\.cfg\.login_session_zenki = compositor protocol-7-menu|
            && ( slurp("$t/etc/protocol-7/host-config/X-11.cfg") // '' )
            =~ m|X-11\.auto-conf\.non-root-setup = yes\nX-11\.mode = xorg|
            && (
            slurp( "$t/etc/protocol-7/host-" . "config/login-screen.cfg" )
            // '' ) =~ m|login-screen\.auth\.allow = builder|
    );
    check(
        'desktop : xwrapper values',
        ( slurp("$t/etc/X11/Xwrapper.config") // '' ) eq
            "allowed_users = anybody\nneeds_root_rights = yes\n"
    );
    check(
        'desktop : maintained openbox source with adjusted home',
        (   slurp(
                      "$t/usr/local/protocol-7/cfg/ze"
                    . "nki/openbox/openbox.builder.xml"
            ) // ''
            ) =~ m|/users/builder/bin/rofi|
            && (
            slurp(
                      "$t/usr/local/protocol-7/cfg/ze"
                    . "nki/openbox/openbox.builder.xml"
            ) // ''
            ) !~ m|taeki|
    );
    check(
        'desktop : base installed once as the user',
        -f "$t/users/builder/.config/openbox/rc.xml"
            && ( slurp("$w->{'state'}/ownership") // '' ) eq
            "--userspec=1000:1000\n"
    );

    spew( "$t/etc/protocol-7/host-config/v7-zenki.cfg",
              "foreign = kept\nload.start_setup = "
            . "other\nv7-zenki.cfg.login_session_zenki = compositor "
            . "protocol-7-menu\n" );
    spew( "$t/etc/X11/Xwrapper.config",
              "# foreign comment\nallowed_users "
            . "= console\nneeds_root_rights = no\n" );
    spew( "$t/usr/local/protocol-7/cfg/zenki/openbox/openbox.builder.xml",
        "user customization\n" );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'desktop : conflicting values reported and kept',
        $exit == 0 && $out =~ m|kept conflict.*load\.start_setup|s
    ) or print $out;
    check(
        'desktop : foreign and conflicting lines kept',
        index(
            slurp("$t/etc/protocol-7/host-config/v7-zenki.cfg") // '',
            "foreign = kept\nload.start_setup = "
                . "other\nv7-zenki.cfg.login_session_zenki = compositor "
                . "protocol-7-menu\n"
            ) == 0
            && (
            slurp(
                      "$t/usr/local/protocol-7/cfg/ze"
                    . "nki/openbox/openbox.builder.xml"
            ) // ''
            ) eq "user customization\n"
    );
    check(
        'desktop : xwrapper foreign line kept, required values changed',
        ( slurp("$t/etc/X11/Xwrapper.config") // '' ) eq
            "# foreign comment\nallowed_users = "
            . "anybody\nneeds_root_rights = yes\n"
    );
    my $before = state_snap($w);
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'desktop : reconciled second run writes nothing', !writes($w) )
        or print join "\n", calls($w), '';
    check( 'desktop : reconciled second run leaves state unchanged',
        same_snapshot( $before, state_snap($w) ) );
    check(
        'desktop : no repeated desktop install',
        !grep {m|p7-desktop install|} calls($w)
    );

    reset_calls($w);
    ( $exit, $out )
        = run_tool( $w->{'env'}, '-dry-run', '-layout', $w->{'layout'} );
    check(
        'desktop : dry run lists the step and writes nothing',
        $exit == 0 && $out =~ m|photonic-desktop.*desktop|s && !writes($w)
    ) or print $out;
}

## photonic defaults and -no-p7 ##
if ($full) {
    my $layout = join '',
        grep { !m#\Asystem\.(?:profile|service)# } split m|^|m, $LAYOUT;
    my $w = stub_world(
        qw| layout | => $layout . "system.desktop = photonic\n" );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check(
        'desktop : base profile first, desktop profiles on top',
        $exit == 0
            && ( grep {m|p7-install -no-hw -enable|} calls($w) )
            && 3 ==
            grep {m{p7-deps install (runtime|zenka-common|photonic-desktop)}}
            calls($w)
    ) or print $out;

    $w = stub_world(
        qw| layout | => $LAYOUT . "system.desktop = photonic\n" );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -no-p7 -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    my $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    check(
        'desktop : -no-p7 skips the step',
        $exit == 0
            && $out =~ m|desktop \.+ skipped.*-no-p7|s
            && !-e "$t/etc/X11/Xwrapper.config"
            && !grep {m|p7-desktop|} calls($w)
    );
}

## -proxy \ -cache-dir : for the downloads only ##
{
    my $w     = stub_world();
    my $cache = tempdir( qw| CLEANUP | => 1 );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -proxy |,
        'http://192.0.2.1:4040', '-cache-dir', $cache, '-layout',
        $w->{'layout'} );
    check( 'proxy : chain exit 0', $exit == 0 ) or print $out;
    my @apt = grep {m|apt-get|} calls($w);
    check( 'proxy : every apt call in the new system',
        @apt && @apt == grep {m|http_proxy=http://192\.0\.2\.1:4040 |} @apt );
    check(
        'cache : debootstrap and apt use it',
        ( grep {m|^debootstrap .*--cache-dir=\Q$cache\E |} calls($w) )
            && grep {m|^mount --bind \Q$cache\E \S+/var/cache/apt/archives$|}
            calls($w)
    );
    check( 'cache : unmounted',
        !length( slurp("$w->{'state'}/mounts") // '' ) );

    foreach my $bad (
        [ '-proxy',     'http://user:pw@192.0.2.1:1', qr|-proxy : http| ],
        [ '-proxy',     'socks5://192.0.2.1:1',       qr|-proxy : http| ],
        [ '-cache-dir', "$cache/none",                qr|not a directory| ],
    ) {
        my $b = stub_world();
        ( $exit, $out ) = run_tool(
            $b->{'env'},
            @{$bad}[ 0, 1 ],
            qw| -wipe TESTSERIAL01 -yes -layout |,
            $b->{'layout'}
        );
        check( "refused : $bad->[0] $bad->[1]",
            $exit != 0 && $out =~ $bad->[2] && !writes($b) );
    }
}

## a stopped p7-install runs again, its checkout is no proof ##
{
    my $w = stub_world();
    spew( "$w->{'state'}/p7-install-fails", '1' );
    my ($exit) = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'p7-install fails : the build stops', $exit != 0 );
    unlink "$w->{'state'}/p7-install-fails";
    reset_calls($w);
    my $out;
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'p7-install failed : the next run repeats it',
        $exit == 0 && grep {m|p7-host-build/p7-install|} calls($w)
    ) or print $out;
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'p7-install done : not repeated',
        $exit == 0 && !grep {m|p7-host-build/p7-install|} calls($w) );
}

## several systems on one disk : one grub menu in the main system ##
my $MULTI_LAYOUT
    = $LAYOUT =~ s{^(lv\.data .*)$}{lv.exp         = 32M xfs\n$1}mr . <<'EOL';
system.rescue.lv       = lv.rescue
system.rescue.suite    = trixie
system.exp.lv          = lv.exp
system.exp.suite       = unstable
system.exp.profile     = base
system.exp.hostname    = testhost-lab
EOL

sub multi_checks {
    my ( $w, $label ) = @ARG;
    my $main = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $menu = slurp("$main/etc/grub.d/41_p7-systems") // '';
    my %uuid = map { my @x = split ' '; ( $x[0] => $x[2] ) }
        grep {length} split m|\n|, slurp("$w->{'state'}/fs") // '';
    check(
        "$label : menu lists both systems by uuid",
        count_of( qr|^menuentry |m, $menu ) == 2
            && $menu =~ m|'rescue \[ trixie, testhost-rescue \]'|
            && $menu =~ m|'exp \[ unstable, testhost-lab \]'|
            && index( $menu,
            "--set=root $uuid{'/dev/mapper/test--vg-rescue'}" ) >= 0
            && index( $menu, "--set=root $uuid{'/dev/mapper/test--vg-exp'}" )
            >= 0
            && $menu =~ m|insmod xfs|
            && $menu =~ m|insmod ext2|
    ) or print $menu;
    check(
        "$label : menu file executable",
        -x "$main/etc/grub.d/41_p7-systems"
    );
    check(
        "$label : further menu entries carry the look parameters",
        count_of( qr|fbcon=font:TER16x32|, $menu ) == 2
            && count_of( qr|vt\.default_red=|, $menu ) == 2
    );
    check(
        "$label : os-prober off",
        ( slurp("$main/etc/default/grub.d/p7-host-build.cfg") // '' )
            =~ m|^GRUB_DISABLE_OS_PROBER=true$|m
    );

    foreach my $s (
        [qw| rescue testhost-rescue minimal |],
        [qw| exp testhost-lab base |]
    ) {
        my $t     = "$w->{'state'}/store/_dev_mapper_test--vg-$s->[0]";
        my $fstab = slurp("$t/etc/fstab") // '';
        check(
            "$label : $s->[0] has its own tree, host name, root fstab",
            -f "$t/etc/debian_version"
                && ( slurp("$t/etc/hostname") // '' ) eq "$s->[1]\n"
                && count_of( qr|^UUID=|m, $fstab ) == 1
                && $fstab =~ m|^UUID=\S+  /  |m
        ) or print $fstab;
        check(
            "$label : $s->[0] kernel, no grub of its own",
            -f "$t/boot/vmlinuz-6.12-fake" && !-e "$t/boot/efi"
        );
        check( "$label : $s->[0] p7-install, profile $s->[2]",
            -d "$t/usr/local/protocol-7/.git" );
        check(
            "$label : $s->[0] console look, no grub look or font package",
            -f "$t/etc/default/console-setup"
                && -e "$t/var/lib/dpkg/info/console-setup.list"
                && -e "$t/var/lib/dpkg/info/kbd.list"
                && !-e "$t/etc/default/grub.d/p7-look.cfg"
                && !-e "$t/var/lib/dpkg/info/fonts-dejavu-mono.list"
        );
    }
}
if ($full) {
    my $w = stub_world( qw| layout | => $MULTI_LAYOUT );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check( 'multi dry run : exit 0', $exit == 0 ) or print $out;
    check(
        'multi dry run : plan lists both systems and the menu',
        $out        =~ m|system rescue|
            && $out =~ m|system exp|
            && $out =~ m|menu entries \.+ if differing \[ 2 systems|
    ) or print $out;
    check( 'multi dry run : no write command', !writes($w) );
    check(
        'multi dry run : nothing in the test root',
        !%{ tree_snapshot( $w->{'root'} ) }
    );

    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'multi chain : exit 0', $exit == 0 ) or print $out;
    my @boot = grep {m|^debootstrap|} calls($w);
    check(
        'multi chain : three debootstraps, suites per system',
        @boot == 3
            && ( grep {m| trixie \S+/testhost\.rescue |} @boot )
            && ( grep {m| unstable \S+/testhost\.exp |} @boot )
    ) or print join "\n", @boot, '';
    check(
        'multi chain : p7-install profiles per system',
        ( grep {m|p7-install -no-hw -profile base|} calls($w) )
            && ( grep {m|p7-install -no-hw -profile minimal|} calls($w) )
    );
    check(
        'multi chain : one grub-install, in the main tree',
        (   grep {m|^chroot \S+/testhost /.*grub-install .*x86_64-efi|}
                calls($w)
        ) == 1
    ) or print join "\n", grep {m|grub-install|} calls($w), '';
    check( 'multi chain : all unmounted',
        !length( slurp("$w->{'state'}/mounts") // '' ) );
    multi_checks( $w, 'multi chain' );

    my $before_state = state_snap($w);
    my $before_tree  = tree_snapshot( $w->{'root'} );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'multi second run : exit 0',           $exit == 0 ) or print $out;
    check( 'multi second run : no write command', !writes($w) )
        or print join "\n", writes($w), '';
    check(
        'multi second run : state unchanged',
        same_snapshot( $before_state, state_snap($w) )
    );
    check( 'multi second run : tree unchanged',
        same_snapshot( $before_tree, tree_snapshot( $w->{'root'} ) ) );
    check( 'multi second run : report says none',
        $out =~ m|changes \.+ none| )
        or print $out;
}

## network \ timezone \ locale per system, the password from -password-fd ##
if ($full) {
    my $layout = $MULTI_LAYOUT . <<'EOL';
system.timezone        = Europe/Berlin
system.locale          = de_DE.UTF-8
net.backend            = networkd
net.wlan               = wl*
net.wlan_powersave     = off
system.rescue.timezone = UTC
system.rescue.net.backend = ifupdown
system.exp.net.backend = none
system.exp.locale      = C.UTF-8
EOL
    my $w = stub_world( qw| layout | => $layout );
    $w->{'env'}{'FAKE_ISC'} = 1;
    my $pw = 'fd-pass:word with spaces';
    my ( $exit, $out ) = run_tool_pw(
        $w->{'env'}, $pw,
        qw| -dry-run -password-fd 3 |,
        qw| -wipe TESTSERIAL01 -layout |,
        $w->{'layout'}
    );
    check(
        'config dry run : exit 0, plan names fd, nothing written',
        $exit == 0 && $out =~ m|password from fd 3| && !writes($w)
    ) or print $out;
    ( $exit, $out ) = run_tool_pw(
        $w->{'env'}, $pw,
        qw| -password-fd 3 -yes |,
        qw| -wipe TESTSERIAL01 -layout |,
        $w->{'layout'}
    );
    check( 'config chain : exit 0', $exit == 0 ) or print $out;
    my $st = sub {"$w->{'state'}/store/_dev_mapper_test--vg-$ARG[0]"};
    check(
        'config chain : password on chpasswd stdin, once per system',
        ( slurp("$w->{'state'}/chpasswd.in") // '' ) eq "builder:$pw\n" x 3
    );
    check(
        'config chain : password never on argv',
        !grep { index( $ARG, 'fd-pass' ) >= 0 } calls($w)
    );
    check(
        'config chain : timezone per system, main as default',
        ( slurp( $st->('root') . '/etc/timezone' ) // '' ) eq
            "Europe/Berlin\n"
            && ( slurp( $st->('rescue') . '/etc/timezone' ) // '' ) eq "UTC\n"
            && ( readlink( $st->('exp') . '/etc/localtime' ) // '' ) eq
            '/usr/share/zoneinfo/Europe/Berlin'
    );
    check(
        'config chain : locale per system, generated where needed',
        ( slurp( $st->('rescue') . '/etc/default/locale' ) // '' ) eq
            "LANG=de_DE.UTF-8\n"
            && ( slurp( $st->('exp') . '/etc/default/locale' ) // '' ) eq
            "LANG=C.UTF-8\n"
            && ( slurp( $st->('root') . '/etc/locale.gen' ) // '' )
            =~ m|^de_DE\.UTF-8 UTF-8$|m
    );
    my $wlan = $st->('root') . '/etc/systemd/network/25-p7-wlan.network';
    my $nd   = "etc/systemd/system/multi-user.target.wants/"
        . 'systemd-networkd.service';
    check(
        'config chain : networkd main [ wired, enabled, wlan stub off ]',
        (   slurp(
                $st->('root') . '/etc/systemd/network/20-p7-wired.network'
            ) // ''
            ) =~ m|^Name=en\*\n.*^DHCP=yes$|ms
            && ( readlink( $st->('root') . "/$nd" ) // '' ) =~ m|networkd|
            && !-e $wlan
            && ( slurp("$wlan.disabled") // '' ) =~ m|^Name=wl\*$|m
            && !-e $st->('root') . '/etc/network/interfaces'
            && !grep {m|resolved|} calls($w)
    );
    my $ps_rule = 'etc/udev/rules.d/72-p7-wlan-powersave.rules';
    check(
        'config chain : wlan power saving off in every system, with iw',
        3 == grep {
            ( slurp( $st->($ARG) . "/$ps_rule" ) // '' )
                =~ m|^ACTION=="add".+iw dev \$\$INTERFACE set power_save off|m
                and -e $st->($ARG)
                . '/var/lib/dpkg/info/iw.list'
        } qw| root rescue exp |
    );
    my $rif = slurp( $st->('rescue') . '/etc/network/interfaces' ) // '';
    check(
        'config chain : ifupdown rescue, wlan stanza commented, isc purged',
        $rif        =~ m|^allow-hotplug /en\*$|m
            && $rif =~ m|^# allow-hotplug /wl\*$|m
            && $rif =~ m|^#     wpa-conf |m
            && $rif !~ m|^[^#\n]*wlan|m
            && !-e $st->('rescue')
            . '/etc/systemd/network'
            && !-e $st->('rescue')
            . '/var/lib/dpkg/info/isc-dhcp-client.list'
            && -e $st->('rescue')
            . '/var/lib/dpkg/info/dhcpcd-base.list'
    ) or print $rif;
    check(
        'config chain : none for exp [ no network files, no packages ]',
        !-e $st->('exp') . '/etc/network/interfaces'
            && !-e $st->('exp') . '/etc/systemd/network'
            && !-e $st->('exp') . "/$nd"
            && !-e $st->('exp') . '/var/lib/dpkg/info/dhcpcd-base.list'
    );
    check(
        "config chain : the host's resolv.conf removed in every system",
        3 == grep { !-e $st->($ARG) . '/etc/resolv.conf' }
            qw| root rescue exp |
    );
    my $before_state = state_snap($w);
    my $before_tree  = tree_snapshot( $w->{'root'} );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'config second run : exit 0, no write, changes none',
        $exit == 0 && !writes($w) && $out =~ m|changes \.+ none|
    ) or print $out;
    check(
        'config second run : state unchanged',
        same_snapshot( $before_state, state_snap($w) )
    );

    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -password-fd 7 -layout |,
        $w->{'layout'} );
    check( 'password-fd not open : refused',
        $exit != 0 && $out =~ m|-password-fd 7 : not open| )
        or print $out;
}

## net.wlan_config = vault:<title> : the derived key from a vault entry,   ##
## the passphrase nowhere ; ieee 802.11i test vectors as the expected keys ##
if ($full) {
    my $fake = <<'VAULT_EOF';
my $S = $ENV{'FAKE_STATE'};
open( my $log, '>>', "$S/vault.argv" ) or die; print {$log} "@ARGV\n"; close $log;
my ( $cmd, $title, $arg ) = @ARGV;
( my $e = $title ) =~ s|[^\w\-]|_|g;
if ( $cmd eq 'get' ) { open( my $f, '<', "$S/vault/$e.$arg" ) or exit 1; local $/; print <$f>; exit 0 }
exit 1;
VAULT_EOF
    foreach my $case (
        [   'title as ssid',
            'IEEE',
            { 'IEEE.password' => "password\n" },
            'ssid="IEEE"',
            'f42c6fc52df0ebef9ebb4b90b38a5f90'
                . '2e83fe1b135a70e23aed762e9710a12e',
            'password'
        ],
        [   'ssid field',
            'office.net',
            {   'office_net.ssid'     => "ThisIsASSID\n",
                'office_net.password' => "ThisIsAPassword\n"
            },
            'ssid="ThisIsASSID"',
            '0dc0d6eb90555ed6419756b9a15ec3e3'
                . '209b63df707dd508d14581f8982721af',
            'ThisIsAPassword'
        ],
    ) {
        my ( $label, $title, $entries, $ssid, $psk, $pass ) = @{$case};
        my $w = stub_world(
            qw| layout | => $LAYOUT . "net.wlan_config = vault:$title\n" );
        spew( "$w->{'fake'}/p7-vault", "#!$EXECUTABLE_NAME\n$fake" );
        chmod 0755, "$w->{'fake'}/p7-vault";
        spew( "$w->{'state'}/vault/$ARG", $entries->{$ARG} )
            foreach keys %{$entries};
        my ( $exit, $out )
            = run_tool( $w->{'env'},
            qw| -dry-run -wipe TESTSERIAL01 -layout |,
            $w->{'layout'} );
        check(
            "wlan vault [ $label ] : dry run reads no vault",
            $exit == 0 && !-e "$w->{'state'}/vault.argv"
        ) or print $out;
        ( $exit, $out )
            = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
            $w->{'layout'} );
        my $t    = "$w->{'state'}/store/_dev_mapper_test--vg-root";
        my $copy = "$t/etc/wpa_supplicant/wpa_supplicant.conf";
        my $conf = slurp($copy) // '';
        check(
            "wlan vault [ $label ] : the derived key, mode 0600",
            $exit == 0
                && $conf =~ m|^    \Q$ssid\E$|m
                && $conf =~ m|^    psk=$psk$|m
                && ( ( stat $copy )[2] & 07777 ) == 0600
        ) or print $out, $conf;
        check(
            "wlan vault [ $label ] : the passphrase in no file or output",
            index( $conf, $pass ) < 0 && index( $out, "\"$pass\"" ) < 0
        );
    }
}

## two vault networks : two blocks, the first with the higher priority ##
if ($full) {
    my $fake = <<'VAULT_EOF';
my $S = $ENV{'FAKE_STATE'};
my ( $cmd, @rest ) = @ARGV;
open( my $log, '>>', "$S/vault-calls" ); print {$log} "$cmd\n"; close $log;
sub val { my ( $t, $f ) = @_; ( my $e = $t ) =~ s|[^\w\-]|_|g;
    open( my $h, '<', "$S/vault/$e.$f" ) or return undef; local $/; my $x = <$h>; chomp $x; $x }
if ( $cmd eq 'get' ) { my $x = val(@rest) // exit 1; print $x; exit 0 }
if ( $cmd eq 'get-many' ) {
    unshift @INC, $ENV{'FAKE_LIB'}; require AMOS7::Vault;
    while ( my ( $t, $f ) = splice @rest, 0, 2 ) {
        my $x = val( $t, $f ); print defined $x ? AMOS7::Vault::_b32($x) : '-', "\n" }
    exit 0 }
exit 1;
VAULT_EOF
    my $w
        = stub_world( qw| layout | => $LAYOUT
            . "net.wlan_config = vault:IEEE "
            . "vault:office.net vault:IEEE/second-net\n" );
    spew( "$w->{'fake'}/p7-vault", "#!$EXECUTABLE_NAME\n$fake" );
    chmod 0755, "$w->{'fake'}/p7-vault";
    spew( "$w->{'state'}/vault/IEEE.password",       "password\n" );
    spew( "$w->{'state'}/vault/office_net.ssid",     "ThisIsASSID\n" );
    spew( "$w->{'state'}/vault/office_net.password", "ThisIsAPassword\n" );
    my ( $exit, $out ) = run_tool(
        {   %{ $w->{'env'} },
            FAKE_LIB => "$FindBin::RealBin/../../data/lib-path/pm"
        },
        qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'}
    );
    my $conf = slurp( "$w->{'state'}/store/_dev_mapper_test--vg-root"
            . '/etc/wpa_supplicant/wpa_supplicant.conf' ) // '';
    check(
        'wlan vault networks : one block each, priority in layout order',
        $exit == 0
            && $conf
            =~ m|ssid="IEEE"\n    psk=f42c6fc52df0ebef9ebb4b90b38a5f902e83fe1b135a70e23aed762e9710a12e\n    priority=3\n|
            && $conf
            =~ m|ssid="ThisIsASSID"\n    psk=0dc0d6eb90555ed6419756b9a15ec3e3209b63df707dd508d14581f8982721af\n    priority=2\n|
            && index( $conf, 'ssid="IEEE"' )
            < index( $conf, 'ssid="ThisIsASSID"' )
    ) or print $out, $conf;
    my $calls = slurp("$w->{'state'}/vault-calls") // '';
    check( 'wlan vault networks : one vault call, one unlock',
        $calls eq "get-many\n" )
        or print "calls [$calls]\n";
    ## vault:IEEE/second-net : the IEEE password for another network name, ##
    ## its key is derived with that name [ not the IEEE vector ]           ##
    my ($second)
        = $conf
        =~ m|ssid="second-net"\n    psk=([0-9a-f]{64})\n    priority=1\n|;
    check(
        'wlan vault title/ssid : the entry password under another name',
        defined $second
            && $second ne
            'f42c6fc52df0ebef9ebb4b90b38a5f902e83fe1b135a70e23aed762e9710a12e'
    ) or print $conf;
}

## stage 1b : the password from p7-vault, access for the installer ##
if ($full) {
    my $vault_fake = <<'VAULT_EOF';
my $S = $ENV{'FAKE_STATE'};
open( my $log, '>>', "$S/vault.argv" ) or die; print {$log} "@ARGV\n"; close $log;
my ( $cmd, $title, $arg ) = @ARGV;
( my $e = $title ) =~ s|[^\w\-]|_|g;
if ( $cmd eq 'get' ) { open( my $f, '<', "$S/vault/$e.$arg" ) or exit 1; local $/; print <$f>; exit 0 }
if ( $cmd eq 'export' ) { open( my $f, '<', "$S/vault/$e.file" ) or exit 1; local $/; my $c = <$f>; open( my $o, '>', $arg ) or exit 2; print {$o} $c; exit 0 }
exit 1;
VAULT_EOF
    my $world = sub {
        my ( $extra, %vault ) = @ARG;
        my $w = stub_world( qw| layout | => $LAYOUT . $extra );
        spew( "$w->{'fake'}/p7-vault", "#!$EXECUTABLE_NAME\n$vault_fake" );
        chmod 0755, "$w->{'fake'}/p7-vault";
        foreach my $k ( keys %vault ) {
            ( my $e = $k ) =~ s|[^\w\-.]|_|g;
            spew( "$w->{'state'}/vault/$e", $vault{$k} );
        }
        my $home = "$w->{'base'}/home";
        spew( "$home/.ssh/id_ed25519.pub",
            "ssh-ed25519 AAAAinstaller me\@test\n" );
        spew( "$home/.ssh/known_hosts", "other ssh-ed25519 AAAAother\n" );
        spew( "$home/.ssh/config",
            "Host other\n    HostName other.invalid\n" );
        $w->{'env'}{'HOME'} = $home;
        $w->{'home'} = $home;
        return $w;
    };
    my $access = "user.password  = vault\naccess.from    "
        . "= installer\naccess.alias   = testalias\n";
    my $pw = 'vault-pw with spaces';
    my $w  = $world->( $access,
        'host-build_testhost_builder.password' => "$pw\n" );
    my $root = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $ssh0 = tree_snapshot("$w->{'home'}/.ssh");

    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check(
        'vault dry run : plan names the vault title and the access steps',
        $exit == 0
            && $out =~ m|p7-vault \[ host-build:testhost:builder \]|
            && $out =~ m|known_hosts|
            && $out =~ m|Host testalias|
    ) or print $out;
    check(
        'vault dry run : nothing written, ~/.ssh untouched, no vault call',
        !writes($w)
            && same_snapshot( $ssh0, tree_snapshot("$w->{'home'}/.ssh") )
            && !-e "$w->{'state'}/vault.argv"
    );

    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check( 'vault chain : exit 0', $exit == 0 ) or print $out;
    check(
        'vault chain : password on chpasswd stdin only',
        ( slurp("$w->{'state'}/chpasswd.in") // '' ) eq "builder:$pw\n"
            && !grep { index( $ARG, 'vault-pw' ) >= 0 } calls($w),
        ( slurp("$w->{'state'}/vault.argv") // '' )
    );
    my $auth = "$root/users/builder/.ssh/authorized_keys";
    check(
        'access : authorized_keys = the installer key, 0700 \ 0600',
        ( slurp($auth) // '' ) eq "ssh-ed25519 AAAAinstaller me\@test\n"
            && ( ( stat("$root/users/builder/.ssh") )[2] & 07777 ) == 0700
            && ( ( stat($auth) )[2] & 07777 ) == 0600
            && $out =~ m|from ~/\.ssh/id_ed25519\.pub|
    ) or print $out;
    my $sshd_d = "$root/etc/ssh/sshd_config.d";
    check(
        'access : openssh-server, the profile drop-ins keys only + keepalive',
        -e "$root/var/lib/dpkg/info/openssh-server.list"
            && ( slurp("$sshd_d/05-p7-keys-only.conf") // '' )
            =~ m|^PasswordAuthentication no$|m
            && ( slurp("$sshd_d/05-p7-keys-only.conf") // '' ) eq (
            slurp("$RealBin/../../data/configs/ssh/05-p7-keys-only.conf")
                // 'none'
            )
            && ( slurp("$sshd_d/05-p7-keepalive.conf") // '' )
            =~ m|^ClientAliveInterval 24$|m
            && !-e "$sshd_d/p7-host-build.conf"
    ) or print $out;
    my $kh = slurp("$w->{'home'}/.ssh/known_hosts") // '';
    check(
        'access : known_hosts kept, host keys added under host + alias',
        $kh =~ m|\Aother ssh-ed25519 AAAAother\n|
            && 1 == (
            () = $kh =~ m|^testhost,testalias ssh-ed25519 AAAAfakeed25519$|mg
            )
            && 1
            == ( () = $kh =~ m|^testhost,testalias ssh-rsa AAAAfakersa$|mg )
    ) or print $kh;
    my $cfg = slurp("$w->{'home'}/.ssh/config") // '';
    check(
        'access : config kept, Host block once with HostKeyAlias',
        $cfg =~ m|\AHost other\n|
            && 1 == ( () = $cfg =~ m|^Host testalias$|mg )
            && $cfg =~ m|^    HostKeyAlias testalias$|m
    ) or print $cfg;
    check(
        'access : the report names the first connection',
        $out =~ m|first connection .*ssh testalias|
    ) or print $out;

    ## a resolv.conf dhcpcd wrote stays ##
    spew( "$root/etc/resolv.conf", "nameserver 198.51.100.7\n" );
    my $ssh1   = tree_snapshot("$w->{'home'}/.ssh");
    my $kh1    = $kh;
    my $before = state_snap($w);
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'access second run : no write, changes none, ~/.ssh unchanged',
        $exit == 0
            && !writes($w)
            && $out =~ m|changes \.+ none|
            && slurp("$w->{'home'}/.ssh/known_hosts") eq $kh1
            && slurp("$w->{'home'}/.ssh/config") eq $cfg
    ) or print $out;
    ## a tree of an earlier build : its own drop-in goes, nothing else ##
    spew( "$root/etc/ssh/sshd_config.d/p7-host-build.conf",
        "PasswordAuthentication no\n" );
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'access : the drop-in of an earlier build is removed',
        $exit == 0
            && !-e "$root/etc/ssh/sshd_config.d/p7-host-build.conf"
            && $out =~ m|p7-host-build\.conf \.+ removed|
            && -f "$root/etc/ssh/sshd_config.d/05-p7-keys-only.conf"
    ) or print $out;
    check(
        'second run : a lease-written resolv.conf stays',
        ( slurp("$root/etc/resolv.conf") // '' ) eq "nameserver "
            . "198.51.100.7\n"
    );

    ## no password entry : locked, the title and the commands named ; the ##
    ## vault file entry gives authorized_keys                             ##
    $w = $world->(
        $access,
        'host-build_testhost_builder_authorized_keys.file' =>
            "ssh-ed25519 AAAAfromvault vault\@test\n"
    );
    $root = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check(
        'vault missing : locked, title and p7-vault add \ gen named',
        $exit == 0
            && !-e "$w->{'state'}/chpasswd.in"
            && $out
            =~ m|locked -- no password in the p7-vault of \S+ on this machine \[ host-build:testhost:builder \]|
            && $out =~ m|p7-vault add login|
            && $out =~ m|p7-vault gen|
    ) or print $out;
    check(
        'access : the vault file entry wins over ~/.ssh/*.pub',
        ( slurp("$root/users/builder/.ssh/authorized_keys") // '' ) eq
            "ssh-ed25519 AAAAfromvault vault\@test\n"
            && $out
            =~ m|p7-vault \[ host-build:testhost:builder:authorized_keys \]|
    ) or print $out;

    ## -password-fd wins over the vault ##
    $w = $world->(
        "user.password = vault\n",
        'host-build_testhost_builder.password' => "$pw\n"
    );
    ( $exit, $out )
        = run_tool_pw( $w->{'env'}, 'fd-wins',
        qw| -password-fd 3 -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check(
        '-password-fd wins over the vault [ no vault call ]',
        $exit == 0
            && ( slurp("$w->{'state'}/chpasswd.in") // '' ) eq
            "builder:fd-wins\n"
            && !-e "$w->{'state'}/vault.argv"
    ) or print $out;
}

## stage 2 : host-root, pins both ways, the cube grant, wake on lan ##
if ($full) {
    my $world = sub {
        my $w
            = stub_world( qw| layout | => $LAYOUT
                . "access.from    = installer\naccess.alias   = "
                . "testalias\naccess.p7_user = ** "
                . "..*.**\nnet.mac.enp1s0 = 02-00-5E-10-00-01\n" );
        my $home = "$w->{'base'}/home";
        my $p7   = "$w->{'base'}/p7home";
        spew( "$home/.ssh/id_ed25519.pub",
            "ssh-ed25519 AAAAinstaller me\@test\n" );
        ## the installer's own host-root : a test key in its root/ ##
        require Crypt::Ed25519;
        require Crypt::Misc;
        require Digest::BMW;
        my ($pub) = Crypt::Ed25519::generate_keypair( 'i' x 32 );
        spew(
            "$p7/.n/user-keys/root/host-root.public",
            Crypt::Misc::encode_b32r($pub) . "\n"
        );
        chmod 0600, "$p7/.n/user-keys/root/host-root.public";
        chmod 0700, "$p7/.n/user-keys/root";
        $w->{'inst_id'}
            = Crypt::Misc::encode_b32r( Digest::BMW::bmw_384($pub) );
        $w->{'env'}{'P7_HOST_BUILD_TEST_P7_HOME'}   = $p7;
        $w->{'env'}{'P7_HOST_BUILD_TEST_INSTALLER'} = 'installer';
        @{$w}{qw| home p7 |} = ( $home, $p7 );
        return $w;
    };
    my $w       = $world->();
    my $root    = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $stores0 = tree_snapshot("$w->{'home'}/.n");
    my $p70     = tree_snapshot( $w->{'p7'} );

    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check(
        'trust dry run : planned, nothing written, both pin stores untouched',
        $exit == 0
            && $out =~ m|host-root pins|
            && $out =~ m|wol enp1s0|
            && !writes($w)
            && same_snapshot( $stores0, tree_snapshot("$w->{'home'}/.n") )
            && same_snapshot( $p70,     tree_snapshot( $w->{'p7'} ) )
    ) or print $out;

    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check( 'trust chain : exit 0', $exit == 0 ) or print $out;
    my $kd  = "$root/var/lib/protocol-7/.n/user-keys/root";
    my %key = map { $ARG => slurp("$kd/host-root.$ARG") // '' }
        qw| secret private public |;
    my $pub_b32 = $key{'public'} =~ s|\n\z||r;
    my $id      = Crypt::Misc::encode_b32r(
        Digest::BMW::bmw_384( Crypt::Misc::decode_b32r($pub_b32) // '' ) );
    my $sec = Crypt::Misc::decode_b32r( $key{'secret'} =~ s|\n\z||r ) // '';
    check(
        'host-root : write_keys format, root/ 0700, files 0600',
        $pub_b32 =~ m|\A[A-Z2-7]{52}\z|
            && length($sec) == 34
            && substr( $sec, 0, 2 ) eq 'U:'
            && ( Crypt::Ed25519::eddsa_public_key( substr( $sec, 2 ) ) eq
            Crypt::Misc::decode_b32r($pub_b32) )
            && ( Crypt::Misc::decode_b32r( $key{'private'} =~ s|\n\z||r )
            // '' ) =~ m|\AU:.{64}\z|s
            && ( ( stat($kd) )[2] & 07777 ) == 0700
            && !grep { ( ( stat("$kd/host-root.$ARG") )[2] & 07777 ) != 0600 }
            qw| secret private public |
    ) or print $out;
    my @inst_pins
        = map {"$ARG/.n/remote-keys/servers/testhost_42.public"} $w->{'home'},
        $w->{'p7'};
    CORE::push @inst_pins,
        map { "$ARG/.n/remote-keys/ser" . "vers/testalias_42.public" }
        $w->{'home'}, $w->{'p7'};
    my @new_pins
        = map { "$root$ARG/.n/remote-keys/s" . "ervers/installer_42.public" }
        qw| /var/lib/protocol-7 /users/builder |;
    check(
        'pins : the new key id on the installer '
            . '[ p-7-r + discover, host + alias ]',
        !grep {
                   ( slurp($ARG) // '' ) ne "$id\n"
                or ( ( stat($ARG) )[2] & 07777 )
                != 0600
        } @inst_pins
    ) or print $out;
    check(
        "pins : the installer's key id in the new tree [ discover + p-7-r ]",
        !grep { ( slurp($ARG) // '' ) ne "$w->{'inst_id'}\n" } @new_pins
    ) or print $out;
    check(
        'access.p7_user : the grant in the cube host overlay',
        ( slurp("$root/etc/protocol-7/host-config/cube.cfg") // '' )
            =~ m|^access\.cmd\.usr\.builder = \*\* \.\.\*\.\*\*$|m
    );
    my $wol_cmd
        = 'p7c power.add-wol-device testhost 02:00:5e:10:00:01 enp1s0';
    check(
        'net.mac : a .link and the exact power command without p7c',
        ( slurp("$root/etc/systemd/network/50-p7-wol-enp1s0.link") // '' )
            =~ m|^MACAddress=02:00:5e:10:00:01\n.*^WakeOnLan=magic$|ms
            && $out =~ m|report.*\Q$wol_cmd\E|s
    ) or print $out;

    ## the new tree and both installer pin stores ##
    my $view = sub {
        return {
            map { %{ tree_snapshot($ARG) } } $root, "$w->{'home'}/.n",
            "$w->{'p7'}/.n"
        };
    };
    my $snap = $view->();
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    my $snap2 = $view->();
    check(
        'trust second run : key once, no write, fallback command',
        $exit == 0
            && !writes($w)
            && $out =~ m|report.*\Q$wol_cmd\E|s
            && ( slurp("$kd/host-root.secret") // '' ) eq $key{'secret'}
            && same_snapshot( $snap, $snap2 )
        )
        or print $out, map {"changed : $ARG\n"}
        grep { ( $snap->{$ARG} // "\0" ) ne ( $snap2->{$ARG} // "\0" ) }
        sort keys %{ { %{$snap}, %{$snap2} } };

    symlink( "$w->{'fake'}/fake", "$w->{'fake'}/p7c" );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    my @power_calls = grep {m|^p7c |} calls($w);
    check(
        'power zenka answers : probe once and register through p7c',
        $exit == 0
            && @power_calls == 2
            && $power_calls[0] eq 'p7c power.commands'
            && $power_calls[1] eq $wol_cmd
            && $out =~ m|report.*wol device enp1s0 \.+ registered|s
    ) or print $out, join( "\n", @power_calls ), "\n";

    $w->{'env'}{'FAKE_FAIL'} = qw| p7c |;
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'power probe failure : non-fatal, exact command in the report',
        $exit == 0 && !grep { $ARG eq $wol_cmd }
            calls($w) && $out =~ m|report.*\Q$wol_cmd\E|s
    ) or print $out;
    delete $w->{'env'}{'FAKE_FAIL'};

    ## a conflicting pin [ the built tree ] : refused with the reason, ##
    ## nothing pinned -- a removed installer pin stays removed         ##
    my $other = join '',
        map { ( 'A' .. 'Z', 2 .. 7 )[ int rand 32 ] } 1 .. 77;
    my $conflict = "$root/var/lib/protocol-7/.n/remot"
        . "e-keys/servers/installer_42.public";
    spew( $conflict, "$other\n" );
    CORE::unlink( $inst_pins[0] );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check(
        'conflicting pin : refused with the reason, kept, nothing pinned',
        $exit != 0
            && $out =~ m|pins another host-root|
            && slurp($conflict) eq "$other\n"
            && !-e $inst_pins[0]
    ) or print $out;

    ## a stale pin before a fresh build : refused in pass 1, nothing ##
    ## written                                                       ##
    $w    = $world->();
    $root = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    my $stale = "$w->{'p7'}/.n/remote-keys/servers/testalias_42.public";
    spew( $stale, "$other\n" );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check(
        'stale pin, fresh disk : refused before any write',
        $exit != 0
            && $out =~ m|a pin for the new host exists|
            && !writes($w)
            && slurp($stale) eq "$other\n"
    ) or print $out;

    ## without net.mac : learned at first boot ##
    $w = stub_world();
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{'layout'} );
    check(
        'no net.mac : the report says learned at first boot',
        $exit == 0 && $out =~ m|mac is learned at first boot|
    ) or print $out;

    ## the alias equal to the host name : one pin, one name in known_hosts ##
    $w = $world->();
    spew( $w->{layout},
        slurp( $w->{layout} )
            =~ s|access.alias   = testalias|access.alias   = testhost|r );
    ( $exit, $out )
        = run_tool( $w->{env}, qw| -yes -wipe TESTSERIAL01 -layout |,
        $w->{layout} );
    my $known = slurp("$w->{'home'}/.ssh/known_hosts") // '';
    check(
        'alias = host name : one pin each store, one name, exit 0',
        $exit == 0
            && -e "$w->{'home'}/.n/remote-keys/servers/testhost_42.public"
            && $known =~ m|^testhost |m
            && $known !~ m|testhost,testhost|
            && $out   !~ m|File exists|
    ) or print $out;
}

## -nc and NO_COLOR : no escape anywhere ##
{
    my $w = stub_world();
    my ( undef, $out )
        = run_tool( $w->{'env'}, qw| -nc -dry-run -layout |, $w->{'layout'} );
    check( '-nc : no escapes', length $out && $out !~ m|\e| );
    ( undef, $out ) = run_tool(
        { %{ $w->{'env'} }, qw| NO_COLOR | => 1 },
        qw| -dry-run -layout |,
        $w->{'layout'}
    );
    check( 'NO_COLOR : no escapes', length $out && $out !~ m|\e| );
    ( undef, $out ) = run_tool( $w->{'env'}, qw| -nc -options | );
    check( '-nc -options : no escapes', $out =~ m|-wipe| && $out !~ m|\e| );
}

## a table that differs : replaced with -wipe, listed as destructive ##
{
    my $w = stub_world(
        qw| state | => {
            'table.loop90' => "1 2048 999999 8300 old\n",
            qw| fs |       => "/dev/loop90p1 ext4 u1\n"
        }
    );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -dry-run -layout |, $w->{'layout'} );
    check(
        'other table : plan says replace, needs -wipe',
        $exit == 0
            && $out =~ m|table \.+ replace \[ 1 \]|
            && $out =~ m|wipe \.+ needed|
    );
    ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'other table : replaced',
        $exit == 0 && grep {m|^sgdisk --zap-all|} calls($w) )
        or print $out;
}

## xfs root and random-key swap : crypttab at boot, no raw mkswap ##
{
    my $layout = $LAYOUT
        =~ s|^lv\.root        = 256M ext4|lv.root        = 256M xfs|mr;
    $layout
        =~ s|^lv\.data|lv.swap        = 64M swap\ncrypt.swap      = random-swap\nlv.data|m;
    my $w = stub_world( qw| layout | => $layout );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'random swap : chain exit 0', $exit == 0 ) or print $out;
    my $t = "$w->{'state'}/store/_dev_mapper_test--vg-root";
    check(
        'random swap : crypttab and fstab use the boot mapping',
        ( slurp("$t/etc/crypttab") // '' )
            =~ m|^testhost-swap_crypt  /dev/mapper/test--vg-swap  /dev/urandom  swap,cipher=twofish-xts-plain64,size=256,discard$|m
            && ( slurp("$t/etc/fstab") // '' )
            =~ m|^/dev/mapper/testhost-swap_crypt  none  swap  sw  0  0$|m
    );
    check(
        'random swap : no mkswap or build-time cryptsetup open',
        !grep {m|^mkswap |}
            calls($w) && !grep {m|^cryptsetup open |} calls($w)
    );
    check(
        'random swap : cryptsetup boot packages installed',
        grep {m|apt-get .*cryptsetup-initramfs systemd-cryptsetup|} calls($w)
    );
    check(
        'xfs root : defaults, no ext4 remount option',
        ( slurp("$t/etc/fstab") // '' )
            =~ m|^UUID=\S+  /  xfs  defaults  0  0$|m
    );
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'random swap : second run exit 0, no write',
        $exit == 0 && !writes($w) )
        or print $out;
}

## luks : passphrase on stdin only, a second run opens and changes nothing ##
{
    my $w = stub_world( qw| layout | => $LAYOUT . "crypt.main = luks\n" );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'luks : chain exit 0', $exit == 0 ) or print $out;
    check(
        'luks : explicit twofish data and key slot format',
        grep {
            m|^cryptsetup luksFormat --type luks2 --batch-mode --cipher twofish-xts-plain64 --key-size 512 --hash blake2b-512 --pbkdf argon2id --keyslot-cipher twofish-xts-plain64 --keyslot-key-size 512 --key-file=- /dev/loop90p3$|
        } calls($w)
    );
    check(
        'luks : initramfs module drop-in',
        (   slurp(
                      "$w->{'state'}/store/_dev_mapper_test"
                    . "--vg-root/etc/initramfs-tools/modules"
            ) // ''
            ) eq "## written by p7-host-build [ "
            . "luks boot unlock ]\ntwofish\nxts\n"
    );
    check(
        'luks : passphrase never on argv',
        !grep {m|not-on-argv|}
            calls($w) && length( slurp("$w->{'state'}/secrets") // '' )
    );
    check(
        'luks : pv on the mapping',
        ( slurp("$w->{'state'}/pv") // '' )
            =~ m|^/dev/mapper/testhost-main_crypt test-vg|m
    );
    check(
        'luks : crypttab by uuid',
        (   slurp(
                      "$w->{'state'}/store/_dev_mapp"
                    . "er_test--vg-root/etc/crypttab"
            ) // ''
        ) =~ m|^testhost-main_crypt  UUID=|m
    );
    check( 'luks : closed at the end',
        !length( slurp("$w->{'state'}/open") // '' ) );
    reset_calls($w);
    my $before = state_snap($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( 'luks : second run exit 0, no write', $exit == 0 && !writes($w) )
        or print $out;
}

## system.look = none : no console or grub look anywhere ##
{
    my $w = stub_world(
        qw| layout | => $MULTI_LAYOUT . "system.look = none\n" );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check( 'look none : chain exit 0', $exit == 0 ) or print $out;
    check(
        'look none : no look files, packages, font or menu parameters',
        !grep {m|console-setup|}
            calls($w)
            && !grep {m|grub-mkfont|}
            calls($w)
            && !grep {m|fbcon=font|} slurp(
                  "$w->{'state'}/store/_dev_mapper_tes"
                . "t--vg-root/etc/grub.d/41_p7-systems"
            )
            && !-e "$w->{'state'}/store/_dev_mapper_tes"
            . "t--vg-root/etc/default/console-setup"
            && !-e "$w->{'state'}/store/_dev_mapper_test"
            . "--vg-rescue/etc/default/console-setup"
    );
}

## a closed luks opens only after a complete all-twofish dump ##
foreach my $bad (
    [   'data segment', qr/cipher: twofish/,
        '        cipher: aes-xts-plain64'
    ],
    [   'key slot',
        qr/Cipher:     twofish/,
        '        Cipher:     aes-xts-plain64'
    ],
    [   'adiantum',
        qr/cipher: twofish/,
        '        cipher: adiantum-xts-plain64'
    ],
    [ 'unreadable', undef, undef ],
) {
    my ( $label, $match, $replacement ) = @{$bad};
    my $w = stub_world( qw| layout | => $LAYOUT . "crypt.main = luks\n" );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    die "luks refusal setup failed\n$out" if $exit != 0;
    if ( defined $match ) {
        my $dump = <<'DUMP_EOF';
LUKS header information
Version:        2

Data segments:
  0: crypt
        cipher: twofish-xts-plain64

Keyslots:
  0: luks2
        Cipher:     twofish-xts-plain64
        Cipher key: 512 bits
DUMP_EOF
        $dump =~ s|$match|$replacement|m;
        spew( "$w->{'state'}/dump", $dump );
    } else {
        $w->{'env'}{'FAKE_DUMP_UNREADABLE'} = 1;
    }
    reset_calls($w);
    ( $exit, $out ) = run_tool( $w->{'env'}, '-layout', $w->{'layout'} );
    check( "luks refused : $label",
        $exit != 0 && $out =~ m|luks main.*failed|s )
        or print $out;
    check(
        "luks refused : $label -- no open",
        !grep {m|^cryptsetup open |} calls($w)
    );
}

## probes without an answer refuse, nothing written ##
foreach my $p (
    [ 'blockdev',   qr|blockdev --getro gave no answer| ],
    [ 'lsblk:tree', qr|lsblk /dev/loop90 gave no answer| ],
    [ 'sgdisk',     qr|sgdisk -p /dev/loop90 gave no answer| ],
    [ 'pvs',        qr|pvs gave no answer| ],
    [ 'findmnt',    qr|findmnt gave no answer| ],
) {
    my ( $fail, $re ) = @{$p};
    my $w      = stub_world();
    my $before = state_snap($w);
    my ( $exit, $out ) = run_tool(
        { %{ $w->{'env'} }, qw| FAKE_FAIL | => $fail },
        qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'}
    );
    check( "no answer refused : $fail", $exit != 0 && $out =~ $re )
        or print $out;
    check(
        "no answer refused : $fail -- nothing written",
        !writes($w) && same_snapshot( $before, state_snap($w) )
    );
}

## a table to replace under our own active vg : refused ##
{
    my $w = stub_world(
        qw| state | => {
            'table.loop90' => "1 2048 999999 8E00 old\n",
            qw| pv |       => "/dev/loop90p1 test-vg\n",
            qw| lv |       => "test-vg root 1000 1\n"
        }
    );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -layout |,
        $w->{'layout'} );
    check(
        'busy table refused',
        $exit != 0
            && $out
            =~ m|table is to be replaced but /dev/mapper/test--vg-root active|
    ) or print $out;
    check( 'busy table refused -- nothing written', !writes($w) );
}

## a target that is a live directory : refused ##
{
    my $w = stub_world();
    spew( "$w->{'root'}/live/file", 'x' );
    my ( $exit, $out )
        = run_tool( $w->{'env'}, qw| -wipe TESTSERIAL01 -yes -target |,
        "$w->{'root'}/live", '-layout', $w->{'layout'} );
    check( 'non-empty target refused',
        $exit != 0 && $out =~ m|is not empty and not a mount| )
        or print $out;
    check( 'non-empty target refused -- nothing written', !writes($w) );
}

## the parsers against the real sgdisk on an image file [ no root ] ##
if ( grep { -x "$ARG/sgdisk" } split( m|:|, $ENV{'PATH'} ),
    qw| /usr/sbin /sbin | ) {
    my ($sgdisk)
        = grep { -x $ARG } map {"$ARG/sgdisk"} split( m|:|, $ENV{'PATH'} ),
        qw| /usr/sbin /sbin |;
    my $dir = tempdir(
        qw| p7-host-build-img-XXXXXX |,
        qw| TMPDIR |  => 1,
        qw| CLEANUP | => 1
    );
    my $img = "$dir/real.img";
    open( my $fh, '>', $img ) or die;
    truncate( $fh, $GiB )     or die;
    close $fh;
    my $blank = qx| $sgdisk -p $img 2>&1 |;
    check( 'real sgdisk : a blank image has the header line',
        $blank =~ m|^Number\s+Start|m );
    {
        open( my $saved, '>&', \*STDOUT )            or die;
        open( STDOUT,    '>',  File::Spec->devnull ) or die;
        my $rc = CORE::system(
            $sgdisk,
            qw| -n 1:0:+64M -t 1:EF00 -c 1:efi |,
            qw| -n 2:0:+128M -t 2:8300 -c 2:boot -n 3:0:0 -t 3:8E00 -c 3:main |,
            $img
        );
        open( STDOUT, '>&', $saved ) or die;
        die "sgdisk exit $rc\n" if $rc != 0;
    }
    my $printed = qx| $sgdisk -p $img 2>&1 |;
    ## the tool's own parser, compiled out of its source ##
    my $src = slurp($tool);
    my ($parser) = $src =~ m|(sub read_table \{.*?\n\}\n)|s;
    $parser
        =~ s|my \( \$exit, \$out \) = run_read\(.*?\);|my ( \$exit, \$out ) = ( 0, \$main::PRINTED );|s;
    our $PRINTED = $printed;
    my $table = eval "package hbparse; use English; sub probe_failed "
        . "{ die \@_ } $parser; read_table('$img')";
    check(
        'real sgdisk : read_table parses 3 partitions',
        ref $table && @{ $table->{'parts'} } == 3
    ) or print $EVAL_ERROR, $printed;
    if ( ref $table ) {
        my @p = @{ $table->{'parts'} };
        check(
            'real sgdisk : sector size 512, names and codes',
            $table->{'sector'} == 512
                && $p[0]{'name'} eq 'efi'
                && $p[0]{'code'} eq 'EF00'
                && $p[2]{'code'} eq '8E00'
        );
        check(
            'real sgdisk : efi 64M, boot 128M exactly',
            ( $p[0]{'end'} - $p[0]{'start'} + 1 ) * 512 == 64 * 1024**2
                && ( $p[1]{'end'} - $p[1]{'start'} + 1 ) * 512
                == 128 * 1024**2
        );
    }
} else {
    say ':: real sgdisk check skipped [ no sgdisk ]';
}

## the real p7-desktop : one framed install summary, per-file writes only ##
## -v                                                                     ##
sub run_desktop {
    my ( $home, @args ) = @ARG;
    my $pid = open( my $pipe, '-|' ) // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        $ENV{'HOME'}     = $home;
        $ENV{'NO_COLOR'} = 1;
        open( STDERR, '>&', \*STDOUT );
        CORE::exec( $EXECUTABLE_NAME, "$repo/bin/p7-desktop", @args, $home );
        CORE::exit 127;
    }
    my $out = do { local $INPUT_RECORD_SEPARATOR = undef; <$pipe> }
        // '';
    close($pipe);
    return ( $CHILD_ERROR >> 8, $out );
}

{
    my $home = tempdir(
        qw| p7-desktop-output-XXXXXX |,
        TMPDIR  => 1,
        CLEANUP => 1
    );
    my ( $exit, $out ) = run_desktop( $home, qw| install | );
    my ($written)
        = $out =~ m|^::   desktop install \.+ (\d+) written, 0 kept|m;
    check(
        'p7-desktop : framed summary, no raw per-file writes',
        $exit == 0
            && defined $written
            && $written > 50
            && $out !~ m|^: written|m
            && 1 == ( () = $out =~ m|^::   desktop install \.+ |mg )
    );
    check(
        'p7-desktop : summary condenses the first written names',
        $out =~ m|^::   desktop install .*\[ .+, .+, .+, \.\. \]$|m
    );

    $home = tempdir(
        qw| p7-desktop-verbose-XXXXXX |,
        TMPDIR  => 1,
        CLEANUP => 1
    );
    ( $exit, $out ) = run_desktop( $home, qw| install -v | );
    ($written) = $out =~ m|^::   desktop install \.+ (\d+) written, 0 kept|m;
    check(
        'p7-desktop -v : every written file plus the framed summary',
        $exit == 0
            && defined $written
            && $written > 50
            && $written == ( () = $out =~ m|^: written  |mg )
            && 1 == ( () = $out =~ m|^::   desktop install \.+ |mg )
    );
}

##[ part 2 : root, loop devices ]#############################################

say ':';
if ( $EUID != 0 ) {
    say ':: part 2 : skipped [ not root -- run as root for the loop chain ]';
} elsif ( not grep { -x "$ARG/losetup" } split m|:|, $ENV{'PATH'} ) {
    say ':: part 2 : skipped [ no losetup ]';
} else {
    say ':: part 2 : loop devices [ root ]';
    root_loop_chain();
}
say ':';

say sprintf ':: %d passed, %d failed', $pass_count, $fail_count;
say ':';
exit( $fail_count ? 1 : 0 );

## the real tools on loop devices ; every mount and loop is undone in the ##
## end, and the temp dir is removed only when nothing is mounted in it    ##
sub root_loop_chain {
    my $base = tempdir( qw| p7-host-build-loop-XXXXXX |, qw| TMPDIR | => 1 );
    $base = abs_path($base);
    my $root = "$base/root";
    my $fake = "$base/fake";
    make_path( $root, $fake, "$base/state" );
    my $serial = "P7HBTEST$PID";
    ## the images live INSIDE the test root : only those map to a test ##
    ## serial                                                          ##
    my $img    = "$root/$serial.img";
    my $ro_img = "$root/P7HBRO$PID.img";
    my @loops;

    my $cleanup = sub {
        CORE::system( qw| umount -R -l |,    "$root/mnt" ) if -d "$root/mnt";
        CORE::system( qw| vgchange -q -an |, "p7hb$PID" );
        CORE::system( qw| losetup -d |,      $ARG ) foreach @loops;
        my $mounts = slurp('/proc/self/mounts') // '';
        if ( index( $mounts, " $base" ) >= 0 ) {
            say ":: left in place [ still mounted under $base ]";
            return;
        }
        remove_tree($base);
    };

    my $ok = eval {
        foreach my $f ( [ $img, 1300 ], [ $ro_img, 64 ] ) {
            open( my $fh, '>', $f->[0] )       or die "$f->[0] : $OS_ERROR";
            truncate( $fh, $f->[1] * 1024**2 ) or die "truncate : $OS_ERROR";
            close($fh);
        }
        my $loop = qx| losetup -f -P --show $img |;
        chomp $loop;
        die "losetup failed\n" if $loop !~ m|\A/dev/loop\d+\z|;
        CORE::push @loops, $loop;

        ## the two-system layout [ main, rescue, exp ] ; exp on ext4 : ##
        ## mkfs.xfs refuses a 32M volume                               ##
        my $layout = $MULTI_LAYOUT;
        $layout =~ s|^(lv\.exp\s+=\s+32M) xfs|$1 ext4|m;
        $layout =~ s|TESTSERIAL01|$serial|;
        $layout =~ s|test-vg|p7hb$PID|;
        spew( "$base/test.layout", $layout );

        my %env = (
            qw| P7_HOST_BUILD_ROOT |         => $root,
            qw| P7_HOST_BUILD_TEST_SERIALS | => 1,
            ## a test home : the trust step pins there, never in the real ##
            ## ~/.n                                                       ##
            qw| HOME |     => "$base/home",
            qw| NO_COLOR | => 1,
        );
        if ( not $ENV{'P7_HOST_BUILD_SLOW_TEST'} ) {
            spew( "$fake/fake", "#!$EXECUTABLE_NAME\n$FAKE" );
            chmod 0755, "$fake/fake";
            symlink( "$fake/fake", "$fake/$ARG" )
                foreach qw| debootstrap chroot |;
            $env{'PATH'}       = "$fake:$ENV{'PATH'}";
            $env{'FAKE_STATE'} = "$base/state";
            spew( "$base/state/disks", '' );
            ## the fake chroot finds the real /dev bind in ##
            ## /proc/self/mounts                           ##
        }

        my ( $exit, $out )
            = run_tool( \%env, qw| -wipe |, $serial, qw| -yes -layout |,
            "$base/test.layout" );
        check( 'loop : chain exit 0', $exit == 0 ) or print $out;
        ## the tool leaves the vg inactive : activate it for the look only ##
        CORE::system( qw| vgchange -q -ay |, "p7hb$PID" );
        my $tree = qx| lsblk -n -o NAME,FSTYPE $loop |;
        CORE::system( qw| vgchange -q -an |, "p7hb$PID" );
        check( 'loop : partitions and file systems',
            $tree =~ m|vfat| && $tree =~ m|xfs| && $tree =~ m|LVM2_member| )
            or print $tree;
        my $mounts = slurp('/proc/self/mounts') // '';
        check( 'loop : nothing left mounted',
            index( $mounts, " $root" ) < 0 );

        ## the main root, read-only, for the menu and the system trees ##
        my $look = "$base/look";
        make_path($look);
        CORE::system( qw| vgchange -q -ay |, "p7hb$PID" );
        my %menu_of;
        foreach my $lv (qw| root rescue exp |) {
            next
                if
                CORE::system( qw| mount -o ro |, "/dev/p7hb$PID/$lv", $look )
                != 0;
            $menu_of{$lv} = {
                qw| menu | => slurp("$look/etc/grub.d/41_p7-systems")   // '',
                qw| hostname | => slurp("$look/etc/hostname")           // '',
                qw| network |  => slurp("$look/etc/network/interfaces") // '',
                qw| timezone | => slurp("$look/etc/timezone")           // '',
            };
            CORE::system( qw| umount |, $look );
        }
        my $menu = $menu_of{'root'}{'menu'} // '';
        my $uuid = sub {
            my $u = qx| blkid -o value -s UUID /dev/p7hb$PID/$ARG[0] |;
            chomp $u;
            return $u;
        };
        check(
            'loop : menu lists both systems by uuid',
            count_of( qr|^menuentry |m, $menu ) == 2
                && index( $menu, '--set=root ' . $uuid->('rescue') ) >= 0
                && index( $menu, '--set=root ' . $uuid->('exp') ) >= 0
        ) or print $menu;
        CORE::system( qw| vgchange -q -an |, "p7hb$PID" );
        check(
            'loop : each system its own tree and host name',
            ( $menu_of{'rescue'}{'hostname'} // '' ) eq "testhost-rescue\n"
                && ( $menu_of{'exp'}{'hostname'} // '' ) eq "testhost-lab\n"
        );
        check(
            'loop : ifupdown dhcp and timezone in every system',
            3 == grep {
                ( $menu_of{$ARG}{'network'} // '' )
                    =~ m|^iface p7-wired inet dhcp$|m
                    && ( $menu_of{$ARG}{'timezone'} // '' ) eq "Etc/UTC\n"
            } qw| root rescue exp |
        );

        my $sig = qx| sgdisk -p $loop |;
        ( $exit, $out ) = run_tool( \%env, '-layout', "$base/test.layout" );
        check( 'loop : second run exit 0 without -wipe', $exit == 0 )
            or print $out;
        check(
            'loop : second run, table unchanged',
            $sig eq qx| sgdisk -p $loop |
        );
        check( 'loop : second run, no changes', $out =~ m|changes \.+ none| );

        ## read-only and mounted : refused with the reason ##
        CORE::system( qw| losetup -d |, $loop );
        @loops = ();
        my $ro = qx| losetup -f -r -P --show $ro_img |;
        chomp $ro;
        CORE::push @loops, $ro;
        ( my $ro_layout = $layout ) =~ s|$serial|P7HBRO$PID|;
        spew( "$base/ro.layout", $ro_layout );
        ( $exit, $out )
            = run_tool( \%env, qw| -wipe |, "P7HBRO$PID", qw| -yes -layout |,
            "$base/ro.layout" );
        check(
            'loop : read-only refused',
            $exit != 0 && $out =~ m|read-only|
        );
        CORE::system( qw| losetup -d |, $ro );
        @loops = ();

        $loop = qx| losetup -f -P --show $img |;
        chomp $loop;
        CORE::push @loops, $loop;
        make_path("$base/elsewhere");
        CORE::system( qw| mount |, "${loop}p2", "$base/elsewhere" );
        ( $exit, $out ) = run_tool( \%env, '-layout', "$base/test.layout" );
        check( 'loop : mounted disk refused',
            $exit != 0 && $out =~ m|is mounted on $base/elsewhere| );
        CORE::system( qw| umount |, "$base/elsewhere" );
        TRUE;
    };
    check( 'loop : no exception', $ok ) or print $EVAL_ERROR;
    $cleanup->();
    return TRUE;
}

#,,,.,...,.,,,,,.,,.,,,,,,...,.,,,,,,,,,,,,,,,..,,...,..,,,.,,..,,,,,,,.,,,,.,
#TENWHOENCATQYL4ERD3AS2RKBSKOKEEQLYU2CRVWWLWOUWVL74BEG2KIMAJ3YWCSXYNALENN2DECM
#\\\|EBQ3NPJ4KMPGDACOTMORLOGTDLGRBETOX2WVMN3OCST2ZQEMEA7 \ / AMOS7 \ YOURUM ::
#\[7]MTCWHEBPNWZ6FMVQLMSTD2VO3ZA3BU7J43A2FIZKCDEPOQXN4OAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
