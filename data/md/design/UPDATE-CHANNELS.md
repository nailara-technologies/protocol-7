# update channels [ draft, nothing built ]

a host asks "did anything change in this category" and gets a time back. ideas of the owner,
2026-12-17. signed keys work without it, channels make news travel faster.

## answer

    <changed> <confirmed> <signature>       base32 ntimes

changed newer than mine : fetch the details. for user snapshots that is every one since mine, not
only the newest : each is checked against the one before. confirmed is renewed every few minutes : an old
one proves nothing, a fresh one proves "nothing until then". decode before comparing.

## three ways, one format

discover in the lan, dns outside, cube links between connected hosts. no way is trusted, every
receiver checks the signature. nobody answers : warn, never lock out.

## labels

public category : bmw( category, epoch ). private : bmw( category, epoch, group secret ).
previous, current and next epoch are valid, as in EPOCH-CHECKSUM-EXCLUSION-ADDRESSING. private
answers are encrypted, signature inside. only labels expire, never a removal.

## group secret

fresh per epoch, sealed to each member's key, next one published early. start : one server
draws it. later : group with commit, then reveal, 5 of 7. removing a host = not sealing to it.

1. look up the server's epoch key, check its signature
2. DH( own key, epoch key ) + epoch = own label
3. fetch the sealed group secret there
4. ask the private channels

1 to 3 once per epoch, at a random moment.

## epoch keys

signed by host-root directly : host, epoch, purpose, ntime, checksum of the key before. one
check after a year off, not 13.

| lookup after a failure           | reaction                                   |
|----------------------------------|--------------------------------------------|
| newer key, signed                | go on, one log line, no error              |
| same key                         | another server, notice if it stays         |
| no answer                        | keep the cached one, longer pauses         |
| older key                        | ignore, another server                     |
| bad signature                    | never use, notice if it stays              |
| two signed with one predecessor  | alarm, stop using this server's channels   |

public keys are cached until their epoch is past. one lookup a day without a cause, at a random
time : a thief answering with the old key causes no failure. a server asks for its own newest
key before it signs a successor [ old backup put back ].

## order

1. answer format + labels as a pure library
2. public channel "source version" over dns, read only
3. private channels + epoch keys
4. user snapshots as the first private channel
5. group draw, then the search index on the same epochs, reindexed in waves

#,,.,,,..,.,,,,,,,.,.,,..,,.,,.,,,.,,,,..,.,,,..,,...,...,,.,,..,,..,,..,,...,
#KBSM2F3JAP4C6OFFETVM7RIMS2SLZVCT57CDSLWF6UBMFACVQMSSDWZH3SLSJ7S3LNEP2RC7URWWW
#\\\|4IQQ44IF73G7IY7SGYIPHN7FAI7D7XL47UAHINOE6KDF7OAPET3 \ / AMOS7 \ YOURUM ::
#\[7]Y35774H7LKYXZES5H44KVZGACI4AYRYESP6NF35TGUGNJVDD3ECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
