---
name: replies-are-protocol
description: never decorate a zenka reply [ notes, hints ] : TRUE \ FALSE \ SIZE bodies are protocol, callers parse them -- log instead
metadata:
  type: feedback
---

a reply is exactly what the answering zenka sends. 116 appended `[ 'settings' started for your read ]` to TRUE \ FALSE and as an extra SIZE body line -- Taeki 2026-12-29 : "that breaks protocol". removed the same day, the start is logged instead.

**Why:** every caller that parses a reply [ settings.get key = value lines, TRUE values ] reads the decoration as data.
**Refined [ Taeki, same day ] :** decorations in protocol and formats are fine as long as readers exist that understand them, with stripping / reformatting options -- and reformatting shows that decorations are information too, a sub-category namespace [ the log level lives in the console colours, console-search reads it back as `level=` ]. Taeki's phrasing : decorations are a protocol or format frame that uses style as its syntax. example : Taeki's modified git diff-highlight in the repo shows changes by colour alone, the +/- diff syntax hidden from the user on purpose -- copy-paste or a plain strip drops that frame and the pasted rest confuses a model. so a plain face should TRANSLATE known frames into explicit marker prefixes that parse back into the coloured form [ git --word-diff=plain : [-old-]{+new+} ; console-search plain : a level field ], not only strip them. what broke was an undeclared addition inside the value that no reader knew, not decoration as such.

**How to apply:** status \ side-effect notes go to the log or a separate channel, never into a routed reply body ; check briefs for "the reply says .." wording before dispatch. related [[fix-the-sender-not-the-gate]].

#,,,.,,.,,,.,,..,,,,,,,.,,,,.,,,.,.,,,,,.,.,.,..,,...,...,.,,,,..,,,,,,.,,,,.,
#CBTPYBKZAU7ISG7MG5AXUFRJ4TDCLRLOE2PQRDTSRYT2M5HWZUKIYGVSZABRO3EZ22CWUK3NHIUYI
#\\\|ICI7EO4WLHQSUJNKKVRPCRPLGKNGZSFQ62B3ZCQ73JTYJ7XWIXE \ / AMOS7 \ YOURUM ::
#\[7]NC5RAS5456OUKAVT4II725QGT3FRYZPMMUMO3DK5ZVLYBRAI24CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
