# session seed chain : end to end message stream sessions

status 2026-12-31 : draft for review, nothing built. designed with Taeki.
no use for real messages before an independent review.

## purpose

a generic layer for long term encrypted sessions between participants that
know each other. it takes bytes in and gives bytes out, independent of the
transport. first user : chat channels with known participants.

the link encryption [ `LINK-ZENKI-AND-TRANSPORTS.md`, `AUTH-LINK-BINDING.md` ]
stays : it protects the way to the cube. this layer is readable by the
participants only, and each session continues the history of the last one.

## goals

- a stolen state does not open earlier segments
- a stolen state is worthless again after one fresh exchange the thief did
  not take part in
- both sides notice a missing end, a changed order, a changed byte
- one broken hash or one broken cipher alone opens nothing
- a restored backup never reuses a keystream

not covered : a compromised device while it is in use, who talks to whom and
when, groups [ later step ].

## state

per pair of participants : `chain id`, `step` [ 64 bit ], `H1` [ BMW-512 ],
`H2` [ BLAKE2b-512 ], both 64 bytes. role `a` is the side with the lower long
term public key, `b` the other one : no negotiation needed.

kept in locked memory while in use, encrypted at rest. never in logs, swap,
the workbench mirror or backups.

## the two parallel paths

BMW and BLAKE2b run side by side over the same input and never feed each
other. they meet only in the final xor.

```
in     = pack( 'Z* n/a* Q> N/a* N/a*', 'p7 seed-chain v1 step',
               chain_id, step, exchange, payload_sum )

H1'    = BMW(     H1 . in1 )      in1 with the BMW     payload sums
H2'    = BLAKE2b( H2 . in2 )      in2 with the BLAKE2b payload sums

key(L) = first 32 bytes of
         BMW( pack( 'Z*', L ) . H1' )  xor  BLAKE2b( pack( 'Z*', L ) . H2' )
```

- labels L : `p7 seed-chain v1 <a|b> <twofish|chacha>` for the keys of what
  that role sends, `p7 seed-chain v1 check` for the check value
- H1 \ H2 are never sent, shown or used as a key themselves
- fields have a fixed place and a length, so nothing can shift or cancel out

## encryption of a record

twofish in ctr mode inside, chacha20-poly1305 outside, as in
`AMOS7::N7FS::Seal` : the shared part moves to one module used by both.
independent keys per cipher, direction and segment. the nonce is a 64 bit
counter from 0 per key, a counter never wraps : the segment ends before.

a record holds type, length, highres ntime of the sender, payload, padding to
fixed packet sizes. records of a direction go into its two running payload
sums exactly as sent, the ntime from inside the record, never the arrival
time.

## exchange : two legs

every exchange is C25519 and ML-KEM-768 together, both shared secrets and the
transcript go into `exchange`. an attacker has to break both. role `a` sends
the ML-KEM public key [ 1184 bytes ], `b` answers with the ciphertext [ 1088 ].

ML-KEM comes from OpenSSL 3.5 or newer through a small inline C bridge. a peer
without it : refuse with a clear message, never leave the leg out silently.

## first meeting

optional, for people who meet in person [ mobile devices ]. the base is the
meeting handshake of 2026-12-07, `FLOW-HOME-MEDIA-AND-MEETING-NETWORK.md`
section 5 : both or nothing, commit to the own key and intent before seeing
the other's, and shares over separate channels [ radio, sound, screen to
camera, motion ], confirmed each and then combined. its result is the first
`exchange` of the chain.

- whoever overhears one channel holds one share, which opens nothing
- radio or a manual step starts the mode and carries the large parts. it
  proves nothing by itself
- optical shows whose screen it is, so it carries the key fingerprint too
- the mode is started by hand on both devices, lasts a short time, takes one
  peer, and both people confirm at the end
- C25519 and ML-KEM-768 run below all of it, never replaced by the shares

## opening : zenki talk first

1. each side sends its fresh part of the exchange, chain id, its last confirmed
   step, and the signature of its long term key over the whole transcript
   [ labels per role as in the link binding ]
2. a common confirmed step is chosen, `exchange` = both shared secrets + transcript,
   the chain moves one step
3. first encrypted records : 32 random bytes per side + the check value
4. both confirm, then the older state is deleted
5. only now user payload is accepted

there is no resume without a fresh exchange. no common step, or a check value
that does not match : stop, tell the user, and start a new chain only on
their decision.

## segments

a segment ends by number of records, bytes or time [ `base.interval.next` ].

1. one side sends `close` : its record count, byte count, its fresh
   part of the exchange, and sends no more data records
2. the other side finishes, answers with its own `close`
3. both move the chain one step with the new exchange, both payload sums
   [ order a, b ], counts, first and last ntime
4. the first record of the new segment carries the check value ; the old
   state is deleted when the check value of the peer has arrived

at most two states exist : the last confirmed one and the pending one. the
final `close` of a session is the same with the type `final`. without it both
sides know the end is missing.

## what the division by 13 sequence does here

shared rhythm : segment limits, padding choice, time slots. it is computable
by design, so no secrecy depends on it. exact form
`( $Z - $Z % 13 ) / 13`, see the session-seed-chain note.

## cost [ one core, laptop, 2026-12-31 ]

BMW 1197 MB/s, BLAKE2b 735, twofish ctr 192, chacha20-poly1305 322 :
calculated 95 MB/s with both ciphers and both hashes, about 11 us per 300
byte message.

## stored history

deleted keys do not open stored records later. each participant keeps an own
copy, encrypted with an own key [ p7-vault \ N7FS ]. how long is a user
choice.

## build order

1. core for two, without network. tests : fixed vectors, lost and repeated
   records, broken connection at each step of opening and closing, restored
   old state, crossing `close`
2. opening between two zenki, trial between two users
3. channels with two participants
4. groups : one sending chain per participant, handed out over the pairwise
   sessions, renewed when somebody leaves

## questions for the review

- the binding of ML-KEM ciphertext and public key into the transcript, and
  its place in the crossing `close` messages
- the xor combination of the two paths with shared secret input
- signatures prove to third parties who took part. wanted, or better
  deniable ?
- is the pause during `close` acceptable, or are two segments in parallel
  worth the extra states ?
- several devices of one user : a chain per device ?

#,,..,.,,,.,,,...,,,.,,..,.,.,.,,,,,.,.,,,,..,..,,...,...,..,,,..,.,,,.,.,.,,,
#4A7ZPU2K3HADM3Q4XAAVLRR6MVVQXMUYBDK74UA2BHYKZW6UZZ4IWL7IOHMC2ZFDIIFJIXRNAW4DO
#\\\|Y2DVABPWE46P32KG22VBOQUZ64GLOY7M6C7DPHUK6ZQJW44TBBS \ / AMOS7 \ YOURUM ::
#\[7]TZRRXA4SAON7YZQJQRLAONPEFWSQLBXG3KLM7ZQVLGDDRRCUJQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
