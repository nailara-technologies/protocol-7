---
name: presence-modes-storage
description: idea set with Taeki 2027-01-01 : storage by latency layer, holders with a rhythm, hot route segments instead of hot copies, presence modes ; input for n7fs and the redundancy map
metadata:
  type: project
---

input for the n7fs designs, nothing built.

- [T] latency layers : a laptop that is connected at least every two days is valid cold storage, it only has to reappear periodically to count as recoverable
- a holder states its rhythm and is measured against it : all right, overdue, missing. on return it proves random pieces. a late holder causes no new copy at once
- [T] memory types mixed to compensate latency, each at its own redundancy level. calculated with 10 % independent loss : 3 full copies 1e-3 at 3.0 x space, one hot copy + 7 of 13 cold pieces about 1e-5 at 2.9 x
- [T] hot entries need not be copies : next route segments for discoverability, pointing into slower memory that existed there recently and should be back soon
- a segment holds the next hop, last proof, rhythm, expected return. requests can wait there. it ages out after several missed rhythms
- [T] presence modes, all valid : `held` whole copy, `part` piece, `known` route segment, each with its latency. the map shows them side by side and never adds them into one number : a route segment adds findability, no redundancy
- [T] checksum routing fits : same content, same address, one route entry for all copies, holders are equal, delivery checks itself
- [T] anonymous lookup : one character of the address per nested tunnel. a field at column n sees only its neighbours n-1 and n+1 and its depth, never what came before or follows, which protects the source
- [T] lambda route : the two keys joined, the peer one in reverse : `A . reverse( B )`. read from the other end it is `B . reverse( A )`, so both sides derive the same route without agreeing on it, each starts with its own key, they meet in the middle. this is the string level reading that `NESTED-CHECKSUM-HARMONIZATION-AND-ADDRESSING.md` 6a had ruled out, the derivation reading there may hold beside it
- open : how a field tells apart the many routes that share its position and neighbours [ short marks per column, length = ambiguity ] ; neighbouring columns never with one operator ; knowing a route does not let anybody take part in it, that needs the private key. what stays is watching : route keys from the session chain would hide that two known people use it
- [T] ring segments validate, each for its own end : the ring near the source checks the source key and drops spoofed or claimed ones, the ring near the recipient does the same for anybody claiming to be the recipient, before a payload arrives. whole-route validation only for a source that is disclosed on purpose
- [T] the announcing part of a stream [ category, timestamp, encrypted beginning ] arrives first. the key for the rest is released only after the recipient acknowledged timestamp and beginning with a correct signature
- proposal : the middle checks only the signature of the source ring, no identity. the release key is split over the recipient ring, 5 of 7 parts, so it works while the source is offline and no single node holds it
- [T] the middle is the home zenki ring : it may pass a route or not [ approval of the source ring, category, priority, load ], without knowing ends or content
- [T] do-not-disturb pauses the route in the middle, so nothing that would be dropped arrives at the physical interface. signed, always with an end time, exceptions stay open. inside the own hosts it stays a local presentation decision [ `CATEGORIZED-CHANNELS.md` 5.2 ]. blocking a contact = no longer appearing at their meeting point, no list needed
- [T] the recipient's zenki decide who gets which kind of answer, if any, within the rules of their user : from 'asleep until 9' for close contacts to nothing. never an invented excuse. to outsiders 'no such address' and 'does not want to' look and take the same. related : graded responses in `vision-httpd-adaptive-defense-and-honeypot-framework.md`
- [T] detail modes for location by context and intent, an agreement supersedes the usual privacy rules within its purpose, people, time and precision. two examples [ from an older talk, told again 2027-01-01, no earlier record found in the documents or local logs ] :
  - job interview : directions for the applicant only. close to the building the mode changes : the waiting interviewer is told 'almost there' when it gets late, and 'at the building', so they can come down for the greeting. events, never a position
  - friends meeting : both get location data and directions during the entire approach
- related : `SCENARIO-TRAIN-JOURNEY-ADAPTIVE-BUFFERING.md`, social dimension with opt-in by both. showing something is no permission to use it. nobody agrees for a third person
- mode names are working names

earlier and related, found later the same night : `FLOW-HOME-MEDIA-AND-MEETING-NETWORK.md` [ 2026-12-07 ], section 5 meeting handshake, section 6 routing as deduplication [ next step only, short checksum at the gate and longer with each step, asked \ have \ path per address ]

related : [[contribution-value-ideas]] [[data-order-redundancy-first]]

#,,,,,.,,,.,.,,,.,.,,,.,,,,,,,,.,,..,,.,.,.,.,..,,...,...,,,.,.,.,...,,,,,.,.,
#NBUCBLTMPKBTPDIVWT6YLIG3I3FH3NOJAE7OFV5OHT4SY2P66B5D2WYRJYITA2B5OZRNENL3A6CF6
#\\\|4TEUSTIADWVATAJHLV7NRSJ4RSC6PC63TMHJRRHASXKEOILPUQM \ / AMOS7 \ YOURUM ::
#\[7]ABJMBS5Y3RON7ST5SOCP3KQ5S3PAFTUU3AMPRSBR77WU376HFECA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
