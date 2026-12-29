# zenka stop and wake

the whole model of when a zenka is started, woken or kept down, in one place. every decision point in the code
carries the pointer :

`## start \ wake rules : data/md/design/ZENKA-STOP-AND-WAKE.md -- extend the intent declarations, never add a gate here ##`

decision points : `v7-zenki.zenka.cmd.start`, cube's on-demand branch in `base.handler.command.route_to_target`,
`v7-zenki.zenka.cmd.terminate`, `v7-zenki.zenka.cmd.clear-manual`, the interactive marker
[ `cube.cmd.select-strm-mode`, `cube.route.interactive_admin`, `nshell.declare_interactive` ].

## the three intents

a call to a zenka is one of three intents :

- **read** : the caller wants an answer only if the zenka is there. a read never starts a stopped on-demand zenka,
  cube answers at once : `(<id>)FALSE not present [ read call, '<name>' is not running ]`. no queue entry, no
  `start_once`, no watchdog, no `starting` mark.
- **work** : the caller needs the zenka to do something. a work call to a stopped on-demand zenka queues the call,
  starts the zenka and replays the call once it is online. **unlisted commands are work.**
- **essential** : declared and listed, routes like work today. it never passes a hold. reserved for later
  [ e.g. a call that may wake a zenka through a plain stop where work may not ].

### the target declares

the target zenka declares its intents in its own `start.cfg` [ v7-zenki reads start.cfg while the zenka is down ] :

```
command.intent.read      = get subscribe
command.intent.essential = sync
```

command words without the zenka prefix. a deeper path [ `settings.child.get` ] is always work. v7-zenki builds
`<v7-zenki.intent>` at on-demand registration and pushes each changed list to cube with
`cube.ondemand-zenka intent <name> <read|essential> [words]`. `v7-zenki list intents` shows every on-demand zenka,
`UNDECLARED [ every command is work ]` where nothing is declared.

declared today : `settings` read = `get subscribe`, `weather` read = `temp`.

### the caller may only downgrade

- a caller can turn work into a read : `v7-zenki.notify_online <name>` without `:start:` waits for presence and never
  starts anything, the read is sent after the presence answer.
- a caller can NOT turn a declared read into work : `base.strm.subscribe` with `start => 1` that gets the read-call
  refusal waits with `notify_online` without `:start:`.
- the one exception is a person at a terminal, below.

### interactive admin reads are work

a person who types `:: settings.get x` wants the answer -- for that caller a read is work [ brief 116 ].

- **the marker** : `p7c` and `p-7-r` [ and so the `::` \ `:::` symlinks ] send `select-strm-mode interactive` after
  authentication, before the command, only when stdin AND stdout are a terminal [ `isatty` ]. nshell sends it for its
  typed lines [ the zenka `nshell.declare_interactive` and legacy `bin/nshell`, both only on a terminal ].
  `select-strm-mode` is already open to every user and zenka [ `access.cmd.usr.*` in cube's `access.zenki` ], an old cube answers the unknown word
  FALSE and the clients go on.
- **who counts** : cube keeps the marker only for a user session [ auth method not `zenka` ] whose user is the AMOS
  user [ `<system.AMOS-user>` bare or `unix-<AMOS-user>`, a `[subname]` stripped ]. from any other session the marker
  is answered TRUE and ignored [ logged ]. a zenka session named like the AMOS user is still a zenka session.
- **scripts, cron, pipes** running as the same user send no marker : they stay readers. otherwise the blind sender
  problem returns through the side door.
- **effect** : in the on-demand branch a declared read from such a session is queued and starts the zenka like work.
  the reply stays exactly what the zenka answers : a note mixed undeclared into a reply value is no reader's field [ decorations are information only where readers know them -- data/md/design/CONSOLE-SEARCH.md, log levels in the colours ]. the start is logged
  [ `<name> started for an interactive admin read`, base.zenki.ondemand.handler.startup_reply ]. a first version
  appended a note to TRUE \ FALSE \ SIZE replies and broke every caller that parses them -- removed the same day.
- **nshell limit** : the marker is per session, not per line -- nshell's own automatic sends on that session count as
  interactive too. none of nshell's modules [ auth.client net protocol io.unix ui ascii format.yaml editor nshell
  devmod ] sends a declared read today.

## the two stops

- **plain terminate** [ `v7-zenki.terminate <name>` ] : the zenka is stopped by hand, the mark
  `<v7-zenki.zenka.manually_stopped>` is set. this is the appliance meaning of the manual mark : implicit starts
  [ self-heal, restart cascades ] stay refused while the mark stands. a **work** start [ cube's on-demand routing, a
  user, `notify_online :start:` ] starts the zenka again and clears the mark. a read never does.
- **`:hold:`** [ `v7-zenki.terminate :hold:[seconds:] <name>` ] : the one strong stop. every start is refused while
  held, with one text :
  `blocked : zenka 'x' is on hold [ until released \ 'v7-zenki.start x' ends it ]` or `[ for N s \ .. ]`.
  refused : work calls, interactive admin reads, routed `:start:`, internal `start_once` without session, dependency
  starts [ a held dependency refuses every start of its parent, checked before any mark is touched ], internal
  `zenka.cmd.start` without session, any start with a mode.

### holds without quiet exits

a hold ends only by :

- expiry of its seconds,
- `v7-zenki.start <name>` [ `zenka.cmd.start` with a session id, no once, no recursion, no mode ].

there is **no admin bypass** : an interactive call of the AMOS user is refused too, the reply names
`v7-zenki.start <name>` as the way to end it. nothing else deletes a hold [ only `cmd.terminate` sets them ].

### clear-manual

`v7-zenki.clear-manual [names]` expires timed holds first, then clears the plain marks only. a held zenka keeps its
hold AND its mark and is named in the reply :
`'manually stopped' status cleared [ 0 zenki ] : on hold, kept : settings [ 'v7-zenki.start <name>' ends a hold ]`.

## extending the model

a new caller that should not wake a zenka : declare the command as read in the target's `start.cfg`. a new caller
that must wake it : leave the command unlisted [ work ]. do not add a check for one caller in the shared routing or
start path -- the history below is why.

## history

- **the manual mark, appliance meaning** : a zenka stopped by hand stays down against implicit starts [ self-heal,
  restart cascades ] -- like an appliance switched off at the device, not at the wall.
- **6970a06754** [ 2026-11-07 ] : `v7-zenki terminate :hold:` -- refuses on-demand starts until released.
- **9331d83231** [ 2026-12-23 ] : made every on-demand start from the network implicit, so a zenka stopped by hand
  stayed down until `v7-zenki.start`. it fixed one blind sender [ protocol-7-menu's settings calls -- hue \ style
  reads that woke a terminated settings zenka ] with a gate in the shared path -- and so refused every legitimate
  work call of every caller too. why it was wrong :
  the sender's intent was the problem, not the start path, and the gate could not tell a reader from a worker.
- **113** [ f5f0cc508c ] : stop and wake by call intent -- work starts after a plain terminate start the zenka and
  clear the mark again, implicit starts stay refused, `:hold:` the one strong stop, a stopping instance is no
  presence, the menu learns settings through `notify_online`.
- **115** [ 2471f9f541 ] : the target declares its read \ essential commands, cube answers a declared read to a
  stopped zenka with `not present`, strm.subscribe can no longer upgrade a refused read, holds end only by expiry or
  `v7-zenki.start`, clear-manual keeps holds.
- **116** : an interactive call of the AMOS user turns a declared read into work, with a note in the reply. scripts
  stay readers, holds have no admin bypass.

#,,..,.,,,.,,,.,,,.,.,,,,,,,.,.,.,,,.,...,,..,..,,...,...,,,.,..,,..,,,,,,...,
#4VZL2HDQX7R5SNK7ZS7UVSQEPCXIEE4HGRQ72FYFALAN2TILNQNIOBKYLMSTE7CTGXVZMH4YEQB5Y
#\\\|ETYONS5LZ3DSHDESIK477VTHSN52AIQYURA4DVGM7X2P4T2VDOO \ / AMOS7 \ YOURUM ::
#\[7]VWCAZ5CSBZBQU66SR5J23HWJMOC7EHGRIJHTDOX6IGJUKZ5BUODI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
