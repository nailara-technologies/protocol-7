# live window and idle resources

status : ideas of 2026-12-09, design only. the ledger itself is
`RESOURCE-ACCOUNTING-UNIFIED.md`, nothing here changes it.

## 1. live window

a tile that shows a camera picture or a stream, generalized from the
`storchencam` zenka : any source, time and temperature over it. the same box
has a second face for network management [ what is connected, reachable,
changed ], for the own network only. model : the base is free, customization
and maintenance are paid, everything generic returns to the base.

## 2. kitten window

the public stream through `mpv`, silent by default, its owner named and linked.
no captures in the repo, ask the owner before a paid use. on a lost stream :
wait, retry with growing pauses [ `base.interval` ].

a look at a few small frames decides before the window opens :

| state | seen | window |
|---|---|---|
| empty | no cat | closed, looks less often |
| hidden | no cat, but the blanket breathes | opens softly, no label |
| sleeping | cat, little motion | small and dim |
| playing | cat and motion | opens gently |

- two or three equal looks before a change, overlays masked out
- breathing : tiles of the picture, half a minute at a few frames per second,
  a steady rhythm of 0.25 to 1 per second in neighbouring tiles. what all
  tiles share is subtracted : the key frames of the stream pulse as well
- dreaming : short uneven bursts over the breathing, triggers nothing. waking :
  motion that grows and starts to travel
- first step : motion alone, then the detector in `opencv`

## 3. text in space

built as a test page [ `visual.v7.ax/grid-v17-test.html` ]. next : the `ticker`
zenka passes its text on, opt-in, the 2d ticker stays. a formation is
4 + 2 + 4 = 10 subcubes wide, a letter 1 + 7 + 1 + 1 = 10 high with its
underscore. a position letter can be checked by every neighbour, a state
letter is a claim and needs a signature. a network heartbeat needs no
messages : network time modulo 2043 ms [ 1274 on, 769 off ].

## 4. idle resources

- two doors : pay now, or connect hardware and build up over time. the same
  functions for both, a starter allowance from the public pools
- pay never follows a number reported about oneself. the vm price is the
  ceiling [ public ], electricity the floor [ stays on the own machine ], the
  rate is the same for everyone per unit of proven work
- both are starting values. after that use against capacity moves the rate, in
  small steps per frame. a forecast may plan and advise, never set the rate
- paid traffic that expires, empty disk space and a machine that runs anyway
  cost almost nothing : people stay connected at any rate. the own use comes
  first
- caching what is loved frees capacity. that is room, it issues no drops :
  `store` receipts pay for keeping it
- relaying is not payable yet [ `transport` proof is open ]. an idea : the one
  who saves pays, from a prepaid slot, so false claims create no drops. fake
  receivers stay open
- a sold token is a promise : what was sold and not yet delivered stays covered

three gears on a desk : **quiet** [ mouse or keys : 10 percent or paused ],
**idle** [ most of it ], **wanted** [ the owner waits for a result ]. down at
once, up slowly. gpu work in short pieces, large memory is put away, not slowed.

## small and large view, and the tile zenka

A live window has two views : a miniature [ dim, slow ] and a large one
[ fluid, opens on click ]. Size, place and brightness are remembered for each
view and stream, as shares of the screen. Start values : 1/13 and 5/13 of the
screen width, 35 % and 55 % brightness. One player is resized, never two :
a second stream on click would start with a black pause.

`tile` was made for appliances : fixed groups, switched as a whole. It stays
that way by default, and grows in steps that are useful one by one :

1. move instead of restart : when only the place of a tile changed, its window
   is moved. Today any changed entry is put on the start list [ read in
   `tile.process-tile-group`, not yet tested live ]
2. remembered places : moves and resizes by hand are kept per tile, the group
   file holds the defaults, one command resets to them
3. one tile at a time : add, remove, move one tile without switching the group
4. smooth transitions : one time based curve for move, size and opacity, the
   same spring as the grid
5. shared tiles : several children in one tile, as `universal` does it, with
   its waits replaced by events. A still picture is one of the children, so an
   idle tile costs almost nothing

Windows the tile zenka did not place are left alone.

#,,.,,,,,,.,.,,..,,,.,.,.,...,.,,,,.,,..,,..,,..,,...,...,...,.,.,.,,,.,.,.,,,
#W3MGQJUNQ7JQQSEC4GHLQXDM5E3HNDASGCCHUB4PR576ZDAX2VI7V4ARRH2LFMSWSSWMRMJRXVFI6
#\\\|I7KRGWRE3GNL3IEUQWG6UKIN6VLHNGS7657V437F3KIDTUWICKP \ / AMOS7 \ YOURUM ::
#\[7]IVXK6UUCBIBJWD5ZQDNDII2GJG3QQCJW7NKZX5Y5NKFHIVY4AWDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
