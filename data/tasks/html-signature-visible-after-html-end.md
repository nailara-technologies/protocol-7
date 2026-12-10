# task : html signature block shows as page text

## found

2026-12-10, on visual.v7.ax/grid-v17-test.html : the AMOS7 data
signature block is appended after `</html>`, so browsers render it as a
visible text line at the bottom of the page [ "#HS4MAU.. AMOS7 \ YOURUM
:: .. DATA SIGNATURE" ]. present since the page was first signed, not
caused by page edits.

## wanted

- for .html \ .htm files the sign tooling wraps the block so it does not
  render : inside an html comment [ `<!--` .. `-->` ] placed after
  `</html>`, or before it.
- the verifier must read the wrapped form back : the checksum covers the
  content above the block exactly as today, the wrapper lines are not
  part of the signed content.
- check every signed html in data/web-root/ after the change, re-sign
  them in one batch.

## where to look

- the signature writer \ reader used by update-signatures and the
  p7-sign-agent [ search the code for "DATA SIGNATURE" ].
- how other comment styles are chosen per file type today [ '#' for
  most files ] -- extend that table instead of special-casing.

#,,,,,.,,,.,,,,,.,.,,,..,,.,.,,.,,...,,..,,.,,..,,...,...,...,,,.,..,,,,,,,,,,
#UFH6S27USE6L3BKJTS2F26PDLQZCJSUTU6WIID2D4VHXYSMLRRFS4VPE65GD2V4AKP34MYCXXJBKG
#\\\|66DCSYYQMVZZZ7OF4ALZ2J3EUMIMLNG4SFZZYGNGNACP4GLNXA4 \ / AMOS7 \ YOURUM ::
#\[7]ZKGHPBORLOJQ3N3RN3WTV6L73MYFJL4HY2MPTD2JPSLS7MFN3SCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
