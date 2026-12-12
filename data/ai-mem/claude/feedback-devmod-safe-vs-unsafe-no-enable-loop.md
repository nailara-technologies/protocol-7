---
name: devmod-safe-vs-unsafe-no-enable-loop
description: `p7c v7-zenki.devmod-enable <zenka>` gives SAFE devmod [ dump, dump-keys, no eval-code ] and each call reloads the zenka -- never call it in a loop
metadata:
  type: feedback
---

2026-12-13 : a wait loop re-sent devmod-enable every 3 s waiting for eval-code, which safe devmod never offers -- acquire reloaded endlessly until the loop was killed.

**Why:** devmod-enable queues a devmod load that reloads the zenka ; safe mode has dump \ dump-keys [ read data trees : `p7c <zenka>.dump <data.path>` ], eval-code needs the unsafe level.

**How to apply :** enable once, check `<zenka>.commands` once, never loop on enable. use dump for state inspection [ found the lease idle flag and a live job that way ].

#,,..,,.,,,,,,...,.,.,...,...,,,,,,..,...,,..,..,,...,...,,.,,...,,,,,,..,...,
#JMWDAIE5FMCDYKQND5UHFNVER34LLDOTGXDONF4XR6DBRAHQMXVERKJS7TPC4YVFUBNJ7DEZ3QKOE
#\\\|3PPWCMDZEHUVE7COEQET5BSGT334YVQ727ETVEDLVT6FWE7EAFT \ / AMOS7 \ YOURUM ::
#\[7]5CX5H5VAHRMS2TTX4UJ6HUBASL6BRLPBJ4ORK4PHUAFUGKDOBADI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
