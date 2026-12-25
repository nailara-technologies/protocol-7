#!/bin/sh
## brief 82 regression : an Xvfb started for a grab must leave a live X0 ##
## socket in place. runs in a private user + mount namespace with its own ##
## tmpfs /tmp and a fake listening X0 -- never touches the real tree      ##
## usage : bin/dev/tests/wslg-x0-grab-xvfb-test.sh                        ##
command -v Xvfb >/dev/null || { echo 'SKIP - no Xvfb'; exit 0; }
exec unshare -rm --propagation private sh -c '
mount -t tmpfs tmpfs /tmp || { echo "SKIP - no tmpfs in a user namespace"; exit 0; }
mkdir -m 1777 /tmp/.X11-unix
perl -MIO::Socket::UNIX -e "\$s = IO::Socket::UNIX->new( Local => q|/tmp/.X11-unix/X0|, Listen => 1 ) or die ; sleep 30" &
sleep 1
fail=0
run() {
    exec 3>/tmp/dfd
    Xvfb "$@" -displayfd 3 -screen 0 64x64x24 -nolisten tcp >/dev/null 2>&1 &
    xp=$!
    sleep 3
    kill $xp
    wait $xp 2>/dev/null
    exec 3>&-
}
## old form : -displayfd alone takes :0 and unlinks X0 on exit ##
run
if [ -S /tmp/.X11-unix/X0 ]; then echo "note - old form kept X0 [ display $(cat /tmp/dfd) ]"
else echo "ok - old form reproduces the bug : X0 unlinked [ display $(cat /tmp/dfd) ]"
    perl -MIO::Socket::UNIX -e "\$s = IO::Socket::UNIX->new( Local => q|/tmp/.X11-unix/X0|, Listen => 1 ) or die ; sleep 30" &
    sleep 1
fi
## new form : explicit free number, as mpv.grab.start_xvfb does now ##
run :25123
if [ "$(cat /tmp/dfd)" = 25123 ]; then echo "ok - displayfd reports the explicit number"; else echo "not ok - displayfd wrote $(cat /tmp/dfd)"; fail=1; fi
if [ -S /tmp/.X11-unix/X0 ]; then echo "ok - X0 survives a grab xvfb start + stop"; else echo "not ok - X0 lost"; fail=1; fi
exit $fail
'

#,,,,,.,.,.,,,...,.,.,..,,..,,,.,,,..,..,,.,,,..,,...,..,,..,,,..,.,,,,.,,.,.,
#GCMECTRL2DWGYDPUKH43JWXTMNILGPG4HS6KWYUSSIYMXWH7HRN226JMDXLWCHK47BPOWZTYBXEFS
#\\\|5YNSC6TUKXQW6DYF5NX7FQDLMO3WWS6JJ7ZC5WF2P6CD4YQV3FE \ / AMOS7 \ YOURUM ::
#\[7]KDUII5MPCACTKHVOF4EO4TPRAJ6GNZSYXJYCIJQM4GE2T2O434AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
