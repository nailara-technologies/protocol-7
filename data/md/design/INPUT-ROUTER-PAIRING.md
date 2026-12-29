# input-router pairing : a WSL host and a laptop

how to turn the placeholder pair of `cfg/zenki/input-router/zenka.v7`
[ host-a \ host-b ] into a working pair. the names below are placeholders,
real host names, addresses and users go only into the files outside the
tree [ `/etc/protocol-7/host-config/`, `~/.ssh/config` ].

- `wsl-host` : a WSL host behind NAT. it reaches the laptop over ssh, the
  laptop cannot reach it.
- `laptop-one` : a native X11 laptop with sshd.
- `wsl-link` : the cube user the WSL host authenticates as on the laptop.

## who starts the link

the side that can reach the other one starts the link
[ `input-router.cfg.link-initiator` ]. behind NAT that is the WSL host :
it runs `ssh -W 127.0.0.1:<cube port> <alias>` [ the `ssh-w` transport,
`link.transport.ssh-w.open` ] and the pair stream reaches the laptop's cube
on the laptop's own loopback. the laptop only answers.

today the initiator is also the controller [ its pointer and keyboard
cross into the peer, `input-router.session.create` ]. so with this pair
the WSL host controls the laptop. the other direction needs the passive
side to send frames over its incoming session [ not built yet ].

## 1. the host overlay, on both hosts [ as root ]

`/etc/protocol-7/host-config/input-router.cfg` [ root owned, not group \
other writable : `base.host.trusted_file` ] is read by `[load_host_config]`
after the zenka's own keys. on the WSL host :

    input-router.cfg.local-host = wsl-host
    input-router.cfg.peer-host = laptop-one
    input-router.cfg.link-initiator = wsl-host
    input-router.cfg.link-user = wsl-link

    input-router.cfg.edge.wl.source-host = wsl-host
    input-router.cfg.edge.wl.source-edge = right
    input-router.cfg.edge.wl.source-width = 1920
    input-router.cfg.edge.wl.source-interval = 0..1079
    input-router.cfg.edge.wl.target-host = laptop-one
    input-router.cfg.edge.wl.target-edge = left
    input-router.cfg.edge.wl.target-width = 1366
    input-router.cfg.edge.wl.target-interval = 0..767
    input-router.cfg.edge.wl.reverse = lw

    input-router.cfg.edge.lw.source-host = laptop-one
    input-router.cfg.edge.lw.source-edge = left
    input-router.cfg.edge.lw.source-width = 1366
    input-router.cfg.edge.lw.source-interval = 0..767
    input-router.cfg.edge.lw.target-host = wsl-host
    input-router.cfg.edge.lw.target-edge = right
    input-router.cfg.edge.lw.target-width = 1920
    input-router.cfg.edge.lw.target-interval = 0..1079
    input-router.cfg.edge.lw.reverse = wl

on the laptop : the same edges, `local-host = laptop-one`,
`peer-host = wsl-host`, `link-initiator = wsl-host`, and the grant it
checks for each incoming frame [ `input-router.cmd.frame` ] :

    input-router.cfg.grant.source = wsl-host
    input-router.cfg.grant.target = laptop-one
    input-router.cfg.grant.direction = wsl-host-to-laptop-one
    input-router.cfg.grant.capabilities = shared-input

`grant.session-user` stays the AMOS user of the repo file.

edges are named sets [ `edge.<id>.*` ] : only the ones between
`local-host` and `peer-host` are used, so the repo's `ab` \ `ba`
placeholders drop out and a third laptop only adds sets
[ `edge.lt.*` toward `laptop-two` ]. one zenka still links one peer at a
time [ `peer-host` ].

use plain host names [ `a-z 0-9 -` ] : the held-off state file is named
after the peer, and a record name with dots cannot be a link name.

## 2. the host record, on the WSL host

input-router runs as the AMOS user after `root.drop_privs`, so the ssh
config, the ssh key and the cube login key of the link are all THAT
user's on the WSL host [ not the protocol-7 user's, which the external
link of `LINK-ZENKI-AND-TRANSPORTS.md` uses ]. an ssh alias for the
laptop in that user's `~/.ssh/config` -- `User` is the unix account the
laptop's cube runs as, `external.authorize-link` writes the
authorized_keys line for that account :

    Host laptop-one-ssh
        HostName <laptop address>
        User <unix user of the laptop cube>

then, as the same user :

    p7-host-edit add-link laptop-one laptop-one-ssh 42

this writes `<var>/host-edit/hosts/laptop-one.p7` [ native, mode 0640,
group = the zenka user's ] : transports `ssh-w`, ssh `laptop-one-ssh`,
address `laptop-one-ssh:42` [ 42 = the laptop's cube port, the default ],
role `input`. role `input` is read by input-router only. a record with
role `link` is managed by the external zenka's link supervisor too
[ add-link warns when it changes one ]. a re-run keeps the record's
other fields. ssh runs with `BatchMode=yes` : the laptop's host key must
already be in that user's `known_hosts`, the key must load without a
prompt.

## 3. the laptop lets the link in

the WSL host's two public halves go to the laptop : the cube key of the
AMOS user [ the b32 public half of its login key ] and its ssh key. on
the laptop :

    p7c external.authorize-link wsl-link <cube-b32> ssh-ed25519 <base64>

it refuses until a narrow grant for the label exists, in
`/etc/protocol-7/host-config/cube.cfg` on the laptop [ never the repo,
the shape of the example in `cfg/zenki/cube/access.zenki` ] :

    access.cmd.usr.wsl-link = link-upgrade input-router.frame

the authorized_keys line it writes allows forwarding to
`127.0.0.1:<cube port>` only. the laptop's cube must listen on tcp on
its loopback at that port.

## 4. check

    p7c input-router.pair-check

one line per item : `overlay`, `names`, `initiator`, `grant` [ receiving
side ], `edges`, `record` \ `link-user` \ `pin` [ initiator ], `link`
[ the last link result, no probe ]. the first line sums up :
`pair wsl-host - laptop-one : complete`.

the server pin `laptop-one_42` is taken on the first connect
[ `~/.n/remote-keys/servers/` ]. a changed laptop key afterwards is a
trust failure, never a new pin.

#,,.,,,,.,.,,,..,,,,.,.,,,,..,..,,,..,..,,...,..,,...,...,.,.,...,..,,,,.,,,.,
#DXZUQSQNWOHNH7HI3X7BDHL5OYAUJHDK4VODTIUH64L2OQQ3H7KNMQAM3L5CEJB3PVVSG3HG4VHDU
#\\\|K2Y5EACUNVRWEM6NY3XIF3VL6Y3FIANBSW7NLER3L3QHOYGDTC5 \ / AMOS7 \ YOURUM ::
#\[7]ODEAKLGY7ML4JYUSSVYISQKEKN6VUXA6HVGZGXDAK6BM46IXJUBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
