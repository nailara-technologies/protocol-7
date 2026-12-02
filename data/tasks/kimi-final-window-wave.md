## kimi final window wave [ 2026-12-02 ]

status : READY -- prepared to dispatch in parallel in the last short kimi window before
the 7d reset. each entry names its task file, its scope and the files it OWNS : runs in
the same wave never share an owned file. a shared list [ cube access, a zenka load list ]
is edited by one entry only, named below.

common rules for every prompt [ paste as is ] :

    working tree only, NO git commit, NO sign, NO zenka start \ restart \ reload.
    no sha, no json internally [ native formats, AMOS \ BMW checksums, ntime ].
    lowercase comments, [ ] not ( ) in comments. every new or changed src file passes
    bin/format-code -c, every test passes. do not touch, restore or delete files you did
    not create or change -- other kimi runs work in the same tree. append a 'done'
    section to your task file : files, test results, what needs a live check.
    model k3.1, thinking low.

## wave A -- image line [ after the current viewer slice 2 \ opencv client commits ]

1. viewer slice 3 : the viewer zenka
   - task : opencv-image-viewer.md [ slice 3 plan written by slice 2 ]
   - owns : cfg/zenki/viewer/*, src/viewer.cmd.*, cube auth.zenki line for viewer
   - routed commands = the session api [ attach, set-items, show, sort, overlay, detach ],
     the same client code in-process or routed

2. viewer ring plugin
   - task : character-ring.md
   - owns : src/plugin.viewer.ring*, bin/dev/tests/viewer-ring-plugin-test.pl
   - draws the ring layout from opencv.ring.layout numbers ; pure geometry tested,
     gtk calls thin. plugins load per session, a failing plugin disables only itself

## wave B -- independent lines [ can start any time ]

3. invoke-web batch ranges and profiles
   - task : invoke-web-batch-ranges-and-profiles.md
   - owns : src/invoke-web.batch*, cfg/zenki/invoke-web/* [ only wave entry touching it ]
   - parse + expand + :dry-run: first ; the real submit path reuses the existing queue

4. amos7 config reader
   - task : amos7-config-reader.md
   - owns : data/lib-path/pm/AMOS7/Config*, bin/dev/tests/amos7-config-reader-test.pl
   - standalone, read-only, the three resolve steps of the brief ; no change to
     src/base.parser.config

5. jobsite stack statistics
   - task : jobsite-stack-statistics.md
   - owns : src/jobsite.stats.*, its test ; command registration in cfg/zenki/jobsite/*
   - counts from the stored postings, native output

6. coding policy store, slice 1
   - task : coding-policy-store-and-safe-queue.md
   - owns : src/coding.policy.*, its test
   - the record format + read \ write \ list only, no wiring into the coding zenka yet

7. claim lease : design pass only
   - task : claim-lease-and-quiet-retries.md
   - owns : that task file only [ no code ]
   - read the findings + models.task.* \ lease code, write a design section : states,
     instance identity, quiet retry rhythm via base.interval.next, test plan. model k3

## after the wave

- review each run on its own, sign + commit one entry at a time [ every commit needs its
  own version bump ; sign test files too, the hook refuses unsigned staged files ]
- no sign run while any kimi run is still editing : a sign run stages every modified
  signed file

#,,..,,,.,.,.,..,,..,,.,.,,,,,,,,,,.,,.,.,,,,,..,,...,...,..,,.,.,.,,,,..,,.,,
#TCPERJBF3TQYJ4LD322TGCCGESNWOLOWLCFCBU3N3VYNV2NCNK6W5P6LCDA6TUALZU6I7FL6IR2PE
#\\\|64T6F22GS4KTQU4Y2UG34HU2YAALKRHNT6BSRCRBRYC22FKPBDR \ / AMOS7 \ YOURUM ::
#\[7]DQMTD2P63LILLBCVDY4W6HYYRNW3LACZUAIT3M6JVIHNO3S3KADY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
