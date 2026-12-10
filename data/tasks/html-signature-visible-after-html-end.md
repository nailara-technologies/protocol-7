# task : html signature block shows as page text [ outside httpd only ]

## found

2026-12-10, on visual.v7.ax/grid-v17-test.html : the AMOS7 data
signature block after `</html>` rendered as a visible text line at the
bottom of the page. httpd \ httpsd verify the signature and strip the
block before serving [ src/httpd.serve_static, httpd.signature_policy,
html css js tmpl ], and refuse an invalid one with 403 -- so the line
only shows when the page is not served through that path [ opened as a
file, another server, signature mode off ]. not a serving bug.

## option, low priority

- wrapping the block does not work : the signature must stay the end of
  the file, a closing marker after it would hide where it ends.
- prefixing works : one line `<!--` before the block and nothing after.
  the html parser treats an unterminated comment at end of file as a
  comment [ a parse error "eof-in-comment", but nothing renders ]. the
  same idea as a markdown fence opened before the block.
- cost stays local : the httpd strip recognizes the prefix line and
  removes it together with the block, so served pages are valid html.
  only a file opened directly carries the harmless parse error -- and
  there the block no longer shows.

## where to look

- the signature writer \ reader used by update-signatures and the
  p7-sign-agent [ search the code for "DATA SIGNATURE" ] : the prefix
  line must be ignored by the verifier and removed by the httpd strip.

#,,,.,..,,,..,,.,,..,,,..,.,.,,..,,,,,.,,,...,..,,...,...,,.,,...,.,,,.,.,.,,,
#IGTT4LHP6KRXEAVK2DR4MG4PN44QSEUEXLIGNA2TBJUL3IZI46GBL4MZMTQJYXSCDKPSMHD5KKVIG
#\\\|TMKAAFPGBUCPCRVUHELCXIX54EDFG3KIZ6E6LBMCC5HT3HCSNVJ \ / AMOS7 \ YOURUM ::
#\[7]DA5G6RSV2QYVCHDFWOLWMRBXDSPR6NSGJZXH56OWDGKVXIHIWECY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
