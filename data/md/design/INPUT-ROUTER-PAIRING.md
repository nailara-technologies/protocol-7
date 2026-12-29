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

## 2. the one link record, on the WSL host

one host pair = ONE link [ brief 114 ]. the external zenka's link
supervisor dials the record [ role `link` ], input-router frames route
over it as `external.<peer>.input-router.frame` and vnc-adapter commands
as `external.<peer>.vnc-adapter.*` -- one ssh, one authentication, one
authorization, one grant. the vnc picture itself never crosses the link :
vnc-adapter opens its own ssh tunnel for it [ `ssh -L`, the alias of
`vnc-adapter.connect` ].

the external zenka runs as the protocol-7 user after `root.drop_privs`,
so the ssh config, the ssh key, `known_hosts` and the cube login key of
the link are all THAT user's on the WSL host [ not the AMOS user's ]. an
ssh alias for the laptop in that user's `~/.ssh/config` -- `User` is the
unix account the laptop's cube runs as, `external.authorize-link` writes
the authorized_keys line for that account :

    Host laptop-one-ssh
        HostName <laptop address>
        User <unix user of the laptop cube>

then the record [ any user of the zenka group : it is written 0640,
group = the zenka user's, so external and input-router both read it --
only the ssh and cube keys must be the protocol-7 user's ] :

    ./bin/Protocol-7 host-edit add-link laptop-one laptop-one-ssh 42 wsl-link

this writes `<var>/host-edit/hosts/laptop-one.p7` [ native, mode 0640,
group = the zenka user's ] : transports `ssh-w`, ssh `laptop-one-ssh`,
address `laptop-one-ssh:42` [ 42 = the laptop's cube port, the default ],
roles `link input`, link_user `wsl-link` [ left out : the record keeps
its own, else `external.cfg.link_user` ]. a re-run keeps the record's
other fields and adds the roles. ssh runs with `BatchMode=yes` : the
laptop's host key must already be in that user's `known_hosts`, the key
must load without a prompt.

vnc-adapter routes to `external.<alias>.vnc-adapter` : with an ssh alias
that is not the record name, the WSL host's
`/etc/protocol-7/host-config/vnc-adapter.cfg` names the route :

    vnc-adapter.cfg.route.laptop-one-ssh = external.laptop-one.vnc-adapter

an older record with role `input` only still works : input-router then
opens its own link [ as the AMOS user ], vnc-adapter has none --
`pair-check` reports it on the `vnc` line, re-run add-link.

## 3. the laptop lets the link in

the WSL host's two public halves go to the laptop : the cube key of the
protocol-7 user under the label [ the b32 public half of its login key ]
and its ssh key. on the laptop :

    p7c external.authorize-link wsl-link <cube-b32> ssh-ed25519 <base64>

it refuses until a narrow grant for the label exists, in
`/etc/protocol-7/host-config/cube.cfg` on the laptop [ never the repo,
the shape of the example in `cfg/zenki/cube/access.zenki` ]. the one
grant covers both users of the link :

    access.cmd.usr.wsl-link = link-upgrade input-router.frame vnc-adapter.share vnc-adapter.share-secret vnc-adapter.stop vnc-adapter.status

the laptop's `vnc-adapter.cfg.control-peers` names the same label
[ `wsl-link` : the caller the laptop's cube sees for a routed share ].

the authorized_keys line it writes allows forwarding to
`127.0.0.1:<cube port>` only. the laptop's cube must listen on tcp on
its loopback at that port. the vnc tunnel is a forward to the vnc port,
so it needs its own ssh access [ the link key's permitopen refuses it ].

## 4. check

    p7c input-router.pair-check

one line per item : `overlay`, `names`, `initiator`, `grant` [ receiving
side ], `edges`, `record` \ `vnc` \ `link-user` \ `pin` [ initiator ],
`link` [ the last link result, no probe -- `routed` : over
`external.<peer>`, its state in `p7c external.list links` ]. the first
line sums up : `pair wsl-host - laptop-one : complete`.

the server pin `laptop-one_42` is taken on the first connect, in the
protocol-7 user's `~/.n/remote-keys/servers/`. a changed laptop key
afterwards is a trust failure, never a new pin.

#,,,.,,..,,..,.,.,.,.,..,,...,...,.,.,,..,,..,..,,...,...,...,..,,...,..,,,,,,
#FDCLYPFGWDLH7NP5VTMVC4NG2TGZ3GSC5TR7MLZSP5KXUWBPXSVNSOBXDN4CBACA4X3I7NC2SJTOU
#\\\|VC4RAGIVKIFNMBSQKH4FYJFCTM4MSTCEXPD6USF3WY642ZI2YWJ \ / AMOS7 \ YOURUM ::
#\[7]IJ6VH4JI656K2FACSYFGFEJVJRRTB47AST4V2GEDLBIC3Z5REODQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
