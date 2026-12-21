---
name: kimi-tests-miss-zenka-runtime
description: kimi's stub tests pass while the running zenka fails : always try new zenka commands live before signing, list of the traps found
metadata:
  type: feedback
---

every kimi viewer delivery on 2026-12-20/21 passed its own tests and failed in the running zenka.
the traps, each found only by calling the command live :
- plain stat is File::stat inside zenki : CORE::stat [ permission bits were undef, every file 'unreadable' ]
- gtk is only loaded in the window child : the parent must autoload Gtk3 itself
- real chk-sum.amos is 7 chars, a stub gave 77
- multi-line replies need mode size, and size does not survive the child -> parent reply path : one line
- kimi wrote fake signature blocks [ PLACEHOLDER \ UNSIGNED ] into new files : remove before signing
- kimi re-broke a test fix of mine [ gif bytes ] : re-run tests after every kimi pass
- test traps : fork order [ a child forking again ], exit in a forked child runs END blocks [ POSIX::_exit ],
  waitpid in END overwrites the exit code [ local $CHILD_ERROR ], `check 'x', A and not B` drops B

**Why:** the stubs imitate the zenka and agree with the code's assumptions, so they cannot catch them.
**How to apply:** after review, restart or reload the zenka I started, call the new commands for real
[ p7c, xdotool, screenshot ], then sign. related : [[session-handover-viewer-notify-orphans]]

#,,.,,,,,,,,.,.,,,,,,,,,,,..,,...,,,.,...,...,..,,...,...,.,.,...,,.,,,.,,,,.,
#I42H6GBA2XUYJDVS53FHUIPDI2JQ7EMBNETIAQ5U64RCJ7QMYPIIRKQRUUWBOUMYLQC4HKSVM3HE6
#\\\|65CQSC7BJTYQVDP6FVG72YV2QUQBL7DDPVOWJ5O5PWXAKCSG5VA \ / AMOS7 \ YOURUM ::
#\[7]U36D6ON2BAT5DUS5M7K2BS2XPEFFXAYAW55DUIJLZZ7TVKPV6IDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
