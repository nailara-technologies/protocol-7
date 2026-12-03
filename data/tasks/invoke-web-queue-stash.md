# invoke-web : stash queues, load them back, idle-load

builds on invoke-web.queue.backup [ named backup before queue-set edits ]
and queue.hold \ release.

## commands

- `queue-stash [name] [items=..|last=N|:all:]` : pending rows out of the
  queue into a native stash record, one transaction ; the item rendering
  now stays. id = amos checksum of the contents, the name points at it
- `queue-stash-list` \ `queue-stash-show <name|id>` : items, models, total
  steps, created, idle flag, dependency state
- `queue-load <name|id> [:front:|:back:]` : rows back in their order, fresh
  ids ; the stash stays until `queue-stash-drop <name|id>`
- `queue-stash-idle <name|id> [off]` : mark for idle-load [ or `:idle:` at
  stash time ] ; `prio=N` overrides the order

## dependencies

- a stash records what its rows need [ model keys, loras, ref images ]
- unmet : no load attempt at all [ manual or idle ] -- list \ show name what
  is missing ; a manual load refuses with that list. checked again at each
  idle chance [ a model may come back ]

## idle-load

- when : invoke-web's queue is empty ; background work is fine because the
  fair lease makes the sides yield to each other after max_wait
  [ owner 2026-12-03 ]
  1. at handover : load an idle stash instead of yielding ONLY when nobody
     waits -- a handover asked by a waiter is always honoured first
  2. after interaction quiet : ui unused > invoke-web.cfg.interactive_minutes
     [ 13, as the interactive check ] ; it then acquires the lease like
     any other work [ waits its turn, gets a fair slice ]
- pinned : a user pin overrides the fair turns until it is lifted --
  `p7c models.gpu-lease-keep <owner> [min|off]` [ exists ] or a mode pin
  [ e.g. `models.gpu-lease-pin coding|invoke-web [min|off]` : finish one
  side's work faster ] ; while pinned to the other side no idle-load
  starts, while pinned to invoke-web idle stashes may run back to back
  ; a pin lapses by itself when the pinned side has had no work queued for
  a while [ models.cfg.gpu_lease.pin_idle_minutes, 13 ] -- one level 1
  line, the fair turns resume ; idle stashes do not count as work
  that keeps a pin alive -- but they DO count as waiting work for the
  lease : a loadable idle stash keeps invoke-web on the waiting list, so it
  gets the lease at coding's next yield \ fair turn, never skipped
- order : last stashed loads first [ LIFO ] -- what was stashed first is
  idle-loaded last ; prio= overrides
- each load : one level 1 line + a notify.info ; an idle-loaded run keeps
  the normal fair lease rules [ a waiting claim still gets its slice ]

## rules

- native formats, amos \ bmw checksums, no json \ sha internally
- timers via base.interval.next ; tests on a copy of invokeai.db, never
  the live one

#,,..,,,,,.,,,...,,,.,,,,,.,,,.,,,,,.,...,.,.,..,,...,..,,.,.,.,.,.,,,.,,,..,,
#TNVBTQJ2C27KMTVRABZ7EP7YOSGY6K3HMJ5HEGWPWGL37O62MNLHOXUVB4G3HQISFK2QQJU5PPYRW
#\\\|Z6HMWBCUXJ2J3KTHQVOYATD23TLDWZ6QNTYJRRMJG635RI7AUPZ \ / AMOS7 \ YOURUM ::
#\[7]RTXNV66B4THGH4THFP4V5TZ4BTJWQIOBMFAZ3SBNQROSD32QR4BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
