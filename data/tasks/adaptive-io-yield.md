# adaptive io yield : background readers \ writers give way on their own

owner idea 2026-11-29. a background reader [ bmw-manifest over 70 GiB, backups,
n7fs scrubs ] paces itself near the sustained device rate and yields to any
competing process WITHOUT knowing about it -- the signal does that.

## the signal [ the key point ]

own throughput alone cannot see a competitor : under contention our share
drops, it never reads 'above 98 %'. two signals that do see others :

1. latency [ universal, every fs incl. 9p \ drvfs \ network ] : time per chunk
   against a quiet baseline [ a slow-decaying minimum ]. rising latency at
   the same chunk size = a queue = somebody else. LEDBAT-like : hold latency
   near baseline x target [ e.g. 1.25 ].
2. device stats [ local block devices ] : /proc/diskstats [ sectors read \
   written, io_ticks = busy ms ] minus our own /proc/self/io [ read_bytes \
   write_bytes ] = the others' load, directly. hold device busy below the
   target [ 97 % of the measured sustained ] and yield what others take.
   path -> device : stat dev major:minor -> /sys/dev/block/M:m [ partition ->
   parent disk ]. no block device [ 9p, nfs, fuse ] : latency only.

## control

- short sampling window [ 1-3 s ], sustained rate = a long running max with
  slow decay [ learned, never configured ]
- back off fast [ multiplicative ], recover slowly [ additive ] -- no
  oscillation. delay is the main knob, chunk size second [ 64 KiB .. 8 MiB :
  tiny chunks cost efficiency, more on 9p ]
- delays are an inner control loop, NOT timers : base.interval.next does not
  apply [ say so in the module ], but no round literal constants either
- posix_fadvise DONTNEED after each chunk [ optional, default on for pure
  background scans ] : a 70 GiB scan must not evict the others' page cache ;
  only real device reads count in the rate [ a cache hit is not disk speed ]
- ionice -c3 does not help here : mq-deadline \ none ignore idle priority

## shape

- core : data/lib-path/pm/AMOS7/IO/Yield.pm, plain object, no zenka deps :
  new( target => 0.97, mode => read|write, path => <for the device> ),
  ->read( $fh, \$buf ) [ returns bytes, sleeps as needed ], ->done( $bytes,
  $seconds ) for callers doing their own io, ->state [ rate, baseline,
  latency, chunk, delay, yielding yes \ no ], ->pause \ ->resume
- zenki : base.io.yield.* thin wrapper later [ non-blocking : the delay
  becomes an event timer, not a sleep ]
- bin/bmw-manifest : on by default, -no-yield switches it off, -v prints
  the state line every few seconds

## status

- 2026-11-29 : dispatched to kimi [ core module + bmw-manifest option + test ]
- 2026-11-29 : review round : one object per run, contention from the others
  only [ a lone scan never yields ], whole disk \ partition via /sys, baseline
  = low quartile of a rolling window after 8 samples, reads below half the
  minimum chunk give no latency sample. 29 tests pass, manifests identical
  with and without yield
- open : a live run under real contention [ watch -v while invoke renders ],
  the zenka wrapper base.io.yield.* [ event timer instead of sleep ]

#,,,,,,,.,.,,,..,,.,,,,..,..,,.,.,,.,,.,.,,,.,..,,...,...,...,..,,,.,,.,,,,,.,
#DTPQDVP3PJSTQ2TIHU4C54KIPGJ5HX53DBIRNJCT2GQ2G2ESRCPQHTMCSZOWKWFATOGCN3LTDRP5M
#\\\|RFOCZESOXOHGFCE44RUDM6UMJBE4RZKJY5VMMQ5UD7EDJKYTF57 \ / AMOS7 \ YOURUM ::
#\[7]VXLI47XSVJWJ34XZDDFMMYCNM4ILQCWC6WWNQYUKV253T2DWEIBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
