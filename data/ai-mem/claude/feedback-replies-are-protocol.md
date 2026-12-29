---
name: replies-are-protocol
description: never decorate a zenka reply [ notes, hints ] : TRUE \ FALSE \ SIZE bodies are protocol, callers parse them -- log instead
metadata:
  type: feedback
---

a reply is exactly what the answering zenka sends. 116 appended `[ 'settings' started for your read ]` to TRUE \ FALSE and as an extra SIZE body line -- Taeki 2026-12-29 : "that breaks protocol". removed the same day, the start is logged instead.

**Why:** every caller that parses a reply [ settings.get key = value lines, TRUE values ] reads the decoration as data.
**How to apply:** status \ side-effect notes go to the log or a separate channel, never into a routed reply body ; check briefs for "the reply says .." wording before dispatch. related [[fix-the-sender-not-the-gate]].

#,,,.,.,.,..,,...,...,,.,,,.,,..,,,.,,...,...,..,,...,...,...,..,,..,,..,,,.,,
#3JDBKCBXVCGIL6M2MQIB2CECAPRZ3TKLJOIIEU3LZFAKYV33XQILA5HWQVBX6X4UOXL2UTQHBGOBS
#\\\|J2QXV5MRYTRDWMRVVDGMMUQN2ML3D6PGW7OORKUTF7KTKTJ2523 \ / AMOS7 \ YOURUM ::
#\[7]JNE6LWEAFJTUZN7RPEX56MSPT6E2OBCRUBEVVPU6GBRVKU376SAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
