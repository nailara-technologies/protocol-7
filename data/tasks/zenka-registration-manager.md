# zenka registration manager : one step that writes a new zenka's disk state

a new zenka needs four places, all kept by hand so far [ 2026-12-11 the whisper zenka
missed each one in turn ] :

- cfg/zenki/cube/auth.zenki : `auth.setup.usr.<name> = :zenka:`
- cfg/zenki/cube/access.zenki : what it may call, and who may call it
- cfg/zenki/<name>/subroutines.load-early : `bin/dev/gen-sub-whitelist`
- the v7-zenki setup : read live through `v7-zenki.reload init`

## the tool

- `v7-zenki.register <name>` [ or a bin/dev tool ] : reads what the zenka declares
  [ its zenka.v7 command list, the commands it route-sends to ], shows the planned
  change of each file, writes after confirmation, reloads cube config and
  v7-zenki init, reports what changed.
- `check <name>` : the same comparison without writing -- finds the gaps of an
  existing zenka.
- reading the live state : `<zenka>.show-access [user]` [ src/base.cmd.show-access ]
  already prints a zenka's resolved access set-up -- `check` compares that with the
  declared commands, the cube side through the direct cube command `show-access <name>`.
- writing the access part : `<zenka>.permission-setup [name_pattern]`
  [ src/devmod.cmd.permission-setup ] already returns a formatted access config
  section -- the generator for the lines `register` writes.
- format : existing round trip -- `base.parse_ncfg_code` reads, `base.format.ncfg`
  gives the exact line form. only the target keys change inside a file, comments
  and the signature footer stay, the file is re-signed through the sign flow.
- auth and access are security relevant : never silent, never wider than declared,
  a grant to the user [ usr ] side only when named.

#,,,,,,.,,,..,.,.,,,.,...,,..,,.,,,.,,,..,,.,,..,,...,...,...,,,,,,,.,.,.,...,
#QFKFLMZGQ2ULKBZFLZGORDCRH7MGSOCRJOKRZY5V64CS3J6GI6YVJODZEFKJHEUBCA5BR6SLNVR4S
#\\\|6ZCJSI77MKYKBNBLWYBTZHKR7FEZYANL2UVSYUYHM6HVARDHHDF \ / AMOS7 \ YOURUM ::
#\[7]HSN4IVLFO6OS4CDJAJ7VVY2KWUUBLKTWEXCT4IU3NXTMY7REEWBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
