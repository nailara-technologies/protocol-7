---
name: no-reload-of-stopped-ondemand-zenki
description: never `<zenka>.reload` an on-demand zenka that is not running : the command starts it, a reload of a fresh start is redundant
metadata:
  type: feedback
---

any command routed to an on-demand zenka starts it -- a reload included.

**Why:** 2026-11-30 : reloading after a fix started forensics, nessus and openvas
for nothing, Taeki had them terminated again [ the nessus start also
surfaced a broken deps dir ].

**How to apply:** before reloading, check which zenki run [ `ps` \ `list
sessions` ] and reload only those ; a stopped zenka loads the new code on its
next start anyway.

#,,.,,.,.,.,,,.,.,,.,,,.,,.,,,..,,,.,,..,,,..,..,,...,...,..,,.,,,,,.,.,,,,.,,
#5VFZZ4ZDR6W5SEC2R5HEGHJTZDUQIAXRYUT4SZCRC7ZJ4HIY3ZSFAVT3GTLERH2V6X5M7AWI6P6QI
#\\\|ASC33NGA3BIGYS3T4B2EZNYZAKLH2IX4UPLR2SWW4MLJCMERPJO \ / AMOS7 \ YOURUM ::
#\[7]SQZX4DX7BLXXFUYHNQDRFYO7D7AKVAGUCJJ2AXDJ222QGYOZKICQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
