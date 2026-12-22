---
name: failing-zenka-fault-in-shared-layer
description: a zenka that fails in an unexplained way may not be at fault itself : check the shared layers [ io, event loop, buffers ] before deleting it -- the ssh zenka was deleted, the cause was IO::AIO file routines on sockets
metadata:
  type: feedback
---

the ssh zenka was once deleted because its dropping connections could not be explained. restored later with llm help,
the cause was elsewhere : IO::AIO routines meant for files were used on network sockets. it was not even the zenka's
own code [ owner 2026-12-22 ].

**Why:** the component that shows the symptom gets the blame. deleting it removes the witness, not the cause, and the
shared fault keeps hitting every other user of that layer.
**How to apply:** before removing or rewriting a failing zenka, rule out the shared layers first [ base.io \ file io,
event loop, socket modes, buffers -- see [[sync-helpers-need-blocking-cube-socket]] ]. prefer a guard in the shared
layer that names the misuse in the log [ e.g. a file-only call given a socket ] over a fix inside one zenka.
modularity makes a deleted zenka restorable, see [[priority-generic-reproducible]].

#,,,.,,..,,,,,...,..,,...,,.,,,,,,.,,,...,,,.,..,,...,...,...,.,.,.,.,,.,,,,.,
#KI76A6VC2RNBABPRHJPMOPTR7WJ2OGGUR7R7OGY7HMAUOTMVOALTOXC52WSIAAXDVD2IIM2KJ2S6G
#\\\|U4J6G3WTHBW5GB26PAHZ36SFCQI6ZDB5JMW7QZVRFCBBPQSWMZS \ / AMOS7 \ YOURUM ::
#\[7]7XQ6K3INEC6RSB76OFJ6KX4JJUZZN3DTTX7HB7ZWKTNFPISXQGBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
