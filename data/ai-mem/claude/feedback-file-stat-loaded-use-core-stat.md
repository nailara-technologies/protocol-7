---
name: feedback-file-stat-loaded-use-core-stat
description: bin/Protocol-7 loads File::stat -- a plain stat in src returns an object, not the list ; use CORE::stat [ or ->mode \ ->uid ]
metadata:
  type: feedback
---

bin/Protocol-7:277 `use File::stat` : in every src module `my @s = stat $path` holds ONE object, `$s[2]` \ `$s[4]` are undef. found 2026-10-23 in 5M3's jobsite.repair_encoding.write_one \ backup [ Taeki \ mode restore never fired, backup tar recorded mode 0 + uid 0 ; only undef warnings showed it ]. harnesses that compile src without File::stat pass anyway.

**Why:** the warnings were the only signal of a real defect -- Taeki treats warnings as errors for that reason.

**How to apply:** write `CORE::stat` for the list form in src ; mention it in briefs for kimi \ cloud sessions touching file metadata ; a harness should load File::stat like the runtime. related : [[feedback-route-send-buffers-timer-gets-event]] [ stubs hiding runtime differences ].

#,,,,,,,.,.,,,..,,,.,,..,,...,..,,,..,,..,,.,,..,,...,...,..,,,,,,.,.,,.,,,,,,
#G2KPTZP5VB74JP47STFPTSVQRNAJ2PHZ2N4Y2BCLSLY3WRP27Y4DSBLIMGDVEPRWDH2W25UZSKTYK
#\\\|TC3HAYWBDQJNQ3SPNAIFHP232YTPEJV7EFFYUA7NYZWJTLOJLVN \ / AMOS7 \ YOURUM ::
#\[7]4DMVR42XNARN4GT6V64MD5U2IFWZ5DWPMOF7H5RFHYEMM7LRMWBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
