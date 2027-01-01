# player groups : several mpv in time, faded by three values

asked for by the user, 2027-01-01 : fading and sync between mpv instances as
generic as possible, with or without an interface, also for parallel displays.
only volume, speed and translucency are adjusted, the cheapest way to all of it

## the idea

a group shares one line of time, every player follows it by itself :

    place = start + rate * ( now - since )

  . the group only says something when the line changes [ start, pause, jump,
    other rate ]. between two changes there is no traffic
  . each player compares its own position with the line and corrects by speed,
    a jump only when it is far off and not to be heard or seen
  . a player that joins late or comes back needs nothing but the line
  . the interface is a guest : it sets the line and the shares, the group runs
    on without it

## the values per player

  . speed        : follows the line, set by the follower alone
  . volume       : share of the sound, equal power
  . translucency : share of the picture, needs a compositor
  . delay        : fixed, per output [ a tv shows later than a laptop ]
  . map          : own time to the line. default is the same time, a mix gives
                   its beat record [ line in beats ], a clip an offset

## how the line reaches the players [ user, 2027-01-01 ]

one command to a group target, `mpv[.:<group>:.].<command>` : the cube walks over
all sessions of that name and subname in one loop and puts the line into the
output buffer of each [ base.handler.command.route_to_target, group mode ]. no
other event is handled in between, nothing can go between two players

  . the writing out and the reading of each player come after that : the
    spread is small, not zero. so the line carries its own time [ since ], a
    player that reads it later still lands on the same place
  . a start lies a little ahead of now : everyone has read it by then

the members are in the session data of the cube, beside the subname [ user ] :
`cube.session-groups decks wall` sets the groups of the own session, always the
whole list, `:none:` leaves them all. it ends with the connection

  . `mpv[.:decks:.]` reaches every mpv in that group, nobody in it is an answer
    and starts no zenka
  . a form of its own, because a subname is a security context [ user ] :
    access rules name `mpv[audio-0]` as a receiver. with one form for both, any
    mpv could have called its group `audio-0` and got a copy of what is meant
    for the real one. a subname neither starts nor ends with a dot or colon
  . an access rule has to name the group form, or be `**`. `mpv[*]` does not
    include groups, `*` takes no dot
  . for the same reason a session cannot change its subname at the cube.
    `mpv.change-subname` works inside mpv only and fetches the playlist of the
    other tile, the cube keeps the old name
  . every session of the name may join any group : a group command carries
    times and shares, never a secret
  . a group belongs to one zenka name, so the access rules of that name hold.
    a name for members of several kinds would need its own rules
  . `set-routing-mode <name>[<subname>] group` does the same for a plain
    subname, declared from outside
  . the caller of a command closes it with the first reply : a group command
    goes out without a reply id, players report by themselves

who decides what, after the start of a player :

  . where the window is : tile zenka, read by mpv at its start
  . what it plays       : content zenka, asked with the subname inside mpv
  . who receives        : the cube, by the subname of the login, fixed
  . when                : the group, can change at any time

measured in the running cube, two connections in one group, 300 commands :
0.22 ms between both arrivals [ worst 0.47 ], 0.52 ms to the first one

the two forms [ user ], they differ in where the lookup happens :

  . outward `[.:decks:.]` : one to all. the cube looks up who is in the group
    and hands the command to each
  . inward `[:.mux.:]` : many to one. the cube only needs the one place, which
    member or stream gets through is looked up there : a filter, a multiplexer,
    a tunnel. reserved, the reader takes it, nothing answers to it yet

## what falls out of it

  . one film on several displays or hosts : same line, everyone full share
  . a wall of displays : the same plus a crop per player
  . cross fade of two films or pictures : two players, shares move
  . two decks : map is the beat record, the rate moves with the fader
  . picture here, sound on another host : shares 0 and 1

## known from the trial [ decks, one host ]

  . 160 ms apart to below 5 ms in about 25 s, then within 6 ms, as reported by
    mpv. not measured at the loudspeaker or the screen
  . correction at most 2 percent, moved by at most 0.2 percent per step. with a
    picture only it may pull harder
  . two full hd decks at 60 frames on the large screen : none dropped

## what is missing in the zenki

  . `mpv.set-speed` rounds to 0.01 : one step is 10 ms per second, too coarse
    to hold a line. the follower needs about 0.0001
  . `X-11.set_opacity` takes whole percents, enough to begin with
  . `mpv.fade` runs on `base.curve` with a duration, for the volume only : the
    same curve can carry volume and translucency together
  . clocks of several hosts : `system.clock-peers` compares them, its bound is
    the whole wait for the answer and includes the ssh path. no peers are set
    up yet, how close two hosts get is not measured

## order

  0. group mode of the cube, declared for a subname
  1. follower inside the mpv zenka : line + map + delay, speed unrounded
  2. `player-group` : line and shares for several players of one host
  3. fade by duration for volume and translucency together
  4. same over two hosts, first measure the clocks, then the picture with a
     camera or a light sensor
  5. decks of the phrase spiral as first guest, python trial retires

## the zenka : player-group [ name chosen by the user, 2027-01-01 ]

holds line and shares of every group, no sound or picture of its own. keys,
touch, a midi fader or a script all speak to it, none needs to know mpv. when
it is gone the players go on along their last line. `decks` or `wall` are names
of groups, the subname of their players

  . session id  : to address one player, ends with its connection
  . instance id : to remember a player, v7-zenki keeps it over a restart of the
    player. it is random, a restart of v7-zenki itself gives new ones
  . output name : for what has to last [ delay of a display, crop ], in the
    configuration
  . a fade goes out as one message with the shares of all players, each takes
    its own by session id : both sides start from the same message

#,,..,.,,,.,.,,..,,..,,,,,,.,,,..,.,.,..,,..,,..,,...,...,..,,...,,..,.,.,..,,
#FGHGQMWRIKIKNKVJD7HZ63JJSBIQSHQP3JJWVN2G4ZTRWZ7PAD2MXMTXCMV3BKRKG2Q2JNJG4QAGI
#\\\|OZ5ISTXTNSJUGE7J5K5ETTRPICAPG72CWM6QEHE7KNTKQAX33LD \ / AMOS7 \ YOURUM ::
#\[7]XDJLDW6GSWSRDFTXCTGGO673KBMKN4H4CHNZNVWSG5ADDY66HMCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
