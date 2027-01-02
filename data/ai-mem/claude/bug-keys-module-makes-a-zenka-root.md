---
name: keys-module-makes-a-zenka-root
description: never load the 'keys' module in a zenka started by v7-zenki, its init sets the zenka user to root, and check `ps` for the user of every newly started zenka
metadata:
  type: feedback
---

`keys.init_code` takes `system.amos-zenka-user` from `$ENV{USER}`. below v7-zenki that is
root, and `root.drop_privs:<system.amos-zenka-user>` then "drops" to root. authorization ran
as root that way for half an hour on three hosts, 2027-01-02. HOST-SETUP.md warned about it.

- shared key helpers live in `keystore.*` [ owner_dir, role_link, trash ], it has no init
- `base.root.drop_privs` refuses root since then, the zenka ends with a level 0 line

**Why:** the unit tests were green and the zenka answered, nothing showed it.
**How to apply:** after the first start of any zenka look at
`ps -eo user:14,args | grep <zenka>`. only v7-zenki is root.

#,,,.,,..,,.,,,,,,,..,.,.,,.,,,,,,,.,,..,,...,..,,...,...,...,..,,,.,,,,,,..,,
#7MGA77XO5N5UV34R647Q6UQ3ZGFVTDW4OP3VVDVGT2KEN2VOHU5RJXXCJ3Z7SKCZD4UTTJ4EU3DLE
#\\\|5AI3UHNREIS5PXTEICDZVQUBFAM5CI7VINPEYBV6XJYYVFAL4ES \ / AMOS7 \ YOURUM ::
#\[7]Q24NPTZS52QFBZAEATGIUEZOTW3SIKAHXKHQUCYHJUDIP7IU2YBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
