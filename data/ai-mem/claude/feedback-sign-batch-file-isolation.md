---
name: sign-batch-file-isolation
description: a file waiting in a signed-but-uncommitted batch must not be handed to a running dispatch -- the run edits it and the commit fails signature validation
metadata:
  type: feedback
---

2026-12-23 : the alias fix was signed, then an opus run [ cube login kind ] edited src/base.alias.setup_source_zenka and its test before the commit -> "signature validation failed", the signed versions were gone, re-sign needed after the run.

**Why:** signatures bind content ; any edit between sign and commit breaks them, and the run's work then has to join the batch.
**How to apply:** before dispatching, compare the brief's file list with the pending batch \ staged files ; hold the run until the commit, or leave those files out of its brief. same for cfg files a run may change via zenka-register [ access.zenki ]. see [[park-unsigned-work-in-branches]].

#,,,.,,..,.,,,.,.,,.,,.,.,,..,,,,,,,,,..,,.,,,..,,...,...,.,,,,,,,..,,,,,,...,
#3PPIRTLQYHQDEWIBRUEGPQ52VKWX7R6LL2OQ4AVBSC5GAWCTIWMOJVS7I4RLQMNEFE4PRW77X5HEY
#\\\|NKLYM3KQZEL6PBQXO6A3QY6622OY6HQSBRWRHTCUIG2PQVFGH3N \ / AMOS7 \ YOURUM ::
#\[7]YV4OI23SS2PORP5JVNMVVYVHGZMTQ52NGRJ2SV6CUKF7H3P2NGCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
