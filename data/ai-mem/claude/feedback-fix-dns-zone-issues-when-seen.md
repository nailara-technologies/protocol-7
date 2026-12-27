---
name: feedback-fix-dns-zone-issues-when-seen
description: Taeki 2026-10-30 : fix dns zone issues [ invalid \ duplicate \ stale records ] when seen, no per-item ask ; mail paths verified with dig before + after
metadata:
  type: feedback
---

Taeki, 2026-10-30 : "you can of course fix such issues when you see them"
-- about dns zone defects found while reconciling [ CNAME next to MX,
duplicate NS, MX on a stray name, old host names ].

**Why:** the zones get reconciled for the move to our own nameserv
[[project-2026-10-30-nameserv-zone-delegation-plan]] ; leftover defects
only carry over.

**How to apply:** fix them directly in the zones we manage [ nameserv ],
name each fix in the report. anything on a MAIL path [ MX, the CNAME
chain behind it -- see /data/backup/mail/atom/MAIL-CHAIN-NOTES.md ] : `dig MX` against the
serving nameservers before and after, keep the served answer identical
unless Taeki asked to change it. registrar [ inwx ] edits : only
through access Taeki set up, never with credentials found elsewhere.

#,,,.,.,.,..,,,.,,,,,,..,,,..,,,,,,,,,,,,,,,,,..,,...,...,..,,,..,...,.,,,,,,,
#Y355IEWGWMINJFPGX25JVVTLFDFNZVRXTZS6CEZ67KMAQ3AMRJBKBLG4M6M4MVCOPID46XLAEIAAE
#\\\|2F4X43BPFJMJTKCHR7PSL45TTDSGW2GQKMTWMC4BHTRQPJXPQAZ \ / AMOS7 \ YOURUM ::
#\[7]KFHPV4ZOWNPIQT2LPI4NCP3T4MNS7XTFTVUWGIHIYNVJJX46PMDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
