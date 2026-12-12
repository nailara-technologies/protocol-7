# format-code : warn on multi-word qw| .. | in the usual suspect contexts

`bin/format-code -c` already compiles with `use warnings` [ 2026-09-30,
data/tasks/completed/multi-word-qw-as-string.md ] : that catches the
SCALAR context cases [ useless constant ]. the hash \ argument cases
compile clean and fail live :

- 2026-12-12 : `'data' => qw| backfill armed |` [ odd number of elements ],
  `'args' => qw| acquire 0 idle |` [ the idle flag became a key, the
  embedding backfill never got a gpu lease ]

the trap appears when a single word grows into a sentence.

## the usual suspects [ from git history ]

warn [ never refuse, never rewrite ] when a qw| .. | with inner whitespace
stands directly :

1. after `=>` and is followed by `,` `}` or `)` -- a hash value
   [ 'data' \ 'args' \ 'error' \ 'reason' \ 'stop' \ 'desc' .. ]
2. as the first argument of sprintf \ join \ open \ file.which
   [ `sprintf qw| a %s |` , `join( qw| , |` , `open( $fh, qw| > :raw | )` ]
3. after `//` `||` `?` `:` -- a fallback or ternary branch
4. as the only argument of a log call [ base.logs \ base.log format ]

not flagged : `[ qw| a b | ]`, `( qw| a b | )` in foreach \ map \ grep \
push, `my @x = qw| .. |`, `use Module qw| .. |` -- real lists.
also warn on a `|` or `#` or `,` INSIDE a qw| | [ the delimiter \ comment \
comma family : qw| foo|bar |, qw| # |, qw| , | ].

## output

one line per hit in the -c report : file:line, the qw text, the suspect
context, 'a plain string ? [ ' .. ' ]'. a whole-src run lists current
hits once, fixed in one batch.

## rules

native style, lowercase comments, no json \ sha. do not commit or sign.

#,,,.,.,.,,,.,,..,..,,...,..,,,.,,,..,..,,.,.,..,,...,..,,...,,..,,..,,.,,.,.,
#AQQ4PVJXKKVAFMUAZBUPSOONCARRPHBZB4APFZANIVWLRIKALTUQRQ5FMOA77BDN53J5QOUQ3WCTK
#\\\|UXGIGYLKDSB24KL45EROH3J3H4O3GLJ2Z7QVQJR7UVRNNPR3CPS \ / AMOS7 \ YOURUM ::
#\[7]377EPNC37N46ZQSER6KB6BALSTKPAFITHAH2NITHNPLQF3YMY4BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
