#!/bin/sh
## stands in for ssh to a host whose authorized_keys forces n7fs-receive :
## the requested command arrives as SSH_ORIGINAL_COMMAND, as sshd sets it
set -eu
while [ "$1" = "-o" ]; do shift 2; done
shift
SSH_ORIGINAL_COMMAND=$*
export SSH_ORIGINAL_COMMAND
if [ -n "${FORCED_LOG:-}" ]; then
    printf '%s\n' "$SSH_ORIGINAL_COMMAND" >> "$FORCED_LOG"
fi
if [ -n "${FORCED_NO_SESSION:-}" ] && [ "$SSH_ORIGINAL_COMMAND" = session ]; then
    exit 2
fi
## the first put loses its connection after a few bytes [ ssh exit 255 ] ##
if [ -n "${FORCED_DROP_ONCE:-}" ] && [ ! -e "$FORCED_DROP_ONCE" ]; then
    case $SSH_ORIGINAL_COMMAND in
        put\ *)
            : > "$FORCED_DROP_ONCE"
            head -c 100 > /dev/null
            exit 255
            ;;
    esac
fi
exec "$FORCED_PERL" "$FORCED_RECEIVE" "$FORCED_DIR" ${FORCED_ARGS:-}

#,,..,,,,,...,,..,,.,,.,.,,..,,,.,,.,,...,.,,,..,,...,...,.,.,...,,.,,,,,,,,.,
#OSWXUNZN3HB6UTC3XXZYUCD6GWV32KVACHLGWKDD2O7OXWNGE3D3XUS2B2LPZZRKYPQ4SZPO6FYPQ
#\\\|HJQGF6U6ONATYEIA64DGYO7M6QXD5UZV3QJYT77EOH4IR25E2UV \ / AMOS7 \ YOURUM ::
#\[7]YGDR6PWCCQ4BV55ITSKRSRT66RBF7U5H7G4EDBR6QFFML6XTNSCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
