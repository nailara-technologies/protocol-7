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
    member or stream gets through is looked up there. the form says only that,
    what is done there is up to the zenka behind it. reserved, the reader takes
    it, nothing answers to it yet

words that are taken already [ user ], so `filter` alone is not the name of it :

  . filter chain  : inside of one zenka, on a connection. compiled on demand
    into one nested call, for encryption, compression and the like
    [ filter.compile_chain, built and tested for the prototype of 2012, idle
    since then for want of a use case. the link encryption could be the one ]
  . command relay : a zenka between two cubes, maps and filters commands, the
    filter of the security topology [ data/tasks/command-relay-zenka.md ]
  . tunnel        : encrypted link between hosts, partly the external zenka now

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

  . `mpv.set-speed` rounds to 0.01, too coarse to hold a line. `mpv.setting
    speed` does not round, the follower sets the speed by itself
  . `X-11.set_opacity` takes whole percents, enough to begin with
  . `mpv.fade` runs on `base.curve` with a duration, for the volume only : the
    same curve can carry volume and translucency together
  . the time between two hosts, see below

## the follower : `mpv.follow-time <since> <from> [rate] [delay]`

since is a wall clock time, from the place in the media at that moment. `:stop:`
lets the player run on by itself, without parameters it tells how far off it is

  . pulls in by speed, at most 2 percent, beyond half a second it jumps and
    learns how long a jump takes. a sound card running off is learned as well
  . switches the pitch correction off : that moves the sound in blocks
  . asks for the audio position, without sound for the one of the picture

two real players on one line once they had settled, read from mpv by a third
connection, not at the loudspeaker or screen [ 2027-01-01 ] :

    sound, real card, pitch correction off    below 0.1 ms apart, worst 0.5
    sound, real card, pitch correction on     1 to 7 ms, worst 24
    the same by the position of the picture   2 to 3.5 ms, worst 50
    picture only, 60 per second               the same one, worst 1.5 apart

in the running zenka the sound server of wsl showed what rough means : its
positions jump by 20 ms, at worst 70, with nobody following. the follower learns
how rough the answers are and trusts single ones less, then both players stay
within about 6 ms of the line by their own reading

an `audio-<n>` instance fetches its own playlist at the start and fades to its
start volume at the first change : a group has to wait until that is over

## two hosts : sound here, picture there [ user, 2027-01-01 ]

one player with the sound on the host at the audio system, one with the picture
on the host at the beamer, a laptop or a tablet. no sound server is reached over
the network, only the line of time goes across. `delay` per output takes care of
a beamer that shows late

  . first look : the clocks of two hosts differed by 135 and 143 ms from the
    wsl host, which has no time service. far too much without a correction
  . measured with 150 questions over one open connection : best way there and
    back 4.3 ms, so within 2.2 ms, the ten best agreed within 0.1 and 0.6 ms
  . `system.clock-peers` has this already, with one question per connection and
    the whole wait as bound. many questions on one connection and the quickest
    of them make it precise enough for picture and sound
  . tried : sound on a laptop, picture on another host, all over wi-fi. both
    about 1 ms off the line, each clock known within 2.3 ms, no frame dropped.
    measured at the players, the delay of screen and speaker comes on top
  . the clock of the wsl host moved by 24 ms against the others in an hour
  . a click into the picture moves one player only, the follower pulls it back :
    a jump has to change the line of the group
  . the offset goes into `since` of each host, no clock has to be set. it has to
    be measured again now and then, clocks drift

## exact dark colours

`--vo=gpu-next` lightens dark drawings of a lua view : 17 13 46 instead of
9 5 42, a grey veil around every glow. `--vo=gpu` draws them as given. pictures
and the plain background are right with both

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

### first version [ 2027-01-01, tried with two players on one host ]

  . `add <group> <player> [delay] [clock]`, `drop`, `play`, `hold`, `seek`,
    `mode together|separate`, `show`
  . a player that drifts follows the line. a player a hand has moved takes the
    line with it [ jump, key held down, pause ] : it tells `moved`, the group
    tells the others, never the one that reported. separate : only that deck
  . who may be a player is listed in the access rules of the cube, by name
  . still missing : speed changed by hand, strength of the pull, shares for a
    fade, clocks measured by itself
  . a fresh `audio-<n>` fetches its own start playlist and throws out a file that
    was given to it too early

## the disc as a player, and a player on another host [ 2027-01-01 ]

`mpv.view <view> <media file>` plays a file with a view drawn over it, first view :
`disc`. the script comes from the own lua directory only, by name. beside the
media lie `<name>.disc` [ beats, kicks, silences, colours, read as text ] and
`<name>.disc.png`. `mpv.view disc off` or another file hides it, its keys go too

  . tried in the zenka : disc and a sound player in one group, cursor keys and
    space in the disc move both
  . nothing beside the media : `audio.mix-disc <path>` makes both from the beat
    course, a few seconds once the mix was measured. they stay in
    `/var/protocol-7/audio/disc/<version>/` by the checksum of the mix. the
    audio zenka has to be able to read the mix, `/var/protocol-7/audio/mixes/`
    is the place for them [ a private home directory is closed to it ]
  . the other way round over a link, when only the other host can dial : its
    record here has the role `follow`, the players are then
    `<link name there>.cube.mpv[audio-0]`. nothing else is let through
  . a player without a sound device runs on a silent output : a picture alone is
    no clock. a host without a sound server plays through alsa
  . the group lives where the hand is. a key press reports to the own cube, only
    the line goes out over the link, so one link in one direction is enough
  . a distant player is added as `external.<link>.mpv[audio-0]`, with the clock
    `external.list links` shows for it [ in seconds ]
  . the other host lets in the role `follow-link` : `follow-time` and its clock,
    nothing else. the file is loaded there, not over the link
  . a hand on the distant player does not move the group yet
  . a player fades to its start volume once : one that shall be silent gets its
    volume after the file runs

#,,..,.,,,...,,.,,.,.,,,,,...,..,,.,,,,..,,,,,..,,...,..,,...,...,,..,...,..,,
#BQT6LW7K2VRBVTG4RDP7NV3EURJMGFBJ5VYPYOBS2LKNGW27CMMO5P7BATHEJPDTHUP6DALJMR5AW
#\\\|4IZHJISPNNAL76RIEJ7KDYOITPLPDO67QGZHWMDBIQK4UC7JQEP \ / AMOS7 \ YOURUM ::
#\[7]U52A44QHGGPJ5JRD7AYXA4VYMJKORTVOCMOCHGUMG4FL6Z27PIBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
