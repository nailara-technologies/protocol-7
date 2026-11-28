# system : memory guard -- choose the cause, not the largest

status : TODO 2026-11-28 -- owner agreed ; for a kimi run after the n7fs \ safe
queue runs.

## what happened [ 2026-11-28 ]

a test perl [ n7fs batch-memory reproduction, ~300 x 16 MiB ] grew to GBs in
seconds while invoke.ai rendered. system.process.handler.collect_table
[ mem.autokill ] sorts by pctmem and kills the LARGEST : invokeai-web
[ 60 %, an active render holding the gpu lease ] ; the cause [ perl, 13 % ]
only in a later round. the kill line for the gone pid was logged four times
[ autokill asks v7-zenki for the pid's instance asynchronously ; each
accelerated poll picks the same pid again meanwhile ].

## change

- victim choice : the fastest grower over the last polls [ rss delta per
  second, kept per pid in the poll state ], then size ; recently started
  processes count as growers
- protect : a process whose zenka holds the gpu lease \ an active render
  [ invoke-web, models ] -- chosen only when nothing else frees enough
- managed children [ invokeai-web under invoke-web ] : ask the owning zenka
  first [ it can pause its queue, cancel the item ] before any kill
- 'process not managed by v7 zenka' for invokeai-web : invoke-web DOES
  report its child [ invoke-web.cmd.start, base.zenki.report_child_pid ] and
  re-reports \ claims an ADOPTED one [ invoke-web.init_code, after a zenka
  restart -- 2026-11-28 the heartbeat restarted invoke-web mid-render ].
  but v7-zenki.zenka.cmd.pid-instance matches only via
  v7-zenki.sub-process.get_children, whose ppid walk needs ppid == the
  zenka's pid : an adopted orphan has ppid 1 -> no match -> raw kill instead
  of v7-zenki.restart. fix in pid-instance [ NOT in get_children : it is a
  trust boundary for its other callers, read
  data/ai-mem/claude/feedback-security-fix-verify-both-code-paths-not-just-symptom.md ] :
  also match a claimed kept child by pid + recorded process start time
  [ the keep_children identity anchor ]. verify : restart invoke-web while
  invoke.ai runs, then `p7c v7-zenki.pid-instance <invokeai pid>` names
  invoke-web's instance
- a pending kill per pid : skipped while pending, dropped when the pid is
  gone ; one log line per kill, the next poll moves on to another candidate
  if pressure stays
- the log line says why this one [ grower \ largest \ last resort ]

## invoke-web after an unplanned end [ part 3 ]

- today : invoke-web.handler.check_health logs 'disappeared', sets
  crashed, removes the pid file -- no restart ; the gpu lease stays held
  [ renewed with no backend : coding waited ]. the re-queue of the
  interrupted item ALREADY works at the next start
  [ invoke-web.handler.startup_pause_reply -> invoke-web.recover.requeue ]
- change : a quick restart keeps the lease [ a few minutes at most ] ; a
  deferred one [ memory pressure, backoff after failures, giving up ]
  releases it and asks again when ready [ priority invoke-web : back in
  ~1 min ]. never renew without a backend past that limit. restart only
  when safe [ coding.safe-check host ], delays from base.interval.next,
  at most ~3 tries an hour, then stop and notify. one notice : killed at
  <time> [ reason ], restarted, item re-queued -- or gave up

## rules for the implementer

no sha, no json internally ; lowercase comments with [ ] brackets ; perl
floor 5.32 ; timers via base.interval.next ; keep the escalation path in
system.process.handler.pid-instance_response ; tests stub %code like the
existing test-*.pl ; NO test may allocate more than ~512 MB [ ulimit -v ] ;
no commit, no sign, no reload ; never touch files you did not change.

#,,,.,...,,..,,.,,.,.,.,,,...,.,,,,..,,..,..,,..,,...,..,,.,.,..,,.,.,,,,,..,,
#RYXEQD4VJ6XF73XP2SGILEB7F34GGA3HSKOZY2BEKYK5YHEF6E5J6KL2K6FL43DDWHQ7SNX5WLOSO
#\\\|6HSSOHJE3GWLVC4AE46STTAZKTNAQCMFJZSLBJNPAXHY5LTBCCN \ / AMOS7 \ YOURUM ::
#\[7]J4FNABGCTT3PVZAQB2YJUTB7Q2TRBTLY6BH7RI6VOTCPR5AGESDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
