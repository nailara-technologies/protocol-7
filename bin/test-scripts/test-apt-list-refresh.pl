#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

## AMOS7::deps::debp::install_apt against a fake apt-get : outdated package
## lists are refreshed once. runs as root of an own user namespace, no real
## package tool is called.

use FindBin    ();
use File::Temp ();

if ( $EUID != 0 ) {
    exec qw| unshare -r |, $EXECUTABLE_NAME, $PROGRAM_NAME
        or die 'unshare not available';
}

use lib "$FindBin::RealBin/../../data/lib-path/pm";
use AMOS7::deps::debp ();

my $dir = File::Temp::tempdir( 'CLEANUP' => 1 );
open( my $fh, '>', "$dir/apt-get" ) or die $OS_ERROR;
print {$fh} <<'SH';
#!/bin/sh
echo "$*" >> "$FAKE_DIR/calls"
case "$*" in
  *update*) [ "$FAKE_MODE" = gone ] || : > "$FAKE_DIR/fresh" ; exit 0 ;;
esac
if [ "$FAKE_MODE" = mixed ] ; then
  case "$*" in
    *bad*) echo "E: Package 'bad-smi' has no installation candidate"
           echo "E: Unable to locate package bad2" ; exit 100 ;;
  esac
  exit 0
fi
[ -e "$FAKE_DIR/fresh" ] && exit 0
case "$FAKE_MODE" in
  stale) echo "E: Failed to fetch http://mirror/x.deb  404  Not Found" ;;
  *)     echo "E: Unable to locate package x" ;;
esac
exit 100
SH
close $fh;
open( $fh, '>', "$dir/lslocks" ) or die $OS_ERROR;
print {$fh} "#!/bin/sh\n";
close $fh;
chmod 0755, "$dir/apt-get", "$dir/lslocks";
$ENV{'PATH'}     = "$dir:$ENV{'PATH'}";
$ENV{'FAKE_DIR'} = $dir;
local $SIG{'__WARN__'} = sub { };

my ( $pass, $fail ) = ( 0, 0 );
foreach my $case (
    [ qw| stale 1 3 |, 'a 404 refreshes the lists, then installs' ],
    [ qw| new 1 3 |,   'an unknown package is found after the refresh' ],
    [   qw| gone 0 3 |,
        'a package that does not exist ends after one refresh'
    ]
) {
    my ( $mode, $installed, $calls, $label ) = @{$case};
    unlink "$dir/calls", "$dir/fresh";
    $ENV{'FAKE_MODE'} = $mode;
    my $result = AMOS7::deps::debp::install_apt('x');
    open( my $log, '<', "$dir/calls" ) or die $OS_ERROR;
    my @calls = <$log>;
    close $log;
    my $ok
        = @{ $result->{'ok'} } == $installed
        && @{ $result->{'failed'} } == 1 - $installed
        && @calls == $calls
        && 1 == grep {m|update|} @calls;
    $ok ? $pass++ : $fail++;
    say $ok ? 'ok   - ' : 'FAIL - ', $label;
}
{
    unlink "$dir/calls", "$dir/fresh";
    $ENV{'FAKE_MODE'} = 'mixed';
    my $result
        = AMOS7::deps::debp::install_apt(qw| good bad-smi bad2 other |);
    my $ok = "@{ $result->{'ok'} }" eq 'good other'
        && "@{ $result->{'failed'} }" eq 'bad-smi bad2';
    $ok     ? $pass++   : $fail++;
    say $ok ? 'ok   - ' : 'FAIL - ',
        'unknown packages are left out, the others are installed';
}
say "apt list refresh tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,...,,,,,,..,,..,.,.,...,.,.,..,,,..,,,,,..,,...,...,..,,...,,,.,.,.,,..,
#JS23GVF4TU2C2F2BXF5GLKVVRLW5DVGP52SYDGFHDTJESWHDO47QM5D733N4KQRTLYSNATYBNSNOK
#\\\|L2RT7YAPZJG2G2BFSA3TELD3DRMNXTU2PU76VXTVH6Z5HIH33YB \ / AMOS7 \ YOURUM ::
#\[7]RCGVLILMD5FEJNAF6P3JDCMI2ARA7L2ZKOR32WKN7YV5VSJBGGDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
