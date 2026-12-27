---
name: deps-markers-stay-unsigned
description: cfg/zenki/*/deps marker files stay empty, never signed ; a version-bump-only p7_sign run uses cfg/protocol-7.src-ver as its path ; base pushes to remote hub, not origin
metadata:
  type: feedback
---

cfg/zenki/*/deps/** marker files are empty [ a few carry plain content : route lists, Email::MIME ]. never hand them to p7_sign : it adds a signature block. 2026-12-12 : 26 signed markers found [ mostly c3b1f567e4 ], emptied, amended into 1469e1d7bd.

**Why:** markers are presence flags written by the zenki, a signature is noise in them.

**How to apply:** for a commit with only unsigned files, run p7_sign with paths `cfg/protocol-7.src-ver` + version true. single-subroutine entries in deps/src-used [ white-list not yet updated ] are deleted, namespaces committed. the push remote is `hub` [ plus the ext-bundle Taeki updates ] -- there is no `origin`. see [[amend-env-and-unsigned-files-staging]].

#,,,.,.,,,,,.,.,,,..,,,.,,.,,,,..,,,,,...,,,,,..,,...,...,,.,,...,,,.,,,,,,.,,
#E2ADL5LZSAVP347I6R5DZNVFDX5TV5TMNEXMQEUYPX226FSMNOWUIQG4BKBGVDOJKWKIWO66AFZUS
#\\\|PEW2OVA3D2YS3HHTHMK2FGVHTM6YGO45XKU44B7T5CMO4WDRKEW \ / AMOS7 \ YOURUM ::
#\[7]IXCTQRIYKJQL5GDU3OY6MQWUPAA47IDDC44FKXCGE5BMKYOGLKDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
