---
name: fork-after-threads-atexit-hang
description: a forked zenka child of a parent whose libraries started threads [ onnxruntime, cv2 ] hangs in exit() forever : set <system.exit.skip_atexit> [ 684939f85b ]
metadata:
  type: feedback
---

opencv batch children never exited [ 2026-12-02 ] : gdb showed exit() -> onnxruntime atexit
-> std::thread::join() on pool threads that existed only in the parent before the fork.
every child orphaned at 190-430 MB, Sl state, reparented to init.

**Why:** fork copies only the calling thread ; atexit handlers of threaded libraries join
threads that are not there.

**How to apply:** a fork child of a zenka that already ran threaded native code sets
`<system.exit.skip_atexit> = TRUE` [ base.exit then POSIX::_exit after a flush ] and the
parent calls `base.zenki.report_child_pid` [ + its 3 load-early subs ]. orphans need
`kill -KILL` [ TERM runs the zenka handler -> exit -> same hang ]. diagnose with root gdb
`bt` of thread 1 [ the zenka user owns the process ]. better still : load the library only
in the child [ vision-batch pattern ]. see [[busy-zenka-gdb-curcop-and-event-faults]]

#,,,.,,.,,...,.,.,,,.,,,.,,,.,...,.,,,,,.,.,,,..,,...,..,,,.,,.,.,,.,,.,.,...,
#N5OHIGZONJMJY6I5GBSO2LLSQ66WR7YCTH67NMLLVLQYZ6FD7VTKSGHYSNGFCV44JIPAOOQXIRDWM
#\\\|UJQ7JRQRP5DOSWVWBXEBIVMHR7PKDBEK4NOKB6OUEV5QN3TKQKW \ / AMOS7 \ YOURUM ::
#\[7]GH2T67STHZIFPUUJORZLP7NLV2QT3JS34HDQVGRPMWMLJYEOREBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
