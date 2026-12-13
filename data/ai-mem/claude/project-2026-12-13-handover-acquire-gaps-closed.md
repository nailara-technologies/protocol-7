---
name: session-handover-acquire-gaps-closed
description: NEWEST 2026-12-13 evening : acquire sections pass live, episode list complete [ dates \ titles \ channels \ length ], shared id resolver, page_url kept ; open list in priority order
metadata:
  type: project
---

state at end of session, 2026-12-13 evening [ commits 640201ca4e .. c7ffb2b6e6, all on hub ] :

- sections pass LIVE : it never started when no embeddings were left [ embed.start now hands off to sections.next ] and crawled at 0.1 s per 13-144 s [ rebuild now in 1.3 s chunks, acquire-sections-chunk ] -> dedup.index.p7 saved, .sections files being written [ one episode per backfill interval ]
- File::stat import : plain `stat` in list context returns one object -> CORE::stat fixed in episodes.update [ 1970 dates ], dedup.index [ cache never hit, 3.9 MB decoded per call ], dedup.index.save, sections.pick [ always fresh ], httpd.cmd.add-vhost [ group never set ]
- episode list : estimated dates 'YYYY-MM-DD?' [ owner choice, was '~' prefix ], length column fixed [ `not $end ? ..` negated the ternary ], base.cmd.list matches an invalid regex filter as plain text [ `acquire.list episodes ?` ]
- acquire.episodes.resolve : list key prefix \ native id \ raw id \ page url, used by play, transcript, transcript-text
- transcripts keep page_url, published, title, label [ yt-dlp fields ] ; acquire.dates-backfill [ count ] fills missing date \ title \ channel through media.ytdl.fields [ --skip-download -O, no json, 1 MiB limit kept ] : run 67 saved, 1 failed, 91 rows still '?' -- no page url [ rumble entries gone from channel records, bare rumble ids 403 without the slug ]
- INCIDENT : ff7635b42d crash-looped acquire on restart [ whole-body regex scans per episode at startup blocked the loop, heartbeat kills ] -> fixed a9f65b15f2 [ first 4 KiB only ]. lesson : test kimi changes with a RESTART, not only a reload
- kimi trace of the stall had the chain inverted : verify a kimi trace against the code before acting

open, in priority order :
1. play by reference : acquire:<key> then index:<name|index-id>:<id> \ global index:<id> [[media-reference-schemes]]
2. speaker leveling, then the segment queue for worker pools [[segment-queue-worker-pools]]
3. the 91 episodes without a page url : rumble lookup by id
4. low, owner may do it : list column alignment [ id left-2 \ left-3, embed \ sections centered ], devmod loads each command separately instead of the module [ made the separate marker files ]

#,,.,,,..,,.,,..,,..,,.,,,,,,,.,,,..,,.,.,,..,..,,...,...,..,,,..,..,,..,,,.,,
#S3G7VMTZVVRVOOCLENK7WLIU24HW7FPIWLBPQBVYSENRDCBQVDE3DQV4ZRKRC3LA7XNFQPFAMWUFU
#\\\|UWSU3DR3VVM7CXRL36J63OY55BV5ALDUPP6636PFIQJTY52H37M \ / AMOS7 \ YOURUM ::
#\[7]4YBIKSJGXIJFJJG3G5BYA7LM6VMYWT3VSQ5FEZVMMOFMVURZJUBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
