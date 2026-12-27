---
name: atom-retirement-plan
description: Taeki 2026-12-11 : atom [ lowram, ~350 MB used by 5 zenki, "critical" pressure is its normal ] is being retired : vhosts to zulum \ yourum, postfix -> SMTPD zenka on more than one host, backup, terminate, then two hosts like delta
metadata:
  type: project
---

stated 2026-12-11 :
- atom runs the remote-server-lowram profile : cube events httpd httpsd p7-log,
  ~354 MiB used is normal. memory pressure "critical" there is expected, not a
  fault -- fine as long as a shell login with mutt \ neomutt does not tip it over.
- plan : move off atom step by step
  1. vhost mappings to zulum and yourum [ e.g. ]
  2. the postfix set-up migrated to the SMTPD zenka, on more than one host this time
  3. everything moved off and backed up -> atom terminated
  4. then two more hosts like delta [ ~2 GB ] -- still cheaper per month
- until then : no new zenki on atom, prefer zulum \ yourum \ delta for new services.

**How to apply:** do not chase atom's memory pressure ; place new work elsewhere ;
when the migration comes up, start with the vhost list. related :
[[remote-root-ssh-restart-authorized]].

2026-12-13 : its transport profile left the repo [ copy in the private notes ].

#,,.,,,.,,...,.,.,...,,,.,,..,.,.,.,,,..,,,,,,..,,...,...,.,,,,,,,.,,,,.,,.,,,
#Q5C7AVGQGSDUAOT5FW3ZBNRP5Q24D734V6JYBC73RQRZTNHBWUHDBU2A7ZKWGYXGR4HY7ZP4DK2WG
#\\\|OEBOQUAOVC7LKF6GPXU2JOKONBMAMUPUXMBRDUAFA4FMQ4MJTTG \ / AMOS7 \ YOURUM ::
#\[7]NHRCSNBIXA35WT3UCCSCYN34BLKKIIUMOLOY2ENCDTPCDKTMWQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
