---
name: no-reload-of-stopped-ondemand-zenki
description: never `<zenka>.reload` an on-demand zenka that is not running : the command starts it, a reload of a fresh start is redundant
metadata:
  type: feedback
---

any command routed to an on-demand zenka starts it -- a reload included.

**Why:** 2026-11-30 : reloading after a fix started forensics, nessus and openvas
for nothing, the owner had them terminated again [ the nessus start also
surfaced a broken deps dir ].

**How to apply:** before reloading, check which zenki run [ `ps` \ `list
sessions` ] and reload only those ; a stopped zenka loads the new code on its
next start anyway.

#,,,.,...,,..,,.,,,.,,,,.,.,.,.,.,,.,,,.,,,,.,..,,...,...,..,,..,,.,,,.,,,..,,
#QGGZXPNHWELQAR3C57LBXLTDICZJRFBXA5Q46Q67IANZG3SJHTFSFB5D73CH3DVFDQ3KX22YZIDFG
#\\\|NX75ZFZVOU2VDSMUSPUWI5E564MWWFNCNOOFW26VNU3HNJYP5GR \ / AMOS7 \ YOURUM ::
#\[7]KQH4L5MGYUMAUUZR47U2K32AXYOZE3BA6WB72L56JGBOY5FCKUCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
