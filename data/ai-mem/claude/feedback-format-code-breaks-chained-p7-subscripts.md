---
name: format-code-breaks-chained-p7-subscripts
description: format-code -r [ the sign run's reformat ] splits `<zenka.x>{ a }{ b } //= {}` into lines and `// =` -- the check after it fails ; write `my $h = <zenka.x> //= {} ; $h->{...}` instead
metadata:
  type: feedback
---

2026-11-30 : kimi wrote `my $state = <invoke-web.render_slowdown>{ $i }{ $m }{ $w }{ $h } //= {};`.
it compiled, the tests passed, my own `format-code -c` said ok. the sign run reformats first
[ format-code -r ] : it broke the chain into one subscript per line and `//=` into `// =`, and its
floor-perl check then failed with a syntax error plus a cascade of 'Global symbol' errors.

**Why:** the reformat does not treat a `<...>` p7 path with subscripts chained onto it as one
expression.

**How to apply:** never chain subscripts directly onto `<zenka.path>` : take the hash first
[ `my $all = <zenka.path> //= {};` ] and index that, or one joined key. a sign abort with
'syntax error near // =' points here. say it in kimi prompts that write zenka state. relates to
[[use-format-code-not-perl-c]].

#,,,,,,.,,,.,,,.,,,..,,..,.,,,,..,..,,.,.,,.,,..,,...,...,.,.,,,,,,..,...,.,.,
#2CEMOMIVLTVGBBHPXJAHNISO3CX7VJNLRXMGRZEM6XDBXV2UMTO23ESDUAHEWWTL5GB6B3DXI7K4C
#\\\|J4ZD4OHDJ6EP3V67UDYWP3A6WAX2X2MZORI4X7MJ57NAHMXJX3R \ / AMOS7 \ YOURUM ::
#\[7]AD55FDHPAVOKZHOYVUDFLAOJ35LKBFOFZDKFJFXVGAJKI5FFBAAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
