# auth-keypair : several keys per user

owner approved 2026-12-23. a user may log in with any of several public keys,
e.g. the laptop key and the key of the host it sits on.

## file names

in each registry `authorized/<zenka>/` [ `~/.n/remote-keys/authorized/<zenka>/`
of the key user, and `<host config>/auth/remote-keys/authorized/<zenka>/` ] :

- `<user>.public` : the key of `<user>` [ label '' , 'main' in logs ]
- `<user>.<label>.public` : one more key of `<user>`, label `[a-z0-9-]{1,32}`

the split : a user name never holds a `.` [ `regex.base` `usr_str` :
`(unix-)?[0-9A-Za-z][0-9A-Za-z_-]{0,31}` ], so the first `.` ends the user
name. a file name maps to exactly one user, a label exists only inside its
user. any other `*.public` name [ upper case or `_` in the label, empty or
longer label, a second `.` ] is skipped with a warning, never guessed.

the same label in both registries : the host registry wins, as it already
did for `<user>.public`.

note : a dotted file like `taeki.old.public` was dead before [ no login
name can hold a `.` ] and is a live key of `taeki` now. check the
registries for such names before deploying.

## what follows per key

- login : `plugin.auth.auth-keypair` tries each key of the claimed user, the
  identity check against the claimed name stays exact. the success line
  names the label and the first 13 chars of the key id [ bmw 384 b32, as
  `trust.key_id` ], never key material. the client sees no label.
- tofu [ tcp ] : a labelled key has its own pin `incoming/<user>.<label>.public`
  [ host restricted `<user>.<label>.<host>_<port>.public` ] and its own link
  `authorized/<zenka>/<user>.<label>.public` -> the pin. another key's link
  never authorizes it.
- key succession : the store hangs on the pin [ `<base>/<zenka>/<user>/<pin>/` ],
  so each key has its own chain. `cube.cmd.key-succession` checks the pin of
  the session is still one of the user's keys.
- revocation : remove that one file, the watches re-read, the other keys stay.
- cleanup of incoming pins keeps a pin whose own `<user>.<label>.public` link
  exists [ and, as before, any pin of a user whose `<user>.public` is linked ].
- `authorization.key_mapping` refuses a requested user with a `.` : a mapped
  `alice.x` would otherwise be a key of `alice`.
- a waiting labelled key is announced by its own name [ notice text + tofu
  log : `key 'alice.laptop' awaiting authorization [ p7-keys authorize
  cube:alice.laptop ]` ].

## admin console

the console names a key as `<user>.<label>` wherever it takes a user name :

- `p7-keys authorize cube:alice.laptop` links `authorized/cube/alice.laptop.public`
  to `incoming/alice.laptop.public`. `authorize cube:alice` falls back only to
  host restricted pins [ `alice.<host>_<port>.public` ], never to a labelled pin.
- `p7-keys succession cube:alice.laptop [..]` and `p7-keys re-pin
  cube:alice.laptop <key>` : the file of that key, the succession store of the
  bare user `alice` with that pin [ where the login looks ].
- `p7-keys add-incoming` accepts `.` in names : `alice.x` there is a key of
  `alice` [ admin only ].
- `p7-keys incoming` lists `alice.laptop` as its own entry with its own
  authorization state.

## table

`$keys{'authorized-remote'}{<user>}` = `{ public public_b32 label fingerprint
loaded_at keys => { <label> => { same fields } } }` -- the top level is the
first key by label [ '' first ] for readers of one key.

tests : `bin/test-scripts/test-auth-keypair-multi-key.pl`

#,,,,,.,,,.,.,.,.,,,.,,.,,..,,,.,,,,.,..,,.,.,..,,...,...,..,,,,.,.,,,,.,,,..,
#G2Y6KEX52QW3TQPOFUR3SLHIDUBYOQ6VVYR6CEQKFMCHHYDTXNVCTPCRTZPXYCVQSWFEEWHDLNNZ6
#\\\|FDRT2MUL3BQIMOGSUN5EQYTVVXNHQVSOQZCI3R5O7AO3UEWV2YC \ / AMOS7 \ YOURUM ::
#\[7]ASWHILZVHPSATRP4YSP2CAU5PLXSOIKG4HNJXJKZAS7GDLPBOICA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
