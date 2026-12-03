# image review : votes, drops, ranking, weighted acquire, safe trash

goal : images stay safe as long as possible, get out of the way as fast as
possible, and every declaration about them is collected and counted.

## slice 1 : viewer keys

- PageUp = up-vote, PageDown = down-vote, Del = drop out of the shown list
- every press counts [ repeats strengthen ] ; drop never touches the file
- keys route as action words to the client zenka [ opencv.viewer.action ],
  like the digit tag actions ; the viewer removes a dropped item itself
  [ viewer.session.drop ] and shows the next one
- panel shows `votes : +N -N drop N`

## slice 2 : vote records [ native, append-only ]

- `<records>/<image-sum>.votes.p7` : one line per event
  `<ntime> <up|down|drop> <context>` [ context = session name \ list ]
- keyed by checksum : votes survive moves, renames and copies
- opencv.votes.add \ opencv.votes.read [ totals + last event time ]

## slice 3 : ranking + review rounds

- `opencv.rank worst=N|best=N [by=votes|quality|both]` : votes, drops and
  quality metrics [ blur, clipping, brightness extremes, classifier scores ]
  -> opens a viewer session, the panel shows why an item ranks there
- confirm one by one or the whole list

## slice 4 : weighted random acquire

- `random-acquire N` picks N images with a weight from votes + quality :
  better ones proportionally preferred, weaker ones proportionally rarer,
  never zero [ a weak one appearing is one more chance to down-vote \ drop ]
- each round's votes feed the next round's weights
- recency : images shown recently are damped [ history position proximity ],
  so a round is not the same set again

## slice 5 : trash means move

- `opencv.trash <sums|list>` : rename into a trash dir on the SAME disk
  [ no usb copy ], relative path kept, an origin record per file
- `opencv.restore <sum>` ; `opencv.trash-purge older=..` a separate step
- records and votes outlive a purge

## rules

- native formats only [ no json \ sha ] ; BMW checksums as ids
- timers via base.interval.next

## open : a reload ends the batch child

2026-12-03 : twice a running opencv batch child vanished at an opencv
reload [ `reload source` while waiting for memory, `reload all` at ~ image
300 ] -- no reap line, no completion. find what ends it [ process group
signal, exit path of the reload, v7-zenki child tracking ] ; a reload must
leave a running batch alone. the rerun skips done images [ records + sum
cache ], so nothing is lost but time.

#,,..,,.,,,,.,.,.,,,.,,,,,..,,..,,,..,..,,.,,,..,,...,...,..,,...,.,.,...,.,.,
#KAN62TRWXW6MBPQDS2ESQQQ7UXSSXUKXIKP3P7LGUJMSXWTBDAJG3OTT4NIVC3TOPLQ2BWVWTY6NE
#\\\|74IB6NYVWMT3UTO2KZGNQLEHB3HOUU3YF4AGTX6DGEDK5DLEROJ \ / AMOS7 \ YOURUM ::
#\[7]SZNJJYQ7DXJWNMZVMBXLM2UGI33ESBHKU64GCVR5WEBHTQ7Y6QAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
