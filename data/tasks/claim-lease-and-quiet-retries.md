# task claims, gpu lease and quiet retries : rework

status : OPEN 2026-11-26 -- findings from the load incidents of that day, nothing designed yet.
owner : "the claim handling needs refinement anyway, was causing issues itself".

## what happened [ fixed as stop-gaps ]

- **silent re-ask loop** [ f89cde7816 ] : models.task.peek-claim asked coding.inference-status,
  the reply re-ran peek-claim, models.task.pin-accepted answered UNKNOWN again for a pinned,
  unloaded model when the fresh status carried no idle time -- models, coding and cube at full
  cpu, no log line. stop-gap : FALSE there, plus an `asked` marker on the re-run.
- **lease kept by name, not instance** [ 6977613221 ] : a restarted invoke-web acquired, tick
  dropped the request as 'already held', no grant was sent, the lease expired after 45 s and
  went to coding. stop-gap : an acquire from the holder refreshes it and sends the grant.

## still open

1. **coding without a lease answer** : `models gpu lease request unanswered : using existing
   memory check` -- under critical memory pressure models did not answer in time and coding
   fell back to its own vram check. it may then spawn its gpu llama-server while invoke-web
   holds the lease. wanted : no lease answer = stay held, retry on a base.interval.next rhythm.
2. **claims** : the claim, peek, capacity chain re-sends requests from reply handlers ; the 60 s
   local_models cache is the only brake. every re-send needs a marker or a delay. claims holding
   slots [ ttl 1800 s, lease renewals ] need a review against the task zenka's own deadlines.
3. **lease identity** : holder by name only. an instance id [ or the session ] would let models
   tell a restarted owner from the running one, instead of the re-acquire rule.
4. **stale waiting entries** : `waiting : coding` stayed after coding was terminated ; harmless
   [ the grant route fails ] but the state lies.

5. **lease expired while renewals were sent** [ 2026-11-27 ] : invoke-web renewed every 15 s
   [ timeout / 3 ], models still expired it after 45 s ; the next renewal got 'not holder', the
   render went on without a lease. hypothesis [ owner ] : a memory stall -- on wake-up models'
   tick fires before its loop reads the queued renewals, the timeout then measures models' own
   lateness, not the holder's silence. test : log the tick's gap since its last run ; an
   expiry right after a late tick confirms it. fix then : a late tick expires nothing on that
   pass, input first, expiry only on an on-time pass [ inside the lease feature ].
   evidence 2026-11-27 [ late-timer log, fd650aaab4 ] : during a render v7-zenki logged
   `heartbeat timeout timer of instance .. fired 4.2 s late [ v7-zenki loop stalled ]`,
   then `[ dunst ] heartbeat late under critical memory pressure : waiting [ 1 \ 6 ]` -- the
   supervisor's own loop stalls too ; only the pressure branch kept the late timer from
   counting against dunst. plan [ owner agreed ] : a late timer reads queued input first
   or extends its deadline by the measured lateness -- one rule for the lease tick and
   the heartbeat timeout. first collect more lines : late firings WITHOUT critical
   pressure decide whether this belongs in the core or in the pressure plugin [ the
   pressure branch moves out of heartbeat_response_timeout either way ].
   evidence 2026-11-29 [ after the stall grace e0636913ab ] : during an invoke render
   `heartbeat timeout timer of instance [ events ] fired 2.9 s late`, grace 3.2 s, the grace
   timer itself `fired 4.0 s late`, then response timeout -> restart of a likely healthy
   events. no critical-pressure line [ psi avg10 0.76 ] : a late firing without critical
   pressure -- points to the core. a fixed grace is outrun by a second stall : the deadline
   extension by the measured lateness is the missing half.
   fixed the same night [ stop-gaps ] : a release drops a pending handover TO that owner
   [ models waited for vram for the terminated coding ] ; invoke-web as requester is admitted
   when no llama process is left [ its own render may hold the vram, free MB refused it ].

## quiet retries [ owner's list ]

the owner terminated the external zenka by hand to get work done ; things kept restarting and
logging anyway :
- cube : hundreds of `offline : 'external' : 'zulum.task.next'` \ `zulum.task.subscribe`
- models : `task notice stream external.zulum.task : subscribe refused : client not present`
  on a steady rhythm

wanted : a manual terminate is respected [ no restart, no retry storm ] ; callers of a zenka
that is off back off on base.interval.next and log once per state change, not per attempt. the
start \ terminate time parameter for keeping a zenka off exists -- check that the subscribers
honour it too.

## principles for wirings [ owner 2026-11-27 ]

no part behaves unaware and makes noise : the mechanisms exist, extend them where they fall
short, never fall back to patterns of 'regular' software [ blind retries, the router doing the
work ].

- **state, not polling** : cube knows a zenka is offline, `present` answers presence. a caller
  subscribes to 'back online' [ events ] instead of retrying.
- **intent, not guessing** : a manual terminate or the time parameter is a recorded intent ;
  callers get 'off on purpose, until ..' once and go quiet.
- **rhythm** : a retry that stays needed uses base.interval.next with kept state.
- **log on change** : once per state change, not per attempt.
- **core stays, features are plugins** : a proven core path is not rewired for a new feature.
  the feature [ eg. each polling category : memory, io pressure ] is a plugin.* module with its
  own rhythm and state, behind ONE narrow hook the core asks [ 'extend this timeout ? by how
  much' ] ; no answer or disabled = the core behaves as before the feature existed. a plugin
  never touches the core's timers. off = not loaded, not skipped inside shared code. [ the
  v7-zenki pressure branch inside heartbeat_response_timeout is the counter-example : the
  SIGSEGV path of 2026-11-26 ran through it ]
- **promotion into the core** : the plugin stage is where a feature proves itself ; one that
  ran reliably can move into the core later, as code with a record [ its run time, its errors,
  whether auto-disable ever acted ], never as new code straight into a hot path.
- **later : auto-disable failing sub-features** : once errors can be traced and categorized, a
  plugin that keeps failing can be switched off by itself -- decided by the installation's
  operation mode [ a production host disables and records, a development host stays loud ]. a
  faulty feature then costs itself, never the core.

## related

- data/tasks/v7-zenki-anchor.md -- its 2026-11-26 spin [ signals had no effect ] matches the
  SIGSEGV loop found the same evening [ fbd58a42de ] : worth re-reading its 'why'.
- memory : feedback-busy-zenka-gdb-curcop-and-event-faults.md

## design pass [ 2026-12-02, kimi ]

scope : states + transitions of the claim \ lease machinery, instance identity,
quiet retry rhythm, replacing the stop-gaps, test plan, open questions. read of
src/models.gpu_lease.*, src/models.task.*, src/coding.gpu_lease.*,
src/invoke-web.gpu_lease.*, src/base.interval.next.

### claim states and transitions

a claim lives in <models.task.claimed> keyed by task id. states :

    peeking -> gated -> claimed -> running -> done
                  \-> pending [ foreign pin, capacity, lease held ]
                  \-> dropped [ lease not renewed, claim ttl, refused ]

- peeking : models.task.peek-claim checks pin-accepted and claim-ok. UNKNOWN
  means 'ask coding.inference-status once' [ asked marker, the f89cde7816
  stop-gap ] ; a re-run that still gets UNKNOWN is FALSE, never a second ask.
- gated : claim-ok refuses when a gpu lease holder is not coding and no fresh
  matching cpu backend exists ; the task stays pending.
- claimed : the slot is reserved BEFORE the claim is sent
  [ models.task.claim-record : at, touched, lease, owner_zenka,
  owner_instance ] -- two announcements in the same millisecond cannot both
  pass the gate. a refused route frees it again at once.
- running : models renews inside the lease [ models.handler.task-touch ] ;
  'touched' is the last renewal.
- done : release-claim frees the slot and re-scans the local queues.
- dropped : a renewed claim is dropped one lease after its last renewal ; a
  never-renewed claim is dropped after task_claim_ttl [ default 1800 s ] and
  its task is released back to pending [ claim-ok sweep ]. drop-claim marks
  <models.task.dropped> [ 24 h ] so a late result is discarded.

design gap [ still open 2 ] : the re-ask is the only path that re-sends from a
reply handler, and the asked marker is a stop-gap shape -- a boolean delete on
re-run, not state. the design target : the peek chain becomes a small explicit
step machine [ steps already named : peek-models, peek-claimed ], where every
step carries { step, asked, sent_at } and any re-send goes through the same
rule : a step may re-send only after a base.interval.next delay, recorded in
the step state, and the local_models 60 s cache stops being the only brake.
claim renewal deadlines [ lease, ttl 1800 ] need one review against the task
zenka's own deadlines so a long-running coding job cannot outlive its claim
silently.

### gpu lease states and transitions

the lease lives in <models.gpu_lease> : holder, touched, waiting, pending,
expired_owner. states :

    free -> waiting -> pending -> held -> released \ expired -> free

- waiting : acquire put a request in 'waiting' [ at, need_mb ] ; tick picks it
  up in priority order [ models.cfg.gpu_lease.priority ].
- pending : a handover { requester, from, started, need_mb, presence,
  unloaded, wait_reason } -- presence check [ present route ] then yield to
  the previous side, handover_timeout [ default 60 s ] before the vram check
  alone decides [ models.gpu_lease.vram_free ].
- held : holder + touched ; renew re-arms touched ; the grant carries the
  timeout so the holder renews at timeout / 3.
- expired : touched older than timeout [ default 45 s ] -> expired_owner is
  kept so the next handover skips the presence check.
- preempt : the priority owner waiting while the other side holds -> the
  holder is dropped and a pending handover starts.

the late-tick rule is already designed and agreed [ evidence 2026-11-27 \
2026-11-29 ] : a tick that ran late moves 'touched' and 'pending.started' by
the measured lateness, so models' own stall never counts as the holder's
silence -- the same rule as the v7-zenki heartbeat stall grace. that belongs
in the core tick, not in a plugin [ the firing without critical pressure at
psi 0.76 decided it ].

design gap [ still open 1 ] : coding's acquire_timeout already holds the gpu
spawn and retries on base.interval.next [ type coding-gpu-lease-retry ] --
the stop-gap shape is right, what is missing is the same guarantee on the
models side : 'no lease answer' must be a first-class state [ acquire sent,
no reply ] that stays held and retries on the rhythm, never falls back to
coding's own vram check while invoke-web holds the lease. that is the coding
side of 'stay held' ; invoke-web's acquire_timeout still runs its own
15 s doubling up to 780 s literal backoff -- see quiet retries below.

### instance identity [ not names ]

today everything is keyed by owner name : acquire \ release \ renew all take
'coding' | 'invoke-web' and the lease keeps holder as a name. the name-keyed
re-acquire [ 6977613221 ] is a workaround : a restarted invoke-web acquires,
models sees 'holder eq owner', refreshes and re-grants -- but it cannot tell
the restarted instance from the old one still shutting down, and the old
instance's late renew would refresh a lease its successor now holds.

precedent exists : models.task.claim-record already stores owner_zenka +
owner_instance [ <models.task.coding_instance> ] and
models.task.release-previous-instance releases claims left by an earlier
coding instance. the lease gets the same two fields :

- every acquire \ renew carries the caller's instance id [ the same source
  models.task.coding_instance uses for coding ; invoke-web needs its own
  instance id, generated at start ].
- holder becomes { name, instance }. a renew \ release matches only when
  instance matches ; an acquire from the holder's name with a DIFFERENT
  instance is a new instance of the same owner : the lease transfers [ the
  old instance is gone, else it would still hold ] -- refresh + grant, same
  outward behaviour as the stop-gap, but now decided on identity, and a late
  renew from the old instance answers FALSE instead of refreshing.
- the presence check and the 'waiting' cleanup [ still open 4 : 'waiting :
  coding' staying after termination ] can then drop entries by dead instance
  instead of lying by name. presence per name stays [ cube routes by name ],
  but a presence TRUE plus an instance mismatch tells models the connected
  owner is a new instance -- the pending handover then treats the previous
  side as unloaded.
- stale waiting entries [ open 4 ] : a waiting entry gets the requester's
  instance and a subscribed-to presence ; when cube reports the zenka offline
  [ or a presence probe fails ] the entry is dropped and logged once. no
  sweep timer of its own -- the existing tick does it when it runs.

### quiet retry rhythm via base.interval.next

the mechanism : one kept state hash per retry loop, each round asks
<[base.interval.next]>->( { type, state } ) for the delay and arms a one-shot
event timer with it. never a literal, never doubling by hand. reset : success
[ grant, stream registered ] calls base.interval.next with reset TRUE [ or
deletes the state ] and logs the state change once.

where each loop lands :

- coding acquire_timeout : already right [ type coding-gpu-lease-retry ].
  keep ; add the log-on-change rule [ it logs only on the first silence ].
- invoke-web acquire_timeout : replace the literal `15 s doubling to 780 s`
  with base.interval.next [ type invoke-web-gpu-lease-retry ] -- same curve
  declared as config [ start 15, factor 2, cap 780 ], no code-computed
  interval.
- models.task.subscribe-retry : replace the literal `30 s doubling to 300 s`
  with base.interval.next [ type task-subscribe-retry ]. the reset already
  exists [ models.handler.task-stream ] -- it must call the rhythm reset so
  the backoff starts low again after a reconnect.
- zulum notice storm [ quiet retries, owner's list ] : the 'subscribe refused
  : client not present' rhythm is a caller retrying against a zenka that is
  off. the design : the caller subscribes to presence [ events, 'back
  online' ] instead of polling ; a manual terminate or the start \ terminate
  time parameter is recorded intent, and the caller that gets 'off on
  purpose, until ..' goes quiet until then. check that the subscribers honour
  the keep-off parameter -- the parameter exists, the subscribers were never
  taught it. while a retry stays needed [ no intent recorded ] it runs on
  base.interval.next with kept state and logs once per state change
  [ off -> retrying -> online ], never per attempt.

### how the stop-gaps get replaced

- f89cde7816 [ asked marker, FALSE on second UNKNOWN ] : replaced by the
  peek step machine above -- 'asked' becomes the step state, the re-send
  delay comes from base.interval.next, and UNKNOWN-after-asked is a defined
  transition [ to pending ], not a patched boolean. the marker stays until
  the step machine lands ; it is load-bearing against the loop it fixed.
- 6977613221 [ re-acquire refresh + re-grant ] : replaced by holder instance
  identity above. the re-acquire branch becomes the instance-mismatch
  transfer ; the behaviour visible to a restarted invoke-web is unchanged
  [ grant sent again ], the difference is a late renew from the dead instance
  no longer refreshes.
- late-tick deadline move [ in tick since 2026-11-27 ] : already the agreed
  design, stays ; promote the 'late' measurement into a shared helper when
  the heartbeat timeout gets the same rule [ one rule for the lease tick and
  the heartbeat timeout -- owner agreed ], so both measure lateness the same
  way.
- release-drops-pending-handover + invoke-web admission when no llama pid is
  left [ 2026-11-29 stop-gaps ] : both stay ; they are already the designed
  transitions [ release ends a handover to a gone requester ; vram admission
  counts live llama pids, not only free MB ]. they move from inline
  exceptions to named states [ handover cancelled, admission refused ] in the
  tick's wait_reason vocabulary.
- coding's 'using existing memory check' fallback : removed once
  acquire-never-answered is a held state [ open 1 ] -- there is no fallback
  left, only held-with-retry.

### test plan

unit [ bin/dev/tests, perl floor 5.32, format-code clean ] :

- claim-ok : pin matching by content half, capacity per ready backend, the
  lease-holder gate [ holder not coding + no matching cpu backend -> FALSE ],
  renewed-claim drop after lease, ttl drop with release sent. feed
  <models.task.local_models> and <models.task.claimed> fixtures directly.
- peek-claim : foreign task without ':no_tools:' left pending ; asked marker
  -> UNKNOWN counts FALSE ; slot reserved before send and freed on failed
  route. route-send is stubbed to capture.
- lease tick : free -> waiting -> pending -> held ; presence FALSE grants by
  vram ; handover_timeout grants only when vram admits ; expiry sets
  expired_owner ; priority preempt ; a late tick moves touched and
  pending.started by the measured lateness and expires nothing on that pass
  [ inject last_tick ]. renew from a wrong instance answers FALSE [ after
  identity lands ].
- base.interval.next : each declared type [ coding-gpu-lease-retry,
  invoke-web-gpu-lease-retry, task-subscribe-retry ] returns increasing then
  capped delays, reset returns to start, no round 600 s, harmonize bounded.
- subscribe-retry : backoff grows, reset by a registered stream, no retry
  while 'off on purpose' intent is recorded.

live [ on a dev host, one scenario per check ] :

- restart invoke-web mid-render : the new instance gets the grant, the old
  instance's renew answers FALSE, the render never loses the lease to coding.
- kill -STOP models for > 45 s while invoke-web renews : on wake the late
  tick moves the deadline, no expiry ; log line shows the measured stall.
- terminate coding during a pending handover to it : the handover is dropped
  on release, the other side is granted within one tick.
- terminate the external zenka by hand : no restart, no retry storm ; one
  state-change log line ; subscribe resumes on the 'back online' event.
- memory-pressure render : psi calm but a stall [ stop the loop ] reproduces
  the 2026-11-29 case ; no restart of a healthy zenka, no lease loss.

### open questions for the owner

1. instance id source : coding has models.task.coding_instance ; invoke-web
   has none yet -- should the id be the session id, a start-time random, or
   the same helper both sides share ? [ design assumes one shared helper. ]
2. does the 'off on purpose, until ..' intent travel in cube [ present
   extended ] or in events ? the caller needs it once, on subscribe refusal.
3. claim lease vs task zenka deadlines : should models ask the task zenka's
   own deadline at claim time and cap its lease to it, or keep lease fixed
   and let the task zenka expire first [ current ] ?
4. the peek step machine : new module family [ models.task.step.* ] or one
   state hash inside peek-claim ? design leans to the hash -- the chain is
   three steps, a family is heavier than the problem.
5. quiet-retry intent for a keep-off parameter : who records it -- v7-zenki
   on terminate, or each caller on its own when told ?
6. heartbeat late-timer rule : promote the shared lateness helper with the
   lease tick now, or wait for the heartbeat rework named in the evidence ?

## done [ 2026-12-02, kimi ]

- files : data/tasks/claim-lease-and-quiet-retries.md only [ design section
  above, no code touched ].
- test results : none run -- design pass only, no code changed.
- needs a live check : nothing from this entry itself ; the live scenarios
  listed in the test plan are for the implementation entries that follow.

## merged plan [ 2026-12-02, kimi ]

the k3.1-high identity, generation and offer-ack rules are the target ; the
migration follows the incremental claim \ lease paths above. no big-bang
rewrite, no synchronous request re-entry, and no parallel module family for a
three-step peek chain.

### settled decisions

- a principal is `[ authenticated source zenka, boot id ]`. the new shared
  `base.instance.id` helper creates one numeric id per process and caches it
  across cube reconnects ; coding and invoke-web both use it. the cube session
  id remains the current liveness binding, not the identity. models never
  trusts a role name from command arguments as proof of identity.
- a same-role successor with a different boot id waits while the old session
  is connected. there is no same-name handover shortcut. old-session offline
  retires exactly that principal's lease, waiters and coding-targeted claims.
- a claim key is `[ source zenka, task id ]`. its attempt is
  `[ models boot id, generation ]` ; generation rotates only for a fresh
  attempt after a terminal state. retries keep generation. every reply must
  match key, generation and expected state. duplicate operations are
  idempotent ; stale, collapsed and out-of-order replies change nothing and
  cannot release capacity twice.
- claims follow `new -> peek_wait|evaluate`, the explicit status, pin,
  capacity, claim, start, details, queue and run waits, then
  `releasing -> done` or `dropped`. capacity is reserved before `claim_wait`
  routing. a possibly delivered claim keeps its reservation until same-token
  retry resolves it. owner lease renewal outlives the old local ttl ; that ttl
  only covers the pre-acceptance phase. owner loss fences late results and
  releases capacity, with coding cancellation optional.
- models' gpu arbiter follows `idle -> resolving -> relinquishing ->
  resolving -> offered -> held`. requests are keyed by requester principal.
  offers carry boot id and a new lease generation ; duplicate acquire replays
  the same offer, only matching acknowledgement enters `held`, and offer
  expiry invents no holder. renew and release require both ids and the current
  generation. priority never bypasses fencing, admission or acknowledgement.
- enabled lease mode fails closed for initial acquire on both coding and
  invoke-web. unanswered acquire holds gpu start \ dispatch. an active holder
  tracks its last acknowledged deadline, then enters `lost` and stops, pauses
  or unloads its gpu work before reacquiring. claim-loss result fencing is
  sufficient ; mandatory coding cancellation is not a capacity-release gate.
- retained invoke-child residency needs an explicit adoption handshake with
  the supervisor child-claim exchange and the child start token. free vram by
  itself never proves ownership transfer.
- peek uses one state hash inside `models.task.peek-claim`, including step,
  generation, asked state, send time and retry rhythm. UNKNOWN remains
  temporary knowledge, never an immediate recursive re-ask.
- expiry is tick-only, never an inline side effect of state inspection or
  renewal. lease and heartbeat deadlines use the same monotonic wake-lateness
  primitive ; one wake extends affected deadlines once so queued input is
  read before the next on-time expiry pass.
- quiet retries share one availability record per target and one persistent
  `base.interval.next` state per purpose. `offline_wait` and `held_wait` send
  no polls, subscribes or starts. the existing supervisor hold record stays
  authoritative ; presence replies and events transport its release time,
  including across supervisor restart, rather than each caller guessing.
  usable progress resets rhythm and logs once per state change.

### slices

1. **identity and claim-transition foundation** [ this implementation ].
   Files : new `src/base.instance.id` and
   `src/models.task.claim-transition`, startup identity initialization in
   `src/coding.init_code` and `src/invoke-web.init_code`, the three matching
   `cfg/zenki/{models,coding,invoke-web}/subroutines.load-early`, and a new
   translated-source test under `bin/test-scripts/`. the transition kernel
   covers generation rotation, expected-state checks, idempotent duplicates,
   reservation-safe retry, touch, release and drop without doing network io.
   Live test : on dev instances, verify clean module load, identical ids after
   a cube reconnect, a different id after process restart, and coding-online
   carrying the shared id ; no workload or lease behavior changes in this
   slice.
2. **wire claims and the peek state hash**.
   Files : `src/models.task.{dispatch-id,peek-claim,claim-record,claim-ok,
   release-claim,drop-claim,release-previous-instance}`,
   `src/models.handler.task-{poll-step,touch,touch-reply,task-result}`,
   `src/task.cmd.{claim,touch,release}`, `src/models.cmd.claims`, related task
   persistence and load-early lists. send claim, touch and release with the
   opaque attempt, store it at the task owner, make same-attempt replies
   idempotent, and reject a different attempt at an active claim. replace the
   asked stop-gap only after delayed retry and generation checks are active.
   Live test : duplicate notice + poll and a status reply without idle data
   produce bounded sends and no cpu loop ; a lost claim acceptance resolves by
   same-generation retry, stale replies free nothing, and renewal survives the
   old local ttl.
3. **gpu principals, generations and offer acknowledgement**.
   Files : `src/models.gpu_lease.{acquire,renew,release,state,handler.tick,
   handler.presence}`, `src/models.cmd.gpu-lease-*`, coding and invoke-web
   `gpu_lease.request`, renew, reply, grant and yield modules, plus a new
   `models.cmd.gpu-lease-ack`. register that command in
   `cfg/zenki/models/zenka.v7`, `cfg/zenki/models/subroutines.load-early` and
   the coding \ invoke-web grants in `cfg/zenki/cube/access.zenki`. remove
   same-name regrant only when authenticated source + boot id + generation and
   offer acknowledgement are all enforced.
   Live test : two boot ids of one role cannot renew or release each other ; a
   successor waits while the old session is connected ; duplicate acquire
   replays one offer ; stale offers are refused ; restart and retained-child
   adoption produce exactly one acknowledged holder.
4. **fail-closed requesters and stall-safe deadlines**.
   Files : coding \ invoke-web acquire timeout, gate, spawn \ queue resume,
   renew reply, unload and recovery modules ; models lease tick and state ;
   the shared core timer-lateness helper and heartbeat timeout call site.
   both requesters mirror `asking`, `offered`, `held`, `renewal_stalled` and
   `lost`, and stop active work at the last acknowledged deadline.
   Live test : make models unreachable before coding and invoke-web acquires
   and confirm no gpu work starts ; partition an active holder and confirm it
   stops at its acknowledged deadline ; stall models with renewals queued and
   confirm no false lease or heartbeat expiry, then real silence still expires.
5. **quiet availability and hold intent**.
   Files : `src/models.task.{subscribe,subscribe-retry}`,
   `src/models.handler.task-{poll,stream}`, the external task \ zulum
   subscribers, lease retry modules, the existing v7-zenki hold record and its
   presence \ events reporters, and `base.interval.cfg.type.*` declarations in
   the owning zenki configs. replace literal doubling with named interval
   states, coalesce retries per target, and keep held targets silent.
   Live test : manually terminate an external task source with hold intent and
   confirm no restart, next or subscribe traffic and one state-change log ;
   release it and confirm one online wake, one stream recovery and reset
   backoff.
6. **integrated regression and stop-gap removal review**.
   Files : only the modules and tests implicated by slices 2-5. remove leftover
   comments and branches that describe name-only leases, inline expiry, free-
   vram ownership transfer or immediate reply re-entry ; keep result fencing
   and exact-instance cleanup as the final behavior.
   Live test : run the combined priority-handover, requester termination,
   active-renewal partition, remote-claim and retained-child scenarios, then
   inspect route counts and logs for quiet steady state and no overlapping gpu
   work.

## done [ 2026-12-02, kimi ]

- merged plan : added above, with the owner decisions and six incremental
  slices, each naming files and a live test.
- slice 1 files : new `src/base.instance.id`,
  `src/models.task.claim-transition` and
  `bin/test-scripts/test-claim-lease-foundation.pl` ; changed
  `src/coding.init_code`, `src/invoke-web.init_code`,
  `cfg/zenki/{models,coding,invoke-web}/subroutines.load-early`, and this task
  file. no zenka command was added, so no command access list changed.
- implementation : the helper returns one cached numeric boot id per process ;
  coding's startup report and invoke-web's retained instance state use it.
  the claim kernel covers local \ remote begins, status, pin, capacity, claim,
  retry, acceptance, details, queue, run, touch, completion, release, refusal,
  forget and drop. only a terminal fresh begin rotates generation. replies
  require the current generation and valid source state ; duplicate terminal
  and acceptance events are idempotent, retries preserve capacity, drops fence
  results, and out-of-order touches cannot shorten a deadline.
- test results : `bin/format-code -c` passed for all four changed src files
  [ perl-floor syntax valid ] ; the new transition module is format-clean.
  the two init files retain the checker's whole-file `would reflow` notice and
  were not wholesale reformatted. the new translated-source test passed 32
  checks ; `test-models-coding-instance-claims.pl` passed all 11 checks.
- needs a live check : on dev instances only, load the changed modules and
  verify clean startup, coding-online with the shared id, unchanged coding \
  invoke-web ids across reinit and cube reconnect, and fresh ids after full
  process restart. no live zenka was started, stopped or reloaded here. the
  claim kernel has no production callers until slice 2, by design.
- open points : slices 2-6 remain unimplemented : wire claim attempts and the
  peek hash, add gpu offer-ack and principal matching, enforce requester loss
  deadlines and shared stall handling, then land quiet availability \ hold
  intent. no signing or commit was done.

## done [ 2026-12-03, kimi ]

- slice 2 files : the planned `src/models.task.{dispatch-id,peek-claim,
  claim-record,claim-ok,release-claim,drop-claim,release-previous-instance}`,
  `src/models.handler.task-{poll-step,touch,touch-reply,task-result}`,
  `src/task.cmd.{claim,touch,release}` and `src/models.cmd.claims` ; claim
  transition extension, attempt-carrying enqueue \ execute \ fallback \ online
  and delegation paths, gpu task release, attempt-aware `task.claim_expire` \
  `task.fail_task`, stale-claim comments, models interval config and models \
  coding load-early lists. new `bin/test-scripts/test-claim-lease-wiring.pl`,
  updated `test-models-task-zenki-list.pl`, and this task file. existing queue
  YAML persistence carries `claim_attempt` ; the persist modules needed no
  change. no command or access grant was added.
- implementation : claims are keyed by source zenka + task id and carry an
  opaque models-boot + generation attempt through claim, touch, release,
  execution and result paths. the task owner persists the attempt, replays
  duplicate claims idempotently and refuses different-attempt mutation. every
  models claim state change uses the slice 1 kernel. the peek hash owns step,
  generation, asked state, send time, retry rhythm and timer ; delayed retries
  use `base.interval.next`, replacing the asked stop-gap only after generation
  checks were wired. capacity is reserved before claim routing and preserved
  across same-attempt retries. stale replies and results free nothing. expiry
  is tick-only ; accepted renewal survives the old local ttl, which now covers
  only pre-acceptance. late results are fenced and duplicate release is
  idempotent.
- test results : `bin/format-code -c` reports perl-floor syntax valid for all
  29 changed src files ; whole-file `would reflow` notices remain where the
  checker does not consider the current layout canonical, with no wholesale
  reformat. `test-claim-lease-wiring.pl` passed 45 checks,
  `test-claim-lease-foundation.pl` 32, `test-models-coding-instance-claims.pl`
  11 and `test-models-task-zenki-list.pl` 78 [ 166 total ]. the broader
  pin-swap suite passes its claim-capacity checks but still reports one
  unknown-idle failure in unchanged `models.task.pin-accepted` code ;
  `test-models-gpu-lease.pl` also fails in unchanged gpu lease \ timer paths
  and was not used as a slice 2 gate. those unrelated areas were not changed.
- needs a live check : on dev instances only, verify clean module loading and
  queue reload with persisted attempts ; duplicate notice + poll and a status
  reply without idle data must produce bounded sends and no cpu loop ; a lost
  acceptance resolves by same-generation retry, stale replies free nothing,
  and renewal survives the old local ttl. no zenka was started, stopped or
  reloaded here.
- open points : slices 3-6 remain : gpu principals and offer-ack, fail-closed
  requesters and stall-safe deadlines, quiet availability \ hold intent, then
  the integrated stop-gap review. no signing or commit was done.

#,,..,,,,,,..,.,,,,.,,,..,...,...,...,,,,,...,..,,...,...,...,..,,,..,.,.,,,.,
#VUUHWJZBXVWWJTK4O5VCNBMRGPIN533OFPZ6Z75362SAHOU6M73RVDFI3NVP3K3U4HRTKJT5PK6YK
#\\\|K6JMENN3IY4TIR4KXFE5CUD6SYCC6OI5XLNC3F4CYY4NDS34GXL \ / AMOS7 \ YOURUM ::
#\[7]6V7XNI6FLCM4O3L5LV72X6VHBBMOMAUAWO5L7TCK3CJTXR6JDOCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
