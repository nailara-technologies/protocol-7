# claim, gpu lease and quiet retries : design

scope : design only. models arbitrates, the task zenka owns task state, and each requester owns its gpu work. no reply handler re-enters a request chain synchronously. every asynchronous send has one record, one attempt, one deadline and one expected reply state.

## claim states and transitions

a claim key is `[ source zenka, task id ]`. its record holds an attempt token, source route, pin, target command, execution owner instance, capacity reservation, owner lease and deadline. a retry keeps the attempt; only a fresh attempt after a terminal state rotates it.

- `new -> peek_wait` for a remote task, or `new -> evaluate` for a local task. duplicate notices and polls find the record and send nothing.
- `peek_wait -> evaluate` only for a pending task with usable details. a temporary failure goes to `retry_wait`; a task no longer pending is forgotten.
- `evaluate -> status_wait` when pin or capacity knowledge is missing. exactly one status request is outstanding. its reply returns to `evaluate` once; an unusable answer goes to `retry_wait`, never to another immediate status send.
- `evaluate -> pin_wait` when this host cannot serve the pin now, `capacity_wait` when full, or `claim_wait` when eligible. model changes wake `pin_wait`; claim completion wakes `capacity_wait`. neither needs a fast poll.
- entering `claim_wait` reserves capacity before routing. the task zenka stores the supplied attempt token with the claim and answers a duplicate of that same token idempotently. a different token cannot take an active claim.
- claim acceptance leads to `starting`, then `details_wait` where local details are still needed, then `queued` and `running`. a definitive refusal releases the reservation once and leaves the remote task alone. a lost answer is retried with the same token, so acceptance cannot be duplicated or orphaned.
- `starting`, `queued` and `running` share the owner-issued claim lease. successful touch extends the same phase and deadline. temporary touch failure enters a retry overlay, not a new claim attempt.
- owner refusal or owner lease expiry leads to `dropped`: free capacity, remove queued work, request cancellation where supported and fence every late result. the local long ttl applies only before an owner lease is established; it never overrides a live, renewing owner lease.
- completion gives `running -> releasing -> done`. release is idempotent. coding instance loss releases only coding-targeted claims of that instance; other backends and instances are untouched.

every reply must match key, attempt and expected state. stale, duplicate and collapsed replies cannot release capacity or mutate a newer attempt. send failure before acceptance releases a reservation immediately; after a possibly delivered claim it remains until the idempotent retry resolves the outcome.

## gpu lease states and transitions

models has one arbiter phase and separate request records. requests are `waiting`, `selected` or `cancelled`; waiting entries are keyed by requester instance, never by role name.

- `idle`: no incumbent or offer. an eligible request becomes `selected` and enters `resolving`.
- `resolving`: establish whether the previous instance is present and whether its gpu residency has ended or was explicitly adopted. with nothing left to fence, issue an offer and enter `offered`. a connected incumbent instead leads to `relinquishing`.
- `relinquishing`: the incumbent may renew existing work but may start none. a yield acknowledgement or confirmed instance loss returns to `resolving`. cancelling the candidate before yield returns to `held`; after yield it cannot silently restore the old grant.
- `offered`: the previous instance is fenced and the candidate has an offer carrying its instance and a new lease generation. the same acquire replays that offer. only a matching acknowledgement enters `held`. offer retransmission has a deadline; expiry returns the request to `waiting` or selects another, never inventing a holder.
- `held`: matching renewals extend the deadline. stale renewals and releases receive a refusal and change nothing. expiry fences the holder and selects the next request through `resolving`.

the requester mirrors `idle -> asking -> offered -> held`, with `yielding`, `renewal_stalled` and `lost` as explicit exits. an offer for vanished work is released. an unanswered acquire leaves gpu start and dispatch held. an unanswered renewal is not an immediate refusal, but after the last acknowledged deadline the requester enters `lost` and pauses, unloads or stops gpu work before reacquiring.

priority chooses the next candidate but does not bypass fencing, admission or offer acknowledgement. all state exits remove the exact waiting request, so instance loss cannot leave a named stale waiter.

## instance identity [ not names ]

a principal is `[ authenticated source zenka, boot id ]`. boot id is created once per process and reused across reconnects; coding already has a suitable start-time value. the cube session id is the current connection and liveness binding, not the whole identity.

cube injects source zenka and session id; models never trusts an owner name from command arguments. acquire, renew, release, offer and acknowledgement also carry boot id and lease generation. a grant routed by role is accepted only when both match the receiving process.

duplicate operations from one principal are idempotent. a new boot id with the same role is a different principal: it cannot refresh, release or inherit the old lease while the old session is present. old-session offline retires its lease, waiting requests and coding-owned claims. an invoke child retained across restart needs an explicit adoption handshake before its residency can pass to the successor.

the task-claim attempt token is `[ models boot id, per-task attempt ]`. the execution owner is separately `[ coding, coding boot id ]`; neither is conflated with gpu ownership.

## quiet retry rhythm via base.interval.next

one availability record per target holds `ready`, `request_wait`, `retry_wait`, `offline_wait` or `held_wait`, plus one retry timer and one online subscription. subscribe, fallback poll, status, claim and lease callers all feed this record instead of scheduling competing retries.

every retry calls `base.interval.next` with persistent state and a purpose type such as `models-task-status-retry`, `models-task-claim-retry`, `models-task-stream-retry`, `models-gpu-lease-offer-retry`, `coding-gpu-lease-retry` or `invoke-web-gpu-lease-retry`. usable progress resets that purpose's rhythm; an online notification only wakes work. response timeouts are configured separately from backoff.

`offline_wait` and `held_wait` send no subscribe, next, status or lease requests. presence events resume the first; recorded terminate intent resumes the latter at release or its stated deadline. passive waiters never use an online subscription that starts the target. fallback polling runs only while ready and due.

log once on each availability or request-state transition, including reason and next wake. retries in the same state stay quiet. a route failure, refusal and timer firing for the same target coalesce into one transition and one next delay.

## replacing the stop-gaps

- replace the asked marker and unknown-to-false coercion with `status_wait` and `retry_wait`. unknown remains temporary knowledge, distinct from an unsuitable pin or full capacity.
- replace same-name acquire refresh and regrant with principal matching, idempotent duplicate acquire, generations and offer acknowledgement.
- replace release dropping a named pending handover with the ordinary `waiting -> cancelled` transition for an exact instance, driven by release, cancellation or offline.
- replace the invoke-specific free-memory exemption with explicit release, confirmed instance loss or verified child adoption. free vram alone never proves ownership transfer.
- make expiry a tick-only decision; state inspection and renewal never expire inline. use monotonic deadlines and a core timer-lateness result carrying a wake sequence. before any expiry, extend affected deadlines once by measured lateness for that wake, allowing queued input to be read before the next on-time pass. heartbeat uses the same primitive; pressure remains an optional plugin behind its narrow advisory hook.
- replace fixed subscribe doubling, renewal fallback delays and immediate online retries with the shared availability record and interval rhythms above.

## test plan

unit, with fake monotonic time, routes and replies:

- duplicate notice plus poll in every claim wait state produces at most one send; unknown status with missing idle data produces no synchronous recursion.
- stale, duplicate, collapsed and out-of-order replies cannot change a newer attempt or release capacity twice.
- lost claim acceptance is resolved by same-token retry; refusal frees its reservation; owner lease renewal survives the old local ttl; expiry fences late results.
- two boot ids with one role cannot renew or release each other. duplicate acquire replays one offer, stale offers are rejected, and a connected old instance is not displaced merely by a newer boot id.
- candidate cancellation, holder offline and requester offline clean exactly their own waiting, handover and claim records.
- late tick with queued renewal expires nothing; repeated callbacks for one wake extend once; an on-time pass after genuine silence still expires.
- unanswered acquire holds dispatch, renewal loss stops work at its acknowledged deadline, and repeated failures share bounded interval state with one log per transition.
- manual hold emits no poll, subscribe or start attempts until release; online wakes once and successful progress resets backoff.

live:

- during an invoke render, announce a pinned remote task whose fresh status lacks idle data. confirm bounded route counts, quiet logs and no sustained cpu loop.
- stall models while renewals are queued, then release it. confirm no false lease expiry or heartbeat restart and correct expiry after real silence.
- make models unreachable during coding acquire. confirm no llama spawn, interval-driven retries and one held-state log; restore models and confirm one acknowledged grant and spawn.
- restart invoke-web while it holds the lease, including retained-child adoption. confirm the old instance is fenced, coding cannot take over, and only the successor receives the grant.
- exercise priority handover, requester termination while waiting, active-holder renewal partition and recovery. confirm no overlapping gpu work and no indefinite work past an unacknowledged lease.
- terminate an external task source with hold intent. confirm no automatic restart and no next or subscribe traffic while held; release it and confirm one stream recovery followed by calm fallback polling.

## open questions for the owner

- should enabled lease mode make invoke-web's initial acquire fail closed like coding, and is stopping an active holder at its last acknowledged deadline acceptable? both are recommended here for sole residency.
- when a same-role successor appears while the old session is still connected, should it always wait, or may supervised restart explicitly authorize handover? the default above is wait.
- what is authoritative adoption proof for a retained invoke child: the supervisor child-claim exchange, the child start token, or both?
- how should hold intent reach external task sources, and must that intent survive a supervisor restart? current local hold semantics alone do not answer the external case.
- on claim-lease loss, is fencing a running result sufficient, or must coding cancellation become mandatory before capacity is released?

#,,,,,,..,...,.,.,,,.,.,,,,,.,.,,,..,,,,,,,.,,..,,...,...,.,,,..,,..,,,,.,...,
#IKD6NXDKI64574LPT6BKQOFF3BLCFK7HKHXMHDPL6RGSUTJNS56G6WSTEPKLV6MZAFW566LJHWJ34
#\\\|FIVWLR5XNQSBUNXEG2GBRFQTFEKEYJVHWO7TVG67TWGCORCHRGK \ / AMOS7 \ YOURUM ::
#\[7]CYC572BSIRBD7ALZSNTS2TAENJJLVLBOKCHJNMMOZM7XO5H5WEAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
