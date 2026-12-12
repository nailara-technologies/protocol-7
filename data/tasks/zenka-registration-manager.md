# zenka registration manager : one step that writes a new zenka's disk state

a new zenka needs four places, all kept by hand so far [ 2026-12-11 the whisper zenka
missed each one in turn ] :

- cfg/zenki/cube/auth.zenki : `auth.setup.usr.<name> = :zenka:`
- cfg/zenki/cube/access.zenki : what it may call, and who may call it
- cfg/zenki/<name>/subroutines.load-early : `bin/dev/gen-sub-whitelist`
- the v7-zenki setup : read live through `v7-zenki.reload init`

## shape [ decided 2026-12-12 ]

- a local admin tool : `bin/admin/zenka-register` -- no network command. registration
  edits auth.zenki and access.zenki, the files that decide who may do what : as a
  zenka command, whoever reaches the command could grant itself access. locally it
  needs a shell and write access to the checkout, no more than editing by hand.
- the core logic in an AMOS7 module [ e.g. `AMOS7::Zenka::Registration` ] : the tool
  is a thin front end, and a future config-rewrite zenka imports the same module --
  the optimized infrastructure for the system's own config rewrites, its writes
  gated by signatures.
- signatures are the confirmation : the tool writes the repo files and never signs,
  never reloads. the change stays unsigned until the sign flow approves it.
- a network form, if ever wanted, takes signed requests only.
- output in project style [ the `:.` `::` framing of bin/p7-deps and the console
  tools, lowercase, [ ] annotations ].

## modes

- `check <name>` : read only. compares what the zenka declares [ its zenka.v7 command
  list, the commands it route-sends to, the subs it calls ] with the four places and
  names each gap.
- `register <name>` : writes the missing parts, shows the change of each file as a
  diff, then prints the next steps [ sign the files, `v7-zenki.reload init` ] -- it
  runs none of them.

## reuse

- reading the live state : `<zenka>.show-access [user]` [ src/base.cmd.show-access ],
  the cube side through the direct cube command `show-access <name>` -- `check` may
  compare with it when the cube runs, but works from the files alone.
- generating access lines : `<zenka>.permission-setup [name_pattern]`
  [ src/devmod.cmd.permission-setup ] -- its logic moves into the module or is
  called the way standalone scripts load p7 code.
- format : the ncfg round trip -- `base.parse_ncfg_code` reads, `base.format.ncfg`
  gives the exact line form. only the target keys change inside a file, comments
  and the signature footer stay.
- the whitelist : `bin/dev/gen-sub-whitelist`.
- auth and access are security relevant : never silent, never wider than declared,
  a grant to the user [ usr ] side only when named.

## later : development signatures [ owner idea 2026-12-12 ]

- alternate signature keys for temporary \ development signatures : the system
  detects and validates them, forwards the files signed so to the real admin, and
  loads the change only once the admin signature replaced the development one.
- restart : a config cannot just stay unloaded. what a host loads must trace back
  to an admin signature :
  - the admin-signed version a pending file replaces is kept beside it [ e.g. in
    the zenka data dir, addressed by its AMOS checksum ].
  - a development signature also names the checksum of its admin-signed base : at
    a restart the loader takes that authorized copy [ or rebuilds it from the
    stored diff in reverse ], loads it and lists the change as pending.
  - no reachable authorized base : nothing loads [ fail-closed, as with unsigned ].
  - the admin approval replaces the signature in place : the file becomes the new
    authorized base, the kept copy can go.
- the registration diffs serve both : what goes to the admin for approval is what
  a restart would reverse.

#\\\|6ZCJSI77MKYKBNBLWYBTZHKR7FEZYANL2UVSYUYHM6HVARDHHDF \ / AMOS7 \ YOURUM ::
#\[7]HSN4IVLFO6OS4CDJAJ7VVY2KWUUBLKTWEXCT4IU3NXTMY7REEWBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

#,,.,,...,.,.,...,,..,,.,,..,,..,,,.,,.,.,..,,..,,...,..,,...,...,,.,,,.,,.,.,
#6J26E6OKDSXWIAX7MGCUJ2H3A5GOOHFX5ZJCXCWLAZKKXS6RY3APOJBZIF3F3TLJLJBK2K5FGERP2
#\\\|XN3ZLAFNG76TWSK2F6PLM4N2IY2WDV5PONGQEBM2DGVKZYWINUF \ / AMOS7 \ YOURUM ::
#\[7]WZE4HNXDZW6LYIEI7H57HGOAMHXQCTLXDZEM4LYU5TSL2EEBYSAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
