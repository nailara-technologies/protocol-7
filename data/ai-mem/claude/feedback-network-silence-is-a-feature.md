---
name: network-silence-is-a-feature
description: network \ discovery code : knowing when to stay silent [ no probe, no announce, no fallback try ] matters as much as connecting from scratch
metadata:
  type: feedback
---

Taeki 2026-11-23, agreeing that RENEW does not re-probe and `blocked` networks are never
probed : "when to stay silent is equally important to knowing how to get something connected
from scratch".

**Why:** every probe, announce or fallback attempt leaks presence and costs traffic ; on foreign
networks [ roaming, [[net-zenka]] roles external \ unknown ] silence is the safe default.

**How to apply:** for net \ nameserv \ discover \ power work, every new outbound action names its
trigger and its quiet cases [ which events do NOT cause it, which roles \ policies exclude it ] ;
quiet can also mean MOVED ON [ Taeki ] : once two hosts handshake into an authenticated
protocol-7 session, the awareness lives inside that session -- no more broadcast \ probe
between them ; when the session ends, they fall back to the regular discovery path until they
handshake back in. try only what was observed before, never sweep all interfaces ; repeats ride base.interval.next.

#,,.,,,.,,.,,,,.,,...,.,,,.,,,..,,,..,..,,.,,,..,,...,...,.,.,,.,,,.,,,,,,,,.,
#5R7MAKE55R6REKD5PUZDDH2HGR3S4J2GQ6WZABGVIWWZ2BJFP2GQFNRLXBUDKFI4PUAABXS2ZKUPI
#\\\|SE7ZHGOIBQFSONAZ6CSHPM4LWOCGFOSSOJ2DYG5TQU5733BNLYC \ / AMOS7 \ YOURUM ::
#\[7]LYMIF6CGTHGY6IGMS4WA2PWHUNXIHF5V32ZF4CS2C4XOJ52WDACY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
