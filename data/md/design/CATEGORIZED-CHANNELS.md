# categorized channels

status : design study, 2026-12-22. no implementation is implied. examples use
host-a, host-b, session-a, speaker-a, and voice-a as generic names.

source basis : the owner decisions in
`data/scratchpad/brief-channels-categories-notes.md`, the existing channels and
stream code, and the related pixel-surface, spatial-audio, semantic-backchannel,
update-channel, remote-desktop, and speech designs listed at the end.

## decisions in brief

- a channel category describes both the meaning of a message and its delivery
  contract. every category has an independent lane with its own queue, stream
  state, scheduler state, packet cap, priority, and bandwidth share. queued or
  stalled work in one lane never blocks another lane.
- STRM segment sizes adapt smoothly inside per-lane bounds. urgent input and
  control segments stay small. bulk segments may grow when the link and receiver
  have headroom. quality and bandwidth adapt per lane, never through one global
  rate or segment size.
- channel-to-channel forwarding is declarative channels infrastructure. it
  preserves the source event identity, priority, and content categories, waits
  for the configured priority rhythm, and forwards only while there has been no
  owner reaction and no category rule skips the message.
- speech messages carry speech-render references. eligible subscribers on the
  host where the owner is present resolve those references through the local
  speech cache and play them. speech history records actual listening as well as
  publication.
- ticker and notify each have their own channel. anything sent to ticker can gain
  speech through the generic rule without its original sender becoming a speech
  user. notify crosses hosts through existing authenticated channels and reaches
  ticker or speech through the same forwarding machinery.
- media acquisition publishes one categorized transcript segment record. ordinary
  playback and re-spoken playback consume the same categories. ad and plug
  segments are omitted from re-rendering without a second detector. each original
  speaker has a stable voice mapping.
- remote desktop traffic is divided into frames, input, clipboard, audio,
  control, grants, recording, and replay. live control and input are isolated
  from pictures and bulk traffic. recording and replay use the same category
  envelopes without granting replay any live side effect.

## 1. channel, category, lane, and message

### 1.1 the four terms

- **channel** : an addressable publication and subscription endpoint such as
  `ticker`, `notify`, `speech`, or one remote-session endpoint.
- **category** : the declared delivery class of a channel or message. it selects
  reliability, ordering, queue, drop, priority, and bandwidth policy.
- **lane** : the independent transport instance for one category on one session
  or subscription. lanes may share a physical link and one trust association,
  but not a queue or an ordered stream whose stall can delay another category.
- **content class** : a semantic label such as `ordinary`, `ad`, `plug`, or
  `housekeeping`. content classes guide forwarding and rendering choices. they
  are separate from transport categories even when a name happens to coincide.

A remote session has several category channels rather than one channel with a
hint attached. A speech or ticker channel has a small control lane and may have
separate reference-history and bulk lanes. Pixel surfaces may create additional
lanes for live, recovery, and independent visual layers under the frames
category.

### 1.2 native message envelope

Channel payloads use native p7 configuration records. Integrity uses BMW or
AMOS checksums. The common envelope contains :

- `event.id`, stable from first publication and shared by every forwarded copy
- `event.revision`, for replacement of state without creating a new event
- `channel.name` and `channel.category`
- `origin.host`, `origin.session`, and `origin.context`, using generic or
  authenticated identifiers rather than display names as identity
- `created.ntime`, optional `deadline.ntime`, and a monotonic sequence where the
  category requires ordering
- `priority`, selected only by an authorized producer or forwarding policy
- `content.classes`, an ordered native list used by skip and presentation policy
- `reaction.key`, normally derived from `event.id`, and optional episode or
  surface epoch context
- `payload.kind`, either bounded inline data or a typed reference with byte
  count and BMW or AMOS integrity data
- `forward.path`, recording category and host hops for diagnostics and loop
  refusal without replacing the original `event.id`

Secrets, key material, raw clipboard contents, utterance text, input contents,
and screen pixels do not enter routing logs. Sensitive payloads use access-
controlled references and owner-only persistence. Legacy whole-hash channel
updates enter through a compatibility adapter that assigns an envelope and the
legacy state category. Their existing meaning remains available while new
consumers use categorized events.

### 1.3 event state and reactions

Each event has delivery state per destination and reaction state per owner
context. Delivery states include `pending`, `delayed`, `forwarded`, `ready`,
`playing`, `complete`, `expired`, `cancelled`, and `failed`. Owner reactions
include `read`, `dismissed`, and `heard`. A display becoming visible is only an
opportunity to react. It does not by itself prove `read`.

Reaction records refer to `reaction.key`, not to a screen line or a playback
process that may already have exited. Replacement revisions update the same
logical event. Resolution of the source condition cancels delayed forwarding
and queued playback, while completed history remains a fact.

State that must survive an on-demand exit is written atomically in native p7
format under owner-only directories and files. New delay, retry, presence,
cache-maintenance, and replay schedules obtain their delays from
`base.interval.next` with named persistent interval state.

## 2. independent lanes and smooth STRM sizing

### 2.1 the isolation rule

Every lane owns :

- a bounded pending queue and a bounded in-flight byte budget
- independent producer, consumer, cancellation, and acknowledgement state
- a separate STRM stream or datagram association
- a scheduler weight, reserved capacity where required, and queue-age metrics
- minimum, maximum, and current segment-size settings
- reliability and supersession rules appropriate to its category

No global channel queue feeds all categories. A slow frames receiver cannot
pause input. A recording writer cannot pause grants. A speech render cannot
pause ticker or notify delivery. A stalled subscriber applies backpressure only
to its own bounded lanes.

A single physical link still serializes packets. The cap makes that occupation
bounded and the scheduler chooses the next lane packet. Where ordered byte-stream
blocking could violate an interactive deadline, the lane uses a separate
authenticated connection or a loss-tolerant datagram transport. Input, control,
and grants never share an ordered connection with frames, audio, recording, or
replay. Separate connections reuse the authenticated host session rather than
authenticating every event.

Current STRM-SIZE aggregation and `blocked_by_stream` behavior remain suitable
for legacy complete replies, not for interactive categorized lanes. Categorized
live delivery uses progressive STRM frames or the later datagram adapter and
does not wait for a complete object before delivering another lane.

### 2.2 starting category contracts

| category | order and loss policy | relative packet size | scheduling behavior |
|---|---|---|---|
| input | reliable ordered transitions, coalesce only adjacent motion before a transition barrier, fence on stale transition backlog | smallest | reserved low-latency capacity, ahead of all media and bulk |
| control | reliable ordered session and lifecycle messages | small | high priority with bounded preemption |
| grants | reliable ordered grant, revocation, and release messages | small | highest remote-session priority, revocation bypasses ordinary batches |
| ticker | latest revision per event, expired events may be dropped | small | interactive text priority |
| notify | reliable event identity with expiry and resolution | small | interactive text priority |
| speech | reliable reference and listening-state records, no queued audio | small | presence and priority aware |
| clipboard | reliable bounded offer with lazy value fetch | small offers, medium values | independent grant and size budget |
| audio | ordered where the codec needs it, late chunks may be superseded | medium | adaptive realtime share, isolated from frames |
| frames | latest useful region revision wins, stale and superseded work may be dropped | medium to large | adaptive per visual layer, recovery yields first |
| recording | reliable bounded chunks with backpressure | large | background share, never delays live categories |
| replay | read-ahead bounded by seek and playback position | large | independent background or realtime budget per replay |
| legacy-state | whole-value semantics through the compatibility adapter | bounded by legacy profile | isolated from interactive lanes |

These are policy profiles, not fixed byte values. Each deployment declares
native per-category minimum, maximum, initial, queue, and in-flight limits.
Every encoded packet, including its header, stays below the negotiated cap.
Oversized application values use references or several independently capped
chunks rather than silently exceeding it.

### 2.3 smooth segment adaptation

A transport segment is one STRM chunk. It is unrelated to a transcript segment.
The lane controller measures acknowledged throughput, round-trip time, jitter,
queue age, write-block time, receiver progress, and loss where datagrams exist.
It changes the next segment size gradually :

1. Start at the category's configured initial size.
2. Compute a target from available bandwidth and the category's latency budget.
   Urgent lanes optimize for time to first complete packet. Bulk lanes optimize
   for useful throughput within their queue and latency ceilings.
3. Move current size toward the target through a smoothed bounded step. Clamp
   the result to the per-lane minimum and maximum. Do not jump directly between
   fixed small and large modes.
4. Reduce size and paced bandwidth gently when queue age, latency, or jitter
   rises. Increase only after sustained headroom. Use hysteresis so acknowledg-
   ment noise does not make segment sizes oscillate.
5. A stall, reconnect, or epoch change resets the lane controller to its named
   initial state through `base.interval.next` policy. It does not copy a
   congested size into a new session.

Segment-size adaptation and bandwidth adaptation are related but separate. A
lane may keep small packets while reducing its send rate. Another may use larger
packets at a lower priority. Adaptation never exceeds the hard packet cap or
starves the reserved input, control, and grants capacity.

### 2.4 priority and adaptive bandwidth

The physical-link scheduler uses reserved interactive capacity plus weighted
fair shares for the remainder. Queue age prevents a continuous high-priority
flow from permanently starving low-priority lanes. Within a lane, content
priority selects the next useful event. Across lanes, category policy prevents
bulk work from consuming interactive reserve.

The degradation order is :

1. Drop superseded frames and stale recovery candidates.
2. Suspend recording read-ahead and other background prefetch.
3. Reduce low-priority visual detail, audio quality where allowed, and bulk
   bandwidth.
4. Expire low-value notifications whose deadlines have passed.
5. Apply bounded backpressure to recording and replay producers.
6. Preserve exact input transitions, grants, release-all, current control, and
   liveness. Input backlog beyond its safety budget fences the session rather
   than delivering stale transitions.

Restoration follows named `base.interval.next` rhythms with hysteresis. No lane
waits for another lane's controller to finish before it can schedule its own
next packet.

## 3. generic channel-to-channel forwarding

### 3.1 declarative rules

A forwarding rule is native channels configuration with :

- source channel and destination channel or category
- permitted event kinds and content classes
- minimum and maximum source priority and an optional destination mapping
- `forward.when`, initially `unreacted`
- a named delay rhythm per priority, with `speak` or equivalent forwarding
  allowed, deferred, or disabled for that priority
- skip policy by content class and owner context
- expiry, replacement, dedupe, and failure policy
- access policy for which publishers and destination subscribers the rule joins

The default notification rules are :

- `ticker -> speech` when the event is still unreacted, its priority allows
  speech after the selected delay, and its content class is not skipped
- `notify -> ticker` under the same relevance and category policy
- `notify -> speech` under the same reaction, priority, delay, and skip policy

The channels zenka evaluates and executes these rules. Ticker, notify, and their
original producers do not contain forwarding-specific speech code.

### 3.2 evaluation and race handling

For every source event :

1. Validate producer authority, event identity, priority, size, and content
   classes.
2. Apply content-class skip policy before rendering or forwarding. A skipped ad
   or plug remains in source history but creates no speech-render request.
3. Deduplicate by `event.id` and destination. Record `forward.path` and refuse a
   cycle or an already completed destination delivery.
4. Obtain the delay for the event's priority from `base.interval.next`. High
   priority uses its short configured rhythm. Low priority uses a later rhythm
   or has forwarding disabled. No new literal delay is embedded in a handler.
5. At the deadline, read current reaction, source resolution, category policy,
   presence, and destination eligibility again. `read`, `dismissed`, `heard`,
   cancellation, resolution, or expiry prevents forwarding.
6. Publish one destination event carrying the original identity and metadata.
   A speech destination prepares or resolves its render reference without
   changing the source's visual text.
7. If two rules reach the same destination, such as direct notify-to-speech and
   notify through ticker, destination dedupe produces one speech event and one
   listening history identity. Independent presentations retain independent
   reaction records.

A reaction arriving concurrently with forwarding wins through an atomic compare
of reaction revision and pending-forward state. A reaction arriving after actual
playback cannot erase history, but it cancels remaining queued copies. Forward
failure updates only that destination and does not withdraw the source message.

## 4. the speech channel

### 4.1 references, not audio payloads

A speech event carries a speech-render reference, safe render status, event
identity, voice id, priority, deadline, source context, and optional redacted
render specification. The speech renderer remains responsible for sanitization,
voice authorization, rendering, dedupe, cache integrity, and size-dependent
cache expiry.

The speech channel does not carry a second copy of rendered audio in ordinary
operation. A subscriber resolves a ready reference from its host-local cache.
On a miss, it asks the local renderer to prepare the same deterministic
reference from the redacted specification, then plays through the dedicated
audio player. Requester exit does not invalidate a reference. A pruned reference
can be prepared again from the same canonical content and voice.

Speech failure leaves ticker, notify, signing, questions, and other visual paths
intact. Mute and quiet policy gate playback, not source publication or history.

### 4.2 presence and playback

Presence extends the existing race-free present, gone, and unknown subscription
snapshot with audio-output capabilities tied to a live interactive owner
session. A renderer or player connection alone is not owner presence.

Eligible speech subscribers register host id, local speech route, output
capabilities, and last explicit owner interaction. Playback goes to the current
interaction-leased `{session, host}` target used by the speech design. Repeated
interaction renews that lease through `base.interval.next`. Presence loss stops
playback on the old host, releases the target, and retains eligible events for
the next target. It never plays simultaneously on every host that merely has a
subscriber.

A remote notification therefore needs no notification-specific host link. Its
channel event reaches the selected host through existing authenticated channel
subscriptions, and that host's speech subscriber resolves and plays the
reference locally.

### 4.3 history is the listening log

Speech history stores the publication and each playback transition under the
original event identity :

- reference, voice, source context, priority, and safe content classes
- generic host and session target, playback id, and forwarding path
- queued, started, interrupted, completed, muted, expired, and failed states
- monotonic timestamps and actual played extent or completed segment ids
- dedupe count and replay relationships without duplicating render work

A completed playback records `heard`. An interruption records only the extent
actually played. Replaying a reference creates a new listening entry linked to
the same event rather than a new source event. History can answer what was
offered, what was actually heard, where it was heard, and what remains pending.
It stores no unredacted utterance text or audio in log records.

## 5. ticker and notify as shared users

### 5.1 ticker is the catch-all

Every existing ticker producer publishes to the ticker channel with event id,
text or safe text reference, priority, content classes, and reaction key. This
includes status lines, the feed ticker, media summaries, and notices already
sent to ticker by another service. The ticker zenka remains the single ticker
presentation and speech-channel user for all those sources.

A new ticker sentence becomes speech only through `ticker -> speech`. The
original sender never calls the speech renderer and does not need speech access
or speech-specific retry logic. The feed ticker follows exactly the same path.
Its sentences optionally speak after the priority-selected delay only while the
owner has not read or dismissed them and their classes are not skipped.

Ticker presentation publishes reaction updates keyed to the source event. The
existing shown, fading, and dismissed stream events supply useful presentation
signals. A new explicit read signal is associated with the event id. Shown alone
does not cancel speech. Read, dismissed, or heard does.

### 5.2 notify crosses hosts through channels

The notify zenka publishes each notification once to its own channel instead of
requiring a separate host-to-host notification protocol. Existing authenticated
channels carry the event between owner-authorized hosts. Local notify instances
subscribe where their presentation capabilities and owner presence make them
eligible.

Generic forwarding sends the same event to ticker or speech when configured.
Popup, quiet-hours, do-not-disturb, sound, and held-list policy remain local
presentation decisions. Speech uses the corresponding class policy and global
mute without suppressing the visual event. Resolution and expiry travel as new
revisions of the same event, allowing every host to cancel stale pending forms.

No host-to-host notify implementation is added inside the notify zenka. It knows
how to publish, present, hold, resolve, and record reactions. Channels knows how
to route and forward.

## 6. media acquisition and re-spoken transcripts

### 6.1 one segment category record

The native transcript remains timed text with episode and chapter context in
its `.7xz` representation. A versioned extension adds to each segment :

- stable segment id and original order
- original start and end time
- speaker id, when known, with safe attribution metadata
- ordered content classes such as `ordinary`, `ad`, `plug`, or `housekeeping`
- category confidence and detector revision for review
- optional dedup, chapter, and source references used to reach the decision

Transcript-text classification detects and neutralizes ads, plugs, and related
marked stretches as already planned. Chapters and near-verbatim dedup matches
can support that classification. The resulting categorized record is the shared
decision point. It is not recomputed independently for speech.

Ordinary playback consumes the same timings and classes to seek past stretches
whose category policy says skip. Speech consumes exactly the same record and
does not render an ad or plug segment at all. Cut stretches remain listed and
the original segment remains available for explicit review or playback.

### 6.2 speaker to voice

An episode maps each distinct original speaker id to a distinct authorized
voice profile. The mapping is stable for that episode and reusable for a series
when speaker identity is reliably the same. Unknown or uncertain speakers use a
separate neutral voice rather than borrowing another speaker's mapping.

A re-spoken render key includes episode, segment id, original text revision,
content-class revision, resolved voice, renderer revision, and output format.
Changing only playback position does not change it. Changing speaker mapping or
text does. Different speakers therefore retain distinct cached references.

### 6.3 render ahead in segment order

Media acquisition walks eligible segments in original order and submits their
speech renders ahead of playback. It skips categories excluded by policy before
submission. Rendering uses idle GPU admission and yields to immediate and other
higher-priority work. CPU preparation remains available under the speech
renderer policy.

The read-ahead window follows playback position and available cache budget.
Earlier segments arrive first. A seek moves the window to the corresponding
original segment without reordering the remaining sequence. Partial renders are
never published as ready references.

The ordinary speech cache supplies total-budget and size-dependent aging. Large
episode renders expire sooner than small notification phrases. Completed
self-contained episode parts can outlive component segments according to their
own cache entries, while pinned and active-playback rules still apply.

This re-speaking path is personal-use only on owner-controlled hosts. Its
channels and references have owner-only access and are never republished as a
public media source. Cross-host delivery within the owner's presence system is
private playback, not redistribution.

### 6.4 ordinary episode playback semantics

Re-spoken output plays through the existing acquisition-to-player path with the
episode as context. It does not borrow the speech notification player's queue
or replace unrelated music.

The playback manifest links each rendered part to its original segment ids and
original start and end times. Since speech duration can differ from source
duration, progress uses the manifest's mapping back to the original episode
timeline. Skipped ad and plug ranges produce no silent gap. Pause, resume,
checkpoint, and restart store position like an ordinary episode. Seeking to an
original time selects the corresponding kept segment or the next eligible one,
and the next render-ahead window starts there.

## 7. remote desktop categories

### 7.1 category boundaries

| channel category | contents and contract |
|---|---|
| frames | persistent-surface updates, region and plane revisions, late-join fill, age summaries, and low-priority repair. current useful state supersedes old queued state |
| input | epoch, sequence, motion, exact key and button transitions, modifier reconciliation, heartbeat, acknowledgement, and release-all. small reliable ordered packets with the configured 777 ms safety rhythm |
| clipboard | follow, on-request, and off policy, generation offers, lazy bounded values, secret-source approval, and loop prevention. independent permission from view and input |
| audio | separate spatial and ordinary audio streams with codec epoch, sequence, timing, and receiver capability. adaptive quality and bounded late-data policy independent of pictures |
| control | enter, leave, focus, layout, geometry, viewer state, liveness, and path selection. reliable ordered session messages |
| grants | view, input, clipboard, audio, recording, and replay permissions, deliberate grant, revocation, hold-off, and release. small highest-priority records |
| recording | authorized category events and media references for later use, with epoch, order, indexes, retention, and storage backpressure |
| replay | seek and read-ahead requests plus recorded category events and references. isolated from every live injection and presentation grant |

Frames follow the persistent receiver surface in
`PIXEL-CHANNEL-SURFACE-STREAMING.md`. Input follows the epoch, exact transition,
release, and take-back rules in `REMOTE-DESKTOP-AND-INPUT-SHARING.md`. Audio can
use the separate semantic and spatial presentation described in
`SPATIAL-AUDIO-AND-PURR-CHANNEL.md`. None of these categories inherits another
category's grant implicitly.

### 7.2 live safety and adaptation

Input and grants continue when frames saturate, recording slows, or audio is
congested. A stale picture never proves that input is safe. Link silence,
transition backlog, grant loss, local take-back, or the configured safety timer
releases the input epoch independently of surface freshness.

Per-lane quality controls preserve pointer, focus, active text, and current
control before background pixels. Audio drops or lowers quality according to
its own latency measurements. Clipboard offers remain small while their values
move on a separate bounded fetch. Recovery, recording, and replay yield before
live frames.

Remote desktop adapters may translate their native protocols into these
categories at the edge. The common grants, viewer, lane scheduler, and recording
model do not change with the adapter.

### 7.3 recording and replay

A recording grant names the categories and epochs that may be captured. The
recorder subscribes like any other consumer and writes bounded native indexes
plus typed payload references. Input recording stores event structure without
logging typed text. Clipboard and secret-source content require their own
explicit recording permission. Storage pressure slows only recording.

Replay reads the same envelopes with original timing or a selected rate. Seek
uses the category index and current playback position. Replay output goes to a
review surface, local analysis, or an explicitly authorized export at the edge.
Recorded input is never injected into a live desktop by default. Replay has no
implicit live control, clipboard ownership, audio-output, or publication grant.

A replay can coexist with a live session because its queues, read-ahead, packet
sizes, and bandwidth share are independent. A stalled replay disk or reader
cannot block live frames, input, or grants.

## 8. what exists and what is new

### 8.1 existing foundations

- `channels.cmd.subscribe` and `channels.cmd.update` provide path-validated
  subscriptions and whole-hash updates with per-channel timestamps.
  `channels.handler.data_change`, `channels.handler.subscription_data`, and the
  mapping and memory-sync paths contain useful models but also production
  placeholders. They are not yet the categorized live fabric.
- STRM and STRM-SIZE provide open, push, close, cancellation, routed streams,
  capability negotiation, and test commands. Current local reply fragmentation
  uses fixed configured packet sizes with an 8192-byte fallback. STRM-SIZE can
  aggregate a complete response and block its session. The stream tests cover
  framing, abnormal close, bounds, and cleanup rather than category scheduling.
- The input router has a persistent native control-frame path, epochs, grants,
  revocation and hold-off, persisted injected-state ledgers, named safety and
  heartbeat rhythms, and the configured 777 ms initial safety setting. Its stub
  suite exercises transition order, replay refusal, release, and grants.
- Ticker has keyed status lines, feed update requests, unbounded STRM event
  listeners, and shown, fading, and dismissed events. Notify has local popup,
  sound, quiet, do-not-disturb, and ticker-held delivery through the common
  event path. Neither yet publishes the common categorized envelope.
- The speech renderer has deferred render requests, deterministic references,
  redaction, requester-independent cache entries, playback intents, and
  size-band cache aging. The related design specifies presence leases and
  remote reference preparation.
- Media acquisition has timed native transcript segments, chapters, partial and
  complete `.7xz` storage, semantic windows and repeat detection, and episode
  playback with position-aware player state. The media designs plan transcript-
  text plug detection, categorized skipping, and read-aloud. Those categorized
  decisions and player skip integration are not yet a shared implemented
  consumer contract.
- Cube presence provides race-free present, gone, and unknown user snapshots
  and live-only gone notices. Audio-capable host presence is an extension.
- The pixel-surface design supplies independent region freshness and lazy
  recovery. The remote-desktop design supplies input safety, grants, clipboard,
  separate visual scheduling, and adaptive per-layer quality. Update channels
  supply signed change discovery ideas, and the semantic backchannel supplies
  content-class and dedup direction without replacing transport lanes.

### 8.2 new work in this design

- versioned categorized event envelopes and the legacy-state adapter
- independent lane queues, stream associations, per-category connections where
  needed, and the physical-link fair scheduler
- smooth bounded STRM segment adaptation and per-lane bandwidth controllers
- declarative forwarding with reaction revisions, priority delays, category
  skips, destination dedupe, and loop prevention
- ticker and notify channel publishers, event-keyed reactions, cross-host
  subscriptions, and notify-to-speech or ticker forwarding
- speech-channel presence subscribers, cache-miss preparation, and listening
  history
- versioned transcript content classes and speaker ids, one shared playback and
  speech skip consumer, stable speaker-to-voice maps, and re-spoken episode
  manifests with original-timeline positions
- audio-capable presence registration and interaction-leased playback targets
- remote clipboard and audio category adapters, recording and replay grants,
  storage, indexes, and side-effect-free review

## 9. phases and tests

Every phase includes pure tests where possible, compiled-source stub tests using
the real modules, and live acceptance where runtime behavior matters. Source
checks use `bin/format-code -c` and inspect its `::[` diagnostics. New code keeps
the Perl 5.32 floor. Stub success alone is not live transport, presence, audio,
or desktop proof.

### phase 1 : envelopes, independent lanes, and smooth sizing

Build the native envelope, category registry, legacy adapter, per-lane bounded
queues, progressive stream associations, packet caps, fair scheduler, and smooth
segment controller with fake-clock metrics.

Tests :

- Native round trips preserve event identity, classes, references, and epochs.
  Legacy updates retain whole-value behavior.
- Saturated frames, recording, and replay queues do not delay input, control,
  grants, ticker, notify, or speech lanes.
- Every encoded packet respects its cap. Slow consumers affect only their own
  lane and all queues remain bounded.
- Segment sizes move smoothly within category bounds under changing throughput,
  jitter, acknowledgement age, and loss. They neither jump between fixed modes
  nor oscillate at the hysteresis boundary.
- Recovery and background traffic yield first. Weighted shares avoid starvation
  and reserved interactive traffic stays within its latency budget.
- Live two-host saturation measures actual packet occupation, lane latency,
  connection behavior, and scheduler fairness.

### phase 2 : forwarding, ticker, and cross-host notify

Build reaction state, declarative rules, priority rhythms, category skips,
destination dedupe, and the ticker and notify publishers and subscribers.

Tests :

- Unreacted eligible ticker and notify events forward after the configured
  priority rhythm. Read, dismissed, heard, resolved, expired, and skipped events
  do not.
- High and low priorities select their configured delay or disabled behavior
  through `base.interval.next`.
- A reaction concurrent with the deadline wins. Replacement revisions retain one
  identity and source failure does not remove visual delivery.
- Direct and indirect paths to speech dedupe. Forward cycles are refused and one
  failed destination does not block another.
- Feed-ticker sentences use the same rule with no feed-specific speech code.
  Every other ticker source gains the same optional behavior.
- A notice published on host-a reaches eligible ticker, popup, or speech forms
  on host-b through channels with no notify-specific host transport.
- Live checks prove race-free presence snapshots, visible reactions, quiet and
  do-not-disturb policy, cross-host delivery, and no duplicate audible message.

### phase 3 : speech references, presence, and listening history

Build the speech channel, audio-capable presence, local cache-miss preparation,
and listening log.

Tests :

- A speech event carries only references and safe metadata. Cache hits need no
  render and misses deterministically recreate the same reference.
- Requester exit, renderer restart, forwarding, and replay preserve reference
  semantics. Pruned references fail clearly or prepare again from the canonical
  specification.
- Present, gone, unknown, reconnect, and competing sessions select one
  interaction-leased target. Renderer-only connections never acquire presence.
- Presence loss stops old-host playback and retains eligible events without
  simultaneous multi-host playback.
- Started, interrupted, completed, muted, expired, and replayed entries form an
  accurate listening log with no unredacted text or audio in log records.
- Live checks prove actual cache files and modes, player ownership, output
  selection, audible playback on the current host, and listening-state accuracy.

### phase 4 : shared transcript categories and re-spoken episodes

Build the versioned segment extension, text category detector, common skip
consumer, speaker maps, ordered render-ahead, and episode manifest playback.

Tests :

- One fixture category record drives both ordinary-player skips and speech
  omissions. Ad and plug text reaches no second speech detector and no render
  request.
- Cut stretches remain reviewable and original timed text round trips through
  native storage with category and detector revisions.
- Distinct speakers receive distinct stable voices. Unknown speakers use a
  separate neutral mapping and voice changes produce new references.
- Renders stay in original segment order within the moving read-ahead window,
  yield idle GPU resources, and recover safely after cancellation or seek.
- Large renders expire before small ones under the common size-band cache
  policy. Active playback and completed-part semantics remain correct.
- Pause, resume, restart, and seek preserve original-episode position despite
  different spoken durations and removed ranges.
- Owner-only access prevents publication of re-spoken output.
- Live playback confirms audible speaker distinction, category omissions,
  original-context position checkpoints, and no interference with unrelated
  audio playback.

### phase 5 : remote desktop categories under load

Connect frames, input, clipboard, audio, control, and grants to the lane
scheduler using native and adapter sources.

Tests :

- Full-motion frames, sustained audio, clipboard transfer, and background load
  cannot delay exact input or grant revocation beyond their measured budgets.
- Key, button, wheel, modifier, and motion ordering follows the input-router
  contract. Link loss and the configured 777 ms safety path release every
  injected key and button.
- View, input, clipboard, audio, and grants remain independent. Revocation ends
  the epoch and a stale picture cannot keep input alive.
- Frame revisions supersede safely, late join and repair preserve the persistent
  surface, and audio adapts independently.
- Clipboard secrets require explicit approval and values remain bounded.
- Live desktop checks exercise actual capture, injection, output, grants,
  take-back, safety timing, and quality adaptation under induced congestion.

### phase 6 : recording, replay, and end-to-end hardening

Add category-scoped recording grants, native indexes, retention, replay review,
and complete cross-host acceptance.

Tests :

- Recording captures only granted categories and epochs. Typed text, clipboard
  secrets, and ungranted content do not leak into records or logs.
- Seek and variable-rate replay retain event identity and original timing.
  Recorded input never causes live injection and replay gains no implicit live
  grant.
- Storage pressure and slow replay readers affect only their own lanes.
- Restart and reconnect preserve event and epoch integrity without replaying
  stale live input or duplicating destination events.
- The complete live scenario combines cross-host notify, ticker reaction,
  delayed speech, re-spoken episode playback, saturated remote frames, input
  take-back, recording, and replay while every category retains its contract.

## 10. open questions

- What initial byte minima, maxima, queue budgets, and bandwidth shares best fit
  each category on the measured links? These require workload measurements,
  while the hard caps and smooth-control behavior are already decided.
- Which explicit ticker gesture or command should mark the current event `read`?
  Existing dismissal is a reaction, while merely becoming visible is not enough.
- Which speaker-identification source should supply labels when an episode has
  no trustworthy speaker segments? The channel contract accepts stable speaker
  ids without choosing that detector here.
- What recording retention and storage ceilings should apply per category, and
  which categories should be excluded by default even when a broad session grant
  exists?
- Which audio codec and quality ladder best match the spatial-audio and remote-
  desktop workloads? The independent audio lane and grant do not depend on that
  choice.

## references

- `data/md/design/PIXEL-CHANNEL-SURFACE-STREAMING.md`
- `data/md/design/SPATIAL-AUDIO-AND-PURR-CHANNEL.md`
- `data/md/design/SEMANTIC-BACKCHANNEL-AND-DEDUPLICATED-COMMUNICATION.md`
- `data/md/design/UPDATE-CHANNELS.md`
- `data/md/design/REMOTE-DESKTOP-AND-INPUT-SHARING.md`
- `data/md/design/TTS-ZENKA-FISH-S2.md`
- `data/md/design/MEDIA-CHANNEL-SCANNING.md`
- `data/tasks/media-site-plugins.md`
- `data/tasks/transcript-sections-and-dedup.md`

#,,,,,...,...,...,,,,,..,,.,,,,,,,..,,.,.,..,,..,,...,..,,.,,,,..,.,,,..,,...,
#FQECC3W62EAOGA2T2FY33Y43WG5KQQRU443VU5Y7KIL5I7YWTBTVVEZLWAVCXGPHWVSAODYHVKLS2
#\\\|CXJWJDC6GAURTIQKGQ4KJOP5XGG4OAZ2ICL36B7RW5E6544JDZL \ / AMOS7 \ YOURUM ::
#\[7]DTQOOVHRTXEAZ6XTUV5WOFMBXDQ5CH6VYDLDWEJKOUMRWJGIMGAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
