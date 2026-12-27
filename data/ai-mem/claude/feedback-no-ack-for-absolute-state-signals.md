---
name: feedback-no-ack-for-absolute-state-signals
description: signals naming an absolute target state need no queue \ ack -- 4b135a2bd added a devmod-ack round trip against agreement ; never add feedback requirements unasked
metadata:
  type: feedback
---

4b135a2bd [ devmod off \ safe \ full ] added a per-instance queue + `cube.v7-zenki.devmod-ack` round
trip. the handlers only set a flag and every state is absolute [ last signal wins ], so nothing needed
serializing ; the ack only brought cube-link races + 'send.local: unknown target : cube' noise.
removed 2026-11-05 : v7-zenki records the state at send time [ as devmod_enabled did before ].

**Why:** Taeki : adding a second or third signal type adds no serialization need -- the ack was
against agreement, a new feedback requirement nobody asked for.

**How to apply:** when extending a signal \ state mechanism, keep it fire-and-record unless the
Taeki asks for confirmation ; a new network round trip \ ack is a design change -- name it, ask first.

#,,..,...,,..,,,,,,..,.,.,...,..,,,.,,,,,,...,..,,...,...,.,.,...,,,,,,,,,.,,,
#DDZYDZ7DOLEEOE7SYON4OPBDA5QJFTQQLKIYVNPZF3MD7FQFRZPTVZ7CWMZPVEGI6OAJV3ZS7OWG2
#\\\|TS5FJ5ICXMSSPGUOJA2HIG674MKVXIDB5K62MVP7I5FZVGRQWIR \ / AMOS7 \ YOURUM ::
#\[7]GG33CL5ULCBB6UQY4SHCPQ6MWHWGGER7RKIJOWWU7PU56SRL52BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
