---
name: format-code-exit-zero-on-warnings
description: bin/format-code -c exits 0 although it reports a warning, read its output and never only its exit code
metadata:
  type: feedback
---

`bin/format-code -c <file>` prints `::[ <warning> ] .: <file> ::` and still exits 0. the
signing gate stops at the same warning.

**Why:** 2026-12-20 a loop that looked only at the exit code called 71 files clean, the gate
then found a real precedence bug [ `= defined $x and .. ? a : b` ] and the request was lost.

**How to apply:** before a sign request run it over all changed files and print every line that
starts with `::[` [ except `cfg ok` and `syntax valid` ], an empty list is the pass. see [[use-format-code-not-perl-c]].

#,,..,,.,,...,...,..,,,,.,,,.,...,...,.,.,.,,,..,,...,...,..,,,,.,,.,,,..,...,
#5RBANZDLJDVH64PJSHIYFCVKZDMSNOWSNSQHA2HEC3GJEQ64ZOL5HJ3CYQ6N4DSN263NRFYBXBJUE
#\\\|GWVKIEZOYZFA7RHGB6TFGZSXHDNA5SGX7MCTFPMD4U42VM3ERHY \ / AMOS7 \ YOURUM ::
#\[7]35C5KN5OH6LU3I7FDEUZ2KL3MOOAKALY3A5OKVJRWAIB6TES2SCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
