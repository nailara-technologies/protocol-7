---
name: names-pass-is-true-harmony
description: proposed names [ hosts, vgs, labels ] should pass bin/is-true and bin/harmony [ rc 0 ] -- check candidates before offering
metadata:
  type: feedback
---

the owner checks new names with `bin/is-true <name>` and `bin/harmony <name>` [ rc 0 = TRUE, 202 = FALSE ]. 2026-12-19 : my vg name `tachyon_ms` failed both, `tachyon_sys` passed and was chosen.

**Why:** names follow the harmonic truth assertion of the project [ AMOS7::Assert::Truth ].

**How to apply:** before proposing a host \ vg \ volume \ label name, loop the candidates through both tools and offer only the ones passing both, meaning first [ what it is, not a number ].

#,,,.,..,,,,.,..,,.,.,,..,,,,,,,.,..,,,,,,,.,,..,,...,...,.,,,.,.,.,.,...,.,.,
#KO22LIODKS2RDCTLNXIGPMQWHR2YAR7BMRWO3COPG354DG4IUZFDVBH4EYYUS43SOSNPEJJMNQX4O
#\\\|RVGRP263VG4YLBN5YOM5UXLOPDNPUU6MNX6WVX7ARNJGT7IHUCU \ / AMOS7 \ YOURUM ::
#\[7]KQXVMVXD5SLYL6VLURSBE5IFA7TEZBKPI4HNU6I7MCKQFYF372AI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
