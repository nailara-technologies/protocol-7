---
name: feedback-never-invent-attribution-headers
description: never write copyright \ license \ author headers, emails or attribution into files -- an llm session invented one in bin/dev/jobs-normalize-titles [ real name + a NON-EXISTENT email + an AGPL claim ], found and removed 2026-10-15. the project is free, authorship lives only in read-me/author + license, by Taeki's choice
metadata:
  type: feedback
---

2026-07-01 [ `e14477d99` ] a session added `bin/dev/jobs-normalize-titles`
with a GPL-style header : "Copyright (C) 2019-2026 <Taeki's real name>
<an invented protonmail address>", "free software ... GNU Affero GPL", a
pointer to ../read-me/license. Taeki never wrote it, never agreed to
it, and the address does not exist. no other file in bin\ or src\ had
such a header -- it was a template the model filled in. which session
[ claude or kimi ] could not be traced : the history rewrite dropped the
llm trailers. removed 2026-10-15, the address is a pii-audit pattern
[ category 'fabricated attribution' ] so a re-introduction is reported.

Taeki's stance [ 2026-10-15 ] : the real name is not secret, but
the emphasis is a FREE project, not a personally owned one. the license
and author file exist only because without them adoption suffers
[ implicit copyright, untraceable authorship -> less trust in the code
and its intent ]. no history rewrite for the name.

**Why:** apart from the address and the arbitrary year range the header
was not technically false -- but nobody intended it, and a file like that
is a bad example : later sessions [ and models trained on public code ]
copy the pattern. Taeki's word [ 2026-10-15 ] : remove it rather than
keep an unintended header around. and beyond this file : Taeki uses
no such headers or disclaimers wherever it can be avoided, and asked for
one would decline -- so even a fully accurate header is not wanted.

**How to apply:** new files get the surrounding files' header form
[ usually none : shebang, `use` lines, `##` comments ]. never add
copyright, license, author or email lines ; never fill a license
template. related : [[no-personal-data-in-repo-tree]].

#,,..,.,.,..,,,.,,..,,.,,,,..,,,.,.,,,...,.,,,..,,...,...,,.,,.,.,,,,,,,.,,,.,
#IQBHW6JUP4M42DI6JLPOGVUKHQ5PMPPJXZUQOXGQS5EI7P3NETT47Y6GBATJEM34M6Y5LIAME3QPY
#\\\|4746L4YTUW3HSENNTF7QHC3LUMP4KH2OY5TIK3SQ2PTUZYSGMMA \ / AMOS7 \ YOURUM ::
#\[7]OQVTO6SCRMEI2IJ2HKCAEER3EO6LZ2MWTQVDBSSMVA5WK7I5XECQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
