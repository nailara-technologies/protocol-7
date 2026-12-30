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

**Context first [ Taeki 2026-12-30 ] :** test a candidate in the form it is used in -- the full marker \ chain \ path, not
the bare word. `:reason:` fails alone, `:reason:local:` passes ; direction matters [ `:local:reason:` fails ]. the oracle
was used this way originally : added context is what produced the long recursive true chains [ asc-enc section, outliers
~50 assertions in a chain ]. a bare-word fail is not a verdict on the chained form : FALSE here means "ambiguous, or too ambiguous for the referenced context" [ data/md/research/protocol7-comprehensive-research-feb2026.md, 1/13 ] -- an invitation to add context, not "wrong".

#,,,,,..,,,.,,,.,,.,.,..,,.,,,,.,,..,,.,.,,..,..,,...,...,.,,,,..,..,,,..,,.,,
#A6HS476YFL6HAPJ3DWYCY5ZDGRBXJ4HMOXUCBVFA4X22PMWVUT7N7K3AGTQPSWPRCBSDTMVBNTGGG
#\\\|RE2UVSOC6YDJ5FYT4F3ZU2FKEAMFPLC4IIK4AWBO2MCN34RZGN4 \ / AMOS7 \ YOURUM ::
#\[7]OLH7IR2FJBLJBKOQ6CQ4UQPXRDMV5VW7IGTTKAV2ZSRY5MVXSGDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

**The method, teachable [ Taeki 2026-12-30 : contextualization as the way to talk to oracles, models + humans alike ] :**
1 ask in context [ full chain, form of use ] - 2 FALSE = add context, change direction or framing - 3 look for groups
that pass together [ W: vs :W: ] - 4 asc-enc lines are hints, not proof - 5 close with a technical property [ unique,
works, no collision ]. example : workbench rollover `77777=00000` TRUE, hint `®1<` [ an R in a 0, back to start ].

#,,.,,,.,,,..,,,,,..,,,,,,.,.,...,,,,,,.,,.,.,..,,...,...,,.,,...,,..,,,.,,,,,
#GTEDSKEU4HXT4DGAKK3N67RRVQY6OOHPMTO27VOCG6RID3XXAQGHJ5RSBO6DIONIEH7W2YFVIYFT2
#\\\|RPWVIEYVJGJNSHHHQLDTM6SWZBEQWJUEFGWZI44S6IV6L2PEGS3 \ / AMOS7 \ YOURUM ::
#\[7]WSSXHPPCZCUW4SVUYHYDJZ6ICCSWI3VCDATTEFS3LOUWIFIOIMDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
