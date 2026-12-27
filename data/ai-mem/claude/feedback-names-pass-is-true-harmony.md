---
name: names-pass-is-true-harmony
description: proposed names [ hosts, vgs, labels ] should pass bin/is-true and bin/harmony [ rc 0 ] -- check candidates before offering
metadata:
  type: feedback
---

Taeki checks new names with `bin/is-true <name>` and `bin/harmony <name>` [ rc 0 = TRUE, 202 = FALSE ]. 2026-12-19 : my vg name `tachyon_ms` failed both, `tachyon_sys` passed and was chosen.

**Why:** names follow the harmonic truth assertion of the project [ AMOS7::Assert::Truth ].

**How to apply:** before proposing a host \ vg \ volume \ label name, loop the candidates through both tools and offer only the ones passing both, meaning first [ what it is, not a number ].

#,,.,,,.,,.,,,.,.,..,,...,,,.,,,.,,,.,,,.,.,.,..,,...,...,,..,.,,,...,.,.,.,.,
#F3CUFR4UH4WKIS4VTHUHS2SXI5OJBTLKGK4D5D4M77TCS2JWFK56WS3M6UAQB5EQP6MHEZZ5DUD6G
#\\\|PHWAIBUTMVOGOPJFQCRYEL6ARLA6P3TKXIRSZX67FLMECZFVALF \ / AMOS7 \ YOURUM ::
#\[7]OZ4IFKKHT7ZFLRY3GR7MCVMPX4RH7DM74JCEDB2IYDUXI2LKP4DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
