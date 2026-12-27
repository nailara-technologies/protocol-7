# TTS zenka with Fish Audio S2-Pro

## Purpose

Add a dedicated on-demand `tts` zenka that gives signing requests, AMOS user questions, notifications, and later interactive zenki a local voice. Speech supplements the existing popup, ticker, viewer, and `p7-log` paths. A speech failure must never suppress or delay those paths.

The primary runtime is Fish Audio S2-Pro served by SGLang-Omni. The published runtime exposes streaming speech through `/v1/audio/speech`. The report measures about 100 ms to first audio and a real-time factor of 0.195 on one H200. Those figures are a reference point, not an expected result on every local GPU.

Sources:

- [S2-Pro model card](https://huggingface.co/fishaudio/s2-pro)
- [S2 technical report](https://arxiv.org/html/2603.08823v2)
- [SGLang-Omni S2-Pro cookbook](https://github.com/sgl-project/sglang-omni/blob/main/docs/cookbook/fishaudio_s2_pro.md)
- [Fish Audio S2 release notes](https://fishaudio.one/blog/fish-audio-open-sources-s2/)

## Existing mechanisms to reuse

- `coding.spawn_inference_server` shows the required process lifecycle: lease gate, single-spawn guard, list-form exec, process group ownership, nonblocking output handlers, readiness monitoring, child registration, pid files, orphan checks, and bounded teardown.
- `whisper.start_child` uses `stream_child.start` with a configured Python environment, process-group cleanup, and interval types for stop and reap. `whisper.init_code` resolves installation paths before `root.drop_privs`.
- `models.gpu-lease-*` arbitrates GPU residency. `acquire.transcript.whisper.*` acquires, renews, and releases around one job. `acquire.embed.*` demonstrates idle-only acquisition and stopping the server before release.
- `events.notify.send` is the common event delivery point. `notify.cmd.cue` chooses popup or ticker according to do-not-disturb state. `events.notify.map` supplies quiet hours. `notify.sound.play` shows nonblocking local audio and Pulse server selection.
- `acquire.cmd.play` routes playback to `mpv`. `mpv.cmd.play` uses `loadfile`, while `mpv.open_player` and `mpv.pulse.select_server` own player startup and audio-server selection.
- `protocol-7-menu.pending-save` persists AMOS user questions in native p7 configuration with mode `0600`. `coding.sign_queue.step_entry` has an exact transition into `signing` where a single speech request can be emitted.
- `cube.cmd.subscribe-presence` provides race-free present, gone, and unknown snapshots. Its current presence record identifies users, not audio-capable hosts, so remote playback needs a small capability extension.
- `base.chk-sum.bmw.512.B32` supplies the cache key checksum.
- `lm-vision.cmd.analyze_image` sends one image and one prompt to the vision backend and supports direct assertions such as `:kittens:` and `:safe-for-any:`. Avatar criteria reuse this assertion path with one independent answer per candidate and criterion.
- `vision-batch.parent.*` provides background batch orchestration, cancellation, resume, and per-job result collection. Avatar batches use a native p7 manifest at this boundary. The older `lm-vision.handler.process_batch` path sends one response to all requests and is not suitable for per-candidate scores.

## Architecture

```text
claude \ kimi \ coding \ any zenka
                  |
                  v
       shared deferred render stack ----> immediate reference per requester
                  |                                  |
                  v                                  v
          mandatory redaction                 ready notification
                  |                       cube \ task event \ MCP \ notify list
                  v
       BMW dedupe and cache lookup
                  |
       +----------+-----------+
       |                      |
 idle CPU pre-render     on-demand render
 known text \ segments    S2-Pro or CPU voice
       |                      |
       +----------+-----------+
                  v
        ready render reference
                  |
          tts.play \ p7_speak_play
                  v
        dedicated audio-only mpv
                  |
   Pulse or PipeWire-compatible local output
```

The `tts` zenka owns separate render and playback queues, redaction, backend selection, reference registry, cache, inference child, and one dedicated audio player. Rendering and playback are deliberately decoupled: any agent can prepare speech and later play its reference. The zenka does not borrow the AMOS user's media playlist. A dedicated `mpv` audio-only child prevents speech from replacing music or video through the ordinary `mpv.play` command.

The zenka starts on demand through `v7-zenki.start_once`, as whisper does. Queue activity keeps it alive. When no request, inference, playback, or pending retry remains, an idle schedule returned by `base.interval.next` stops the S2 server, releases the GPU lease, clears the player, and lets the on-demand zenka exit. Human-scale idle configuration declares minutes, initially 13, rather than embedding a timer value in a handler.

All new waits, retries, startup polls, quiet-hour wakeups, and idle checks call `base.interval.next` with a typed persistent state. The implementation must not copy the older literal acquisition timeout or renewal expressions. Interval types include `tts-lease-retry`, `tts-server-start`, `tts-server-stop`, `tts-server-reap`, `tts-request-retry`, `tts-idle-release`, `tts-prerender-idle`, `tts-template-scan`, `tts-target-lease`, `tts-speaker-claim`, `tts-avatar-render`, `tts-avatar-score`, `tts-avatar-retry`, and `tts-presence-retry`. The target lease and speaker-claim rhythms declare seconds-scale configuration through `base.interval.next`.

## Shared deferred render stack

Claude, Kimi, the coding zenka, and every other zenka use the same render stack. A producer submits native fields equivalent to `{ text, voice, priority, requester }`. The trusted transport supplies the requester identity rather than accepting an arbitrary identity in text arguments. Submission is deferred by design: after validation and reference allocation, the call returns immediately with a native render reference while rendering continues in the background.

The reference is `tts.<full-bmw-512-base32>` over the canonical render key described under the cache. It identifies content and voice, not a session or a playback request. All requesters submitting the same normalized redacted text, resolved voice, backend model revision, and audio format receive the same reference and share one render. Requester and priority are subscription and scheduling metadata, so they do not fragment the content reference. A later higher-priority submission raises the shared render's scheduling priority without changing its reference.

The registry keeps an independent subscriber and completion-notice state for every requester. When rendering finishes:

- an ordinary zenka receives a cube message at `<requester>.tts-render-ready` containing the reference and render status
- a coding zenka task receives a task event carrying the reference, linked to its native task id
- Claude and Kimi receive an MCP render-ready notification through their existing MCP notification path, containing the reference and the originating prepare-call correlation id
- duplicate prepare calls from one requester coalesce into one completion notice per shared request, while different requesters each receive their own notice

A reference remains playable by id after the preparing session, agent process, or coding task has ended. Session teardown removes the live delivery route but does not remove the reference or its audio. If the requester is absent when rendering completes, or its notification delivery fails, the ready notice lands in the notify list with the reference and safe render metadata. No ready notice contains utterance text. Normal size-dependent age and total-budget pruning still applies after session end, while pinned entries remain available. A pruned id returns `reference unavailable`, and preparing the same content again deterministically allocates the same id.

Reference states are `queued`, `rendering`, `ready`, `failed`, and `pruned`. `tts.status <reference>` exposes state, safe timestamps, backend, and failure class without revealing text or the requester list. Playback intents attach to a reference rather than duplicating rendering. Multiple plays of one ready reference share the cached audio but remain separate playback-queue entries.

## Speaker claims and summarization

Every zenka can request speech, but model-caused speech is mediated by a responsible speaker. A request carries its origin zenka and, when known, the model, agent, or task whose actions caused it. Claude, Kimi, coding, or another explicitly responsible agent can claim that cause through `tts.speaker-claim`. Claims use a short seconds-scale rhythm from `base.interval.next` with `tts-speaker-claim` and are renewed while the responsible agent is actively reacting.

While a claim is active, the originating request is held before rendering. The speaker receives its safe redacted content and context, then chooses one outcome: submit a concise summary for speech, suppress it, escalate it, or defer it. Only the summary enters the render and playback queues, and only if the originating condition is still relevant at submission. The summary passes through redaction and spoken-pattern generalization again, retains origin and cause metadata, and uses the original request's priority unless the AMOS user has authorized a change.

A zenka speaks directly only when no eligible speaker claims its request. Unclaimed requests proceed after the `tts-speaker-claim` wait returned by `base.interval.next`. If a claim lapses without a decision, the original request becomes eligible for direct speech under its normal deadline and class policy. A claimed request never bypasses the speaker merely because its original text was already prepared. Duplicate requests from several zenki caused by the same model action can share one claim and one summary.

## CPU idle pre-rendering

Known texts enter the deferred stack as pinned preparation jobs: UI prompts, workflow questions, fixed signing-request phrases, status words, and approved notification segments. They render ahead on the small CPU voice during idle time, without acquiring a GPU lease. Optional S2-Pro variants can also pre-render when an idle-only GPU lease is already available, but CPU coverage is the baseline that makes playback independent of GPU availability.

Background rendering runs only when no say-now render, user-blocking playback preparation, or higher-priority CPU job needs the worker. It is niced, bounded by the same memory policy as fallback rendering, and pauses under host pressure. Its next work check uses `base.interval.next` with `tts-prerender-idle`. Immediate work cancels a background render at a safe boundary and discards incomplete cache output. The cancelled job returns to the deferred stack without losing its requesters.

A cache-ready known phrase starts playback without any rendering delay. CPU rendering throughput therefore affects only new text and cache replenishment, not the playback latency of the pinned vocabulary. Pre-render status exposes counts and failures by safe template id, never the phrase corpus through logs.

## Commands and request contract

The MCP adapter and cube commands expose the same three operations and status view:

| MCP tool | Cube command | Behavior |
|---|---|---|
| `p7_speak` | `tts.speak` | Say now. Reuse or dedupe an existing render, otherwise render at the requested immediate priority, then play. Return when playback has started, with the reference and playback id. |
| `p7_speak_prepare` | `tts.prepare` | Render only. Return at once with the native reference and deferred state. Notify the requester when ready. |
| `p7_speak_play` | `tts.play` | Play a reference. A ready entry starts playback and returns the playback id. A pending entry attaches a playback intent and returns when that later playback starts. |
| — | `tts.status` | Return aggregate status or the safe status of one reference. Never return utterance text. |

`tts.speak+` and the body-capable MCP input read text without putting it in command logs. `p7_speak_prepare` accepts text, voice, and priority, while its authenticated binding supplies requester and correlation id. `p7_speak_play` takes only the reference and optional playback policy. `p7_speak` combines prepare and play without exposing a second intermediate operation to the caller. Timeout or disconnect of an immediate caller does not cancel an already accepted render or invalidate its reference.

Additional AMOS user commands:

- `tts.mute on|off|status` immediately stops current audio when enabling mute and controls admission of new playback. It does not discard prepared references.
- `tts.flush [playback-id|priority]` cancels selected queued playback. Owner authorization is required.
- `tts.cancel-render <reference>` cancels a pending render only for the calling requester. The shared work stops when no requesters or pinned jobs remain.
- `tts.retry <reference>` retries a failed redacted render if its policy still allows speech.
- `tts.pin <reference>` and `tts.unpin <reference>` manage AMOS-user-authorized cache pinning.
- `tts.cache-clear [reference]` removes an unpinned cached entry without exposing its contents.

Internal requests use native p7 fields: `request.id`, `request.kind`, `request.priority`, `request.text`, `request.voice`, `request.requester`, `request.created`, `request.deadline`, `request.dedupe`, and `request.cache`. Render references and playback ids are distinct native values. Runtime-specific wire encoding is confined to the SGLang client adapter. Queue files, logs, cache metadata, MCP-to-zenka calls, and zenka-to-zenka calls use native p7 configuration formats.

Only explicitly authorized callers can select a priority or nondefault voice. A generic zenka cannot label its traffic user-blocking. Every zenka may technically submit speech, subject to speaker claiming and summarization below. The sign and question producers receive typed command access for their own event kinds. Reference playback is authorized by caller class and the reference's safe access policy, not by continued existence of the preparing session.

## Default voice and voice changes

The default voice is female and elf-like where a suitable voice is available. Installation selects either a built-in voice with those characteristics or a reference voice whose documented consent covers this use. The consent record and reference-audio BMW checksum are part of its native voice profile. If no suitable consented reference exists, installation uses the closest built-in female voice rather than cloning an identifiable person.

`tts.voices` lists installed voice ids and safe characteristics. The AMOS user swaps the default with `tts.voice <voice-id>` after previewing it through `tts.speak`. This changes the default alias for future requests and pre-rendering. Existing references keep their original voice-profile checksum and remain unchanged. A voice change invalidates no old audio, but new canonical keys naturally separate the new voice. Per-elf voice aliases can override the default later, while callers without voice-selection authority use the current default.

The CPU fallback has its own default female, elf-like profile where possible. The voice alias resolves separately to S2-Pro and CPU profiles, and each backend id and model revision remains part of the cache key.

## Network-kitten avatars

Every non-elf zenka receives a stable network-kitten avatar. Elves keep their existing visual identity and do not receive a kitten replacement. A canonical zenka name is checksummed with BMW-512. The checksum supplies the base seed and deterministic trait choices for that zenka. Candidate seeds are derived in a stable sequence around the base seed, and all candidates use one shared native style profile with a versioned style id. This makes the set visually coherent while each kitten remains recognizable.

The local image model is invoked through `invoke-model` for an initial candidate batch per zenka. Each candidate is rendered once and stored by its BMW image checksum together with zenka name, seed, trait choices, style version, image-model id and revision, and generation index. Small notify icons and large viewer images are derived once from the selected master in the two configured size profiles. Playback never invokes the image model. Regeneration occurs only for a new candidate batch, an explicit AMOS user re-render, or an incompatible style or model change.

### Candidate scoring and selection

Avatar scoring reuses the `lm-vision.analyze_image` assertion capability. Each criterion is a native assertion template evaluated independently for each candidate:

- small-size clarity, evaluated on the actual notify-sized icon
- shared style match, evaluated against a contact sheet containing the candidate and representative selected kittens
- visual distinction from other zenki's selected kittens, evaluated on a comparison contact sheet
- absence of malformed anatomy, text, unwanted objects, and rendering artifacts, evaluated on the large image
- network-kitten presence and suitability for AMOS-user-facing notifications, using the same direct-assertion mechanism as the existing kitten and safety prompts

Each assertion returns `true`, `false`, or `unknown`, with safe short reason text. Native criterion weights convert the answers into candidate scores. `Unknown` is an unscored result, not a silent failure or success. A bounded retry uses `base.interval.next` with `tts-avatar-score` or `tts-avatar-retry`. Candidates with incomplete required assertions cannot become the automatic starting avatar. Native hard gates reject unsafe or unclear candidates before weighted ranking.

`vision-batch` orchestrates candidate jobs, assertion calls, cancellation, resume, and result collection from a native p7 manifest. Every image and assertion gets its own `lm-vision.analyze_image` request and reply. The shared-response `lm-vision.handler.process_batch` path is not used for scoring. Existing `image-quality` composition and technical metrics may supplement diagnostics but do not replace the assertions or introduce a second scorer.

The highest-ranked fully scored candidate becomes the starting avatar. The complete ranked remainder stays available as alternatives. Native records retain candidate id, seed, image checksum, every assertion result and reason, criterion weights, total score, rank, vision-model id and revision, assertion-template version, and selection ntime. They contain no hidden prompt or image-side channel.

The AMOS user can list alternatives, choose any candidate as an override, and pin a favourite variant with `tts.avatar <zenka> <candidate-id>` and `tts.avatar-pin <zenka> <candidate-id>`. `tts.avatar-rerender <zenka>` starts a new candidate generation while the current avatar remains active. Automatic selection never displaces an AMOS user override. The selected asset, alternatives, scores, and override state persist natively and are reused across restarts and presence hosts.

Avatar rendering and assertion work are background GPU tasks. They use ordinary idle-only GPU admission and never use urgent speech's shared admission. Scheduling and retries use `tts-avatar-render`, `tts-avatar-score`, and `tts-avatar-retry` through `base.interval.next`.

### Voice and notification pairing

Speech-ready and playback events carry the origin zenka, speaker id, voice id, playback id, and selected avatar id. Notify icons use the small avatar while the originating zenka talks. The viewer uses the large avatar and its active-speaking state. When a responsible speaker talks for that zenka, the same origin kitten remains visible with a small speaker indicator, paired with the responsible agent's selected voice. Elves use their own existing avatar in the same fields. A summary covering several origins shows the primary origin and a safe additional-origin count rather than rapidly cycling icons.

Avatar ids and images are safe metadata and contain no utterance text. Missing or unavailable avatar assets fall back to the existing notify icon and viewer presentation without delaying audio. Visual avatar failure never fails speech.

## Render and playback priorities

Highest priority first:

1. `user-blocking`: signing requests and questions that require an AMOS user decision. Both share one first-in-first-out class ordered by `base.ntime`.
2. `user-command`: explicit `tts.speak` and `p7_speak` requests and AMOS-user-requested replays.
3. `notification`: ordinary warnings and information selected for speech.
4. `elf`: later interactive zenka speech.
5. `background`: pinned pre-rendering, learned notification segments, and slot vocabulary replenishment.

The render stack and playback queue apply these priorities independently. A background render cannot delay an immediate render, and background rendering does not itself request playback. A higher-priority prepare submission raises only the shared render scheduling state. It does not silently promote another requester's pending playback.

Two dedupe levels apply. A producer-supplied stable event id with its event kind prevents duplicate source events. The canonical BMW render key dedupes content across all requesters, so identical text and voice render once even when their source event ids differ. Every requester receives the same reference and an independent ready notice. Repeating a sign or question event updates the existing entry instead of speaking it twice. Completed, denied, answered, expired, or cancelled source events remove their queued playback, while already prepared references remain governed by cache lifetime.

A new user-blocking playback stops lower-priority playback at the next safe chunk boundary and cancels its unfinished immediate inference. The interrupted lower-priority utterance is requeued once, with its original deadline. Partial audio is not entered into the cache. User-blocking playbacks do not interrupt one another.

Only one render worker and one player stream are active per `tts` instance. Say-now work preempts background CPU work. The network reader and player writer are event-driven with bounded buffers. Slow audio consumption applies backpressure to the SGLang stream instead of growing memory without limit.

Queues are bounded per priority. Playback overflow drops the oldest eligible elf entries first, then expired ordinary notifications. Owner-command overflow returns an error. User-blocking overflow is an error to the source and a visible notification, never a silent drop. Deferred render overflow applies backpressure to background learning and pre-render submissions before refusing agent requests. Long input is split at sentence boundaries before synthesis, with a configured maximum request size.

Redacted render and playback state that must survive an on-demand exit is written atomically in native p7 format under the `tts` data directory. Subscriber records use requester id, reference, correlation id, and delivery state only. Directories are `0700` and utterance or queue files are `0600`. Status and log records contain ids, classes, states, sizes, and timings only.

## Redaction and secret handling

Every producer passes through one mandatory `tts.text.sanitize` boundary before persistence, cache lookup, inference, playback metadata, or logging. There is no direct model call that bypasses it. Inside this boundary, secret detection runs first, ordered spoken pattern generalization runs next, and normalized spoken-text validation runs last. Only the resulting generalized redacted text is persisted and used to compute the BMW cache key. Pattern processing changes speech only and never rewrites the original visual notification, question, sign request, or log record.

The rule is default-deny:

- Typed sign and question hooks use fixed templates and approved fields. Signing speech can say the operation and file count. Raw request, job, and commit ids become generic words or are skipped. It never speaks paths, diffs, signatures, key material, commit bodies, or signer output.
- Owner questions use the stored question and option labels only after redaction. Internal ids and decisions are safe metadata. Arbitrary state attached to a question is not spoken.
- Generic notify speech is opt-in per event class. Unknown fields and unknown producers are rejected.
- Requests marked sensitive and traffic from key, credential, authentication, environment, or secret-bearing sessions are refused.
- Control characters, model instruction tags, URLs with credentials, and shell or prompt control sequences are removed. User text cannot inject S2 prosody instructions. Prosody comes only from the selected server-side voice profile.
- Bearer values, password or token assignments, private-key markers, connection credentials, and long high-entropy tokens are replaced by the spoken words `redacted value`. If detection is uncertain, the whole request is refused rather than approximated.
- Errors and logs identify the rejected rule and request id. They never quote the original or redacted utterance.

Redaction tests include secrets at the beginning, middle, and end of text, multiline key material, encoded credential forms, instruction-tag injection, and empty output after sanitization. A separate test asserts that rejected text appears in no queue file, log, cache key input, model request, or player metadata.

## Speech cache

The cache key is BMW-512 in BASE32 over a canonical byte sequence containing:

- normalized redacted text
- a canonical voice profile containing voice id, reference-audio BMW checksum, language, speed, and prosody settings
- backend id, model revision, output format, sample rate, and channel layout

Thus the key changes when either text or voice changes, and a runtime upgrade cannot silently reuse incompatible audio. Raw text and reference-audio paths never appear in filenames.

A completed stream is written to a temporary owner-only file and atomically renamed to `<bmw-checksum>.audio`. Its public native reference is the same checksum with the `tts.` prefix. Incomplete or cancelled streams are removed. Concurrent misses for one key share one render through a single-flight table, and all requesters subscribe to that render's reference. Cache hits go directly to the dedicated player and need neither GPU nor inference server.

The cache index stores only reference, byte count, format, creation and last-use ntime, successful play count, pinned state, and a content BMW checksum for integrity verification. Requester subscriptions are separate from cache metadata. A completed segmented message is self-contained audio, so later pruning of its component segments cannot break its reference.

The cache has one AMOS-user-configured total byte budget. Unpinned maximum age depends on entry size through ordered native size bands: small fixed phrases live longest, medium renders expire sooner, and large renders have the shortest lifetime. Age is measured from completion, with last-use ntime retained for least-recently-used eviction rather than extending maximum age. Playback increments a use counter for telemetry only, not as an expiry limit.

When total size would exceed the budget, eligible unpinned entries are pruned by least recent use until the completed entry fits. Entries also become eligible when their size-dependent maximum age expires. Pruning waits for active playback and pending ready notices, and removes cache audio and ready state together. Preparing the same content later recreates the same deterministic reference. The AMOS user can disable caching per request, which produces a single-use non-persisted render reference that expires after its final playback.

Pinned UI phrases, fixed workflow prompts, signing phrases, status words, and explicitly pinned notification segments are exempt from age and budget-driven pruning. They count toward physical usage, so a pin that would leave no safe room for operation is refused rather than causing silent eviction of other pinned phrases. Pin changes and cache pruning are logged by reference, size band, and reason only. Cache work and age checks use `base.interval.next`, never a fixed maintenance timer. Cached audio receives the same secret handling as queue files because spoken output can still reveal the redacted source content.

## Licensing

The S2-Pro model card and its [current `LICENSE.md`](https://huggingface.co/fishaudio/s2-pro/blob/main/LICENSE.md), checked on 2026-12-22, apply the Fish Audio Research License last updated 2026-03-07. The fish-speech repository's newer community license explicitly says that S2-Pro weights remain under this research license, so the repository license must not be substituted for the weight license.

For the AMOS user's personal, hobbyist, evaluation, testing, academic, or scientific use, the license grants a royalty-free, worldwide, non-exclusive right to use, reproduce, modify, distribute, and create derivative works of the materials for research or non-commercial purposes. The AMOS user confirmed that personal, research, and non-commercial use is the intended scope on every AMOS-user-controlled host. The AMOS user owns generated audio outputs to the extent permitted by applicable law. Any commercial purpose, including business-internal use, requires a separate written Fish Audio license.

Distribution or making a product or service using the materials available carries attribution duties: provide the license, retain its copyright notice, and prominently display `Built with Fish Audio`. Use and outputs must follow applicable law and Fish Audio's Acceptable Use Policy. The materials and outputs must not create or improve another foundational generative AI model. These conditions apply to reference-voice and elf-voice expansion as well as the initial notification voice.

Installation must retrieve and display the license accompanying the exact selected S2-Pro revision. The AMOS user accepts that revision before download. A changed license stops reinstallation or upgrade pending renewed acceptance. The design records the license version and BMW checksum, but the fetched license itself remains outside the repository with the model snapshot.

## Model serving and GPU lease

### Installation and runtime

`fetch-files` gains an S2-Pro installation recipe driven by native p7 manifest fields. The user explicitly starts installation and accepts the model terms. The recipe downloads the complete pinned model snapshot, its model card, and its current `LICENSE.md` through the existing fetch-files path. Files land outside the repository in the configured model directory. Weights, reference voices, generated audio, and downloaded license copies are never added to the repository.

The manifest records the upstream revision and BMW-512 checksums of received files. Installation refuses missing, changed, or unverified files. A later install rereads the current license and presents any changed license checksum to the AMOS user for acceptance before enabling the runtime. SGLang-Omni, DAC dependencies, the fallback voice, and their licenses are checked separately.

`tts.init_code` resolves the configured virtual environment, server executable, model root, voice directory, cache root, `mpv`, and Pulse configuration before `root.drop_privs`. It creates and verifies required directories and ownership with real filesystem calls. The SGLang server and player run only as the unprivileged zenka user.

### Spawn and release

`tts.spawn_inference_server` follows the coding and whisper lifecycle, using `stream_child.start` with list-form arguments, a new process group, raw nonblocking pipes, child pid reporting, an instance pid file, and typed stop and reap intervals. The server binds to loopback only. Its allowed local-media root is the AMOS user-only voice directory, and callers cannot supply arbitrary reference paths.

A single-spawn guard covers the lease reply, manual retry, crash recovery, and deferred startup paths. Readiness requires both a live process and a successful health probe. Startup output is filtered without logging request text. Unexpected exit cancels active inference, releases resources, and selects fallback for eligible requests.

The models lease registry adds owner `tts` to acquisition, release, waiting, handover, and state handling. Each host has its own models lease domain. Ordinary and background TTS requests are idle-only, like embedding backfill, and never preempt coding, invoke-web, whisper, or embeddings.

Urgent user-blocking speech and work-critical failure speech have an additional `urgent-shared` admission mode. This mode can run S2-Pro in parallel with another GPU user without acquiring its exclusive lease or asking it to unload. Models measures live free VRAM and admits the request only when the complete measured TTS peak fits with the configured safety margin. The measurement covers model weights, codec, runtime contexts, activations, streaming buffers, and startup peaks. Models tracks the admitted TTS reservation in subsequent admission decisions until release.

Urgent-shared admission never evicts, pauses, unloads, or queues behind a running job, and it never changes the current exclusive holder. If free VRAM is insufficient or measurement is unavailable or untrustworthy, admission is refused and urgent speech uses the CPU fallback. A warm TTS server can accept the urgent request immediately. A cold shared start proceeds only within the urgent request's deadline, with CPU fallback if it cannot become ready in time.

Backend selection is:

1. Resolve a ready reference to its cached audio. `tts.play` and `p7_speak_play` never render the text again while that entry is ready.
2. For an uncached say-now request, use warm S2-Pro if this instance holds the lease and the model is ready.
3. For a deferred prepare request, schedule the requested profile on the shared render stack. Known background phrases use idle CPU rendering. An S2-Pro prepare can wait for an idle-only lease, while a CPU prepare needs no GPU.
4. For an uncached urgent say-now request, try `urgent-shared` admission first. Use warm S2-Pro immediately or a cold shared start only if it can meet the request deadline. Refusal or insufficient free VRAM selects the CPU fallback without evicting or waiting for another GPU job.
5. For other uncached say-now requests, request an idle-only lease. If S2 is cold, start loading it for subsequent requests. If no lease or insufficient VRAM is available, use the small CPU voice immediately. Ordinary speech with a short remaining deadline may wait for a warm S2 server, then falls back when its deadline expires.
6. If neither requested backend nor fallback is healthy, retain user-blocking requests for explicit retry and return a visible error. Deferred renders enter `failed` and notify every requester by its delivery route or the notify list. Ordinary say-now speech fails back to its visual notification.

While S2 work is active, the zenka renews its ordinary lease or urgent-shared reservation through schedules from `base.interval.next`. Loss of an ordinary lease stops new exclusive-mode requests. Loss of a shared reservation stops new shared work and triggers safe teardown without touching the other holder. After the configured idle rhythm with no queued or active S2 work, the zenka stops the process group, confirms teardown, then calls `models.gpu-lease-release tts`, which releases either admission mode and clears its VRAM reservation. Every completion, cancellation, spawn failure, crash path, mute flush, and shutdown converges on the same release routine.

### CPU fallback

The fallback is a separately installed small local CPU voice, initially a Piper-class voice selected during installation. It receives only the same redacted text and runs through `stream_child` with bounded input and output. Its voice id and model revision participate in the cache key. Fallback output is marked in status so latency tests cannot confuse it with S2-Pro.

The fallback must not require network access, a GPU lease, or a persistent service. Its installation profile includes supported languages and measured real-time behavior. An unsupported language produces a visible error or a configured neutral spoken alert, never silently substituted gibberish.

## Streaming playback and latency

The SGLang adapter requests raw PCM streaming and validates the negotiated sample rate, sample width, and channel count against the installation profile. The dedicated `mpv` audio-only child reads that PCM stream from stdin with matching raw-audio parameters. Existing mpv Pulse selection logic selects the configured local server. All writes are nonblocking and bounded.

WAV responses and cache files use the same player but a file-input path. Player commands use its private IPC socket. Enabling mute stops both player and inference. Audio device failure releases the current request and preserves the visual notification path.

Record these monotonic `base.ntime` stamps per request:

- `queued`
- `backend_selected`
- `lease_granted`, when applicable
- `server_ready`, when applicable
- `request_sent`
- `first_response_byte`
- `first_pcm_chunk`
- `first_player_write`
- `first_player_progress`
- `playback_end`

The primary latency metric is `first_player_progress - request_sent` for warm uncached S2 speech. Player progress is the observable local playback proxy. A live audio check also confirms actual sound at the selected output because a process write alone does not prove audibility.

Initial targets for a short AMOS-user-notification phrase, measured over at least 30 samples after warmup:

- cache hit or completed pre-render: p95 at or below 0.13 seconds from play submission to first player progress
- warm S2-Pro with a prepared voice: p95 at or below 1.3 seconds from request send to first player progress
- sustained generation: real-time factor below 1.0 on the supported local GPU profile

Cold model load, GPU handover, deferred rendering, CPU pre-rendering, and fallback are reported as separate distributions. Prepare calls measure immediate acknowledgement latency and full `queued` to `ready` render latency separately from playback latency. `tts.status` retains aggregate p50, p95, maximum, sample count, dedupe-hit count, pre-render hit count, underruns, and fallback count without utterance text. The first live benchmark establishes hardware-specific budgets and may tighten these targets, but must not hide queueing time by starting measurement at first response byte.

## Notification hooks

Extend `events.notify.send` targets with `speech`. An event can select `notify speech`, and the existing popup or ticker path remains independent. The event's class must be on the speech allowlist. Quiet hours and do-not-disturb policy are shared with notify so visual and speech behavior do not acquire divergent schedules.

Quiet hours and notify do-not-disturb have a separate AMOS-user-enabled speech override for each message class. Work-relevant classes such as signing, failures, and AMOS user questions may speak during quiet hours or do-not-disturb only when their own override is enabled. Overrides default to off. Low-value classes, including media-availability notices such as a newly available podcast, can never override quiet hours or do-not-disturb and have no enableable override setting.

`tts.mute` remains a global playback mute and overrides every class exception. The visual sign prompt, failure notice, pending question, and low-value notification remain active regardless of speech policy. While held, ordinary notifications expire at their deadlines. User-blocking requests remain queued and are spoken when speech becomes allowed, unless their source has meanwhile been answered or resolved.

First producers:

- `coding.sign_queue.step_entry`, on its single transition to `signing`, emits `kind=sign-request`, `priority=user-blocking`, the stable entry id, operation, and file count. It emits resolution when signing leaves the pending state.
- `protocol-7-menu.pending-save`, when a genuinely new pending question appears, emits `kind=user-question`, `priority=user-blocking`, the question id, approved question fields, and option labels. Answering or deleting the question cancels its queued speech.

Both hooks are asynchronous cube sends with failure handling that does not block the signing or question workflow. The cube routes to `tts.speak-event`, starting the on-demand zenka when needed. Duplicate delivery is harmless through the dedupe key. Fixed sign-request phrases and workflow-question prompts also join the pinned CPU pre-render set, leaving only approved variable slots for on-demand rendering.

### Segmented notification templates

Recurring notify messages join the render set as templates rather than unrelated full strings. Each approved template is a native p7 ordered list of fixed segments and typed variable slots. Fixed segments receive their own BMW render references and enter the CPU pre-render queue. Variable slots cover names, numbers, and ntime spans. Slot values are validated and redacted independently before their own render lookup, so a safe fixed prefix never causes unreviewed variable text to bypass the mandatory sanitizer.

A privacy-safe history learner scans notify history for repeated message shapes after removing secret-bearing classes and normalizing approved slots. It keeps native counts keyed by a BMW template id and stores no additional raw message corpus. Shapes crossing the configured recurrence threshold enter the learned template list and feed fixed segments into the background pre-render queue. `tts-template-scan` controls its idle schedule through `base.interval.next`. A template is demoted after disuse, and its learned segments become ordinary unpinned cache entries. Explicit UI and workflow templates stay pinned.

Repeated slot vocabularies are pre-rendered per voice and model as well: authorized zenka names, generic host labels, numbers 0 through 99, duration and quantity units, joining words, and ntime-span components. A number outside the prepared range or an unknown name becomes an on-demand slot render. An ntime span is assembled from number, unit, and joining segments where possible. Consequently, a message whose fixed segments and all slot values are cached needs no new inference at all.

For playback, the composer resolves the ordered fixed and slot references, normalizes them to the same PCM format, and joins them with short equal-power cross-fades at configured natural-pause boundaries. Segment leading and trailing silence is normalized to avoid clipped words or unnaturally long gaps. The parent message has the same deterministic full-text BMW reference as an equivalent one-pass render. Its completed audio is stored as one self-contained cache entry, with an optional native segment manifest for diagnostics and reuse. A parent reference therefore remains playable after session end even if its component segments are later pruned.

A missing slot reference triggers only that slot's render. When the whole parent uses the CPU profile, immediate notification playback reuses its cached CPU segments and renders only the missing part. Mixed backends or voice profiles are never joined into one utterance. Every segment must belong to the parent's resolved voice, backend model revision, sample layout, and redaction policy.

### Spoken pattern templates

Spoken pattern templates define how each message pattern is generalized for speech. They are native p7 configuration like the other template data, evaluated in explicit AMOS-user-controlled order, with the first matching rule winning. A rule contains literal fixed fragments, typed captures, and an ordered list of `skip`, `say`, or `slot` actions. This avoids arbitrary pattern code and makes every transformation reviewable.

Rules cover raw ids, BMW and other checksums, job and commit ids, ntime BASE32 stamps, paths, and long numbers. Depending on the message's safe semantics, the action either omits the value or replaces it with fixed generic words. Examples include `a signing job`, `commit ready`, `three files`, and `a moment ago`. Counts become spoken number slots only when their numeric meaning is validated. Paths and opaque identifiers are not read aloud. Relative-time wording is derived from the event timestamp, and entries containing it expire soon enough to be generalized again rather than played with stale timing.

Pattern generalization is part of redaction and runs after secret detection but before normalized text reaches the BMW cache-key function. Raw captures never enter persistence, render metadata, cache keys, or logs. Different raw messages that reduce to the same safe spoken text therefore receive the same reference, render once, and play from cache. Their visual messages remain distinct and unchanged.

The AMOS user can edit, reorder, enable, disable, and test rules. Zenki and LLMs can extend the ordered rule set through a validated native-config interface using the same literal-fragment and typed-capture grammar. A contributor's rules are scoped to its authorized message namespace. Global rules, broader scopes, and changes to AMOS-user-pinned order require AMOS user authorization. Every extension is checked against representative match, non-match, and secret-bearing examples before activation. An unmatched or ambiguous message falls back to the ordinary default-deny sanitizer, never to reading every field aloud.

Common generalized outcomes join the CPU pre-render set as fixed text. The history learner counts their safe pattern ids and generalized outputs, so recurring messages populate the cache without learning or retaining the removed identifiers. Spoken pattern generalization happens before segmented-template selection. Fixed pattern text and approved count, name, unit, or relative-time slots then reuse the segmented cache and slot vocabularies, leaving most recurring notifications with no new text to render.

Later, each authorized elf receives a configured voice id mapping to a consented built-in or reference voice. The caller supplies only its elf identity. The `tts` zenka resolves the voice profile, preventing arbitrary reference paths and unauthorized voice selection. Per-elf rate limits, priorities, and quiet policy apply before model invocation.

## Remote hosts and presence

Phase one of remote support renders and plays on the host where the AMOS user is present. Every participating host can run its own on-demand `tts` zenka and local `mpv`. GPU acquisition uses that host's local models zenka. No audio crosses the p7 link in this phase.

Cube presence gains an audio-capability registration associated with a live interactive AMOS user session and a generic host id. Registration includes host id, tts route, output capabilities, and last explicit AMOS user activity. The `tts` connection itself does not count as AMOS user presence. Presence snapshots and gone notifications include this capability so selection closes the same subscription race as current user presence.

The speaking target is a short lease held by one `{ session, host }` pair. The first eligible AMOS user interaction acquires it, and each subsequent interaction in that session renews it through a seconds-scale delay from `base.interval.next` with `tts-target-lease`. A fast chat therefore keeps the same playback host and conversational context instead of bouncing between simultaneously present sessions.

Other sessions with speech requests join a first-come contender queue but do not steal the active lease. When the lease lapses, the next eligible requester receives its slot and establishes its own interaction-renewed lease. Presence loss ends the lease immediately, stops playback on the old host, and retains eligible requests for the next leaseholder. Ambiguous initial presence holds speech until one eligible interaction establishes a target. Playback never goes to several hosts at once. `tts.status` exposes the current target as a generic host id, safe session class, and remaining lease state without revealing conversational content.

The request routed to the selected host contains redacted text only. The originating host never forwards signing payloads, reference audio, secrets, or unredacted event state. If that host lacks a requested reference, it receives the canonical redacted render specification and deterministically prepares the same reference locally before playback. Cache readiness is host-local, while reference identity and requester completion semantics remain stable across sessions and hosts.

A later phase may instead stream audio over the authenticated encrypted p7 link. That phase requires bounded native p7 audio frames, stream and sequence ids, chunk integrity checksums, backpressure, cancellation on presence loss, and receiver-side mute. It must reuse the existing p7 session security and must not log PCM. The receiving host still owns final audio-device selection. This phase is deferred until local presence routing and latency are proven.

## Delivery phases and tests

### Phase 1: deferred render stack, references, redaction, and CPU playback [ built ]

Status: built according to `data/scratchpad/claude-tts-phase1-report.txt`, unsigned and uncommitted. Its stub suite reports 160 passed and 0 failed on local Perl and floor Perl 5.32.1, with `bin/format-code -c src/tts.*` reporting every module syntax valid. Live-zenka checks remain pending as listed in that report.

Implemented scope: the on-demand zenka skeleton, native request contract, separate render and playback queues, deterministic references, requester subscriptions, content dedupe, `tts.speak`, `tts.prepare`, `tts.play`, and `tts.status` cube commands, the female elf-like default voice profile and voice-swap commands, redaction, total-budget and size-age cache lifetime, CPU fallback, idle pre-rendering, and the dedicated audio-only mpv child. The report lists the MCP tool bridge, coding ready-event command, cube caller identity and access integration, and live-zenka validation as external integration work.

Tests:

- Pure redaction and canonical-cache-key vectors, including the secret and instruction-injection corpus.
- Render and playback ordering, priority elevation, user-blocking preemption, cancellation, overflow, expiry, and mute behavior with a fake clock.
- Identical submissions from Claude, Kimi, coding, and two ordinary zenki render once, return one reference, and notify every requester through its own cube, task-event, or MCP path.
- Priority and requester changes do not alter the reference, while text, voice, reference audio, model revision, and audio format changes do alter it.
- Prepare returns before rendering finishes, speak returns only when playback starts, play attaches to pending and ready references, and caller disconnect does not cancel accepted work.
- Ended zenka, coding-task, Claude, and Kimi sessions leave references playable. Ready notices for absent requesters reach the notify list exactly once and contain no text.
- Total byte-budget enforcement, size-band ages proving small phrases outlive large renders, least-recently-used pressure eviction, active-playback protection, pinned phrase exemption, deterministic regeneration after pruning, and `reference unavailable` behavior.
- Voice profiles require a built-in match or documented consent. The default is female and elf-like where possible, swapping it changes only future cache keys, and old references retain their original voice.
- Atomic cache completion, single-flight misses, corrupted-entry rejection, and self-contained playback after component pruning.
- Known UI prompts, workflow questions, sign phrases, and status words pre-render during CPU idle time, are interrupted by say-now work, resume safely, and later play without inference.
- Fallback streaming with chunked and delayed input, player backpressure, cancellation, and device errors.
- Live zenka checks for pre-drop initialization, `CORE::stat` results, directory and file modes, actual mpv child ownership, Pulse selection, MCP notification delivery, and audible playback of a prepared reference after its requester exits.

### Phase 2: S2-Pro serving and shared GPU lease

Add the fetch-files recipe, license gate, SGLang process lifecycle, streaming adapter, models lease owner, idle-only ordinary admission, measured urgent-shared admission, idle release, and ntime latency measurements.

Tests:

- Installation manifest completeness and BMW verification with a local fixture, changed-license refusal, and confirmation that weights stay outside the repository.
- Spawn guard, health readiness, exec failure, crash, stop, reap, orphan handling, and loopback-only binding.
- Ordinary lease grant, refusal, renewal loss, idle release, and handover with coding and acquire owners represented in models integration tests.
- Urgent-shared admission uses the full measured peak and safety margin, reserves VRAM for later admission decisions, runs beside another holder, and sends no eviction, unload, pause, or handover request to that holder.
- Insufficient or untrustworthy free-VRAM measurement and slow cold shared startup select CPU fallback. Reservation renewal, release, crash, and idle teardown clear shared state without altering the other holder.
- Warm and cold server selection, deferred S2 prepare, missing fallback, and cache-only operation without a GPU.
- Shared renders survive backend failure with one failure transition and one safe notice per requester, while retry preserves the reference and subscriptions.
- Streaming chunk integrity, backpressure, cancelled partial renders, cache completion, and no GPU acquisition by baseline CPU pre-rendering.
- Live GPU tests with whisper, embeddings, and a running coding job proving ordinary exclusive residency, urgent parallel admission only with sufficient measured VRAM, no eviction or interruption of the running job, CPU fallback on refusal, and actual VRAM release.
- Live ntime benchmarks of prepare acknowledgement, queued-to-ready rendering, at least 30 warm cache-miss phrases, and 30 cache or pre-render hits, with audible-output confirmation and separate urgent-shared and fallback metrics.

### Phase 3: sign requests, AMOS user questions, spoken patterns, and segmented notify speech

Add typed producers, the `speech` event target, shared quiet and do-not-disturb behavior with per-class work overrides and low-value prohibition, source-resolution cancellation, ordered spoken pattern templates, learned notification templates, fixed-segment pre-rendering, slot vocabularies, and the PCM segment composer.

Tests:

- Exactly one user-blocking request on entry to signing and no duplicate on repeated queue polling.
- Exactly one request for a new pending question and none for an already answered question.
- Sign and question fixtures proving that paths, diffs, signatures, keys, and arbitrary attached state never reach speech.
- Fixed sign phrases and workflow prompts are pinned and pre-rendered, while file counts, names, and option labels are validated as slots.
- Ordered first-match spoken patterns skip or generalize raw ids, checksums, job and commit ids, ntime BASE32 stamps, paths, and long numbers into fixtures including `a signing job`, `commit ready`, `three files`, and `a moment ago`.
- Generalization runs after secret detection and before BMW cache-key computation. Distinct raw messages with the same generalized speech share one reference and one render, while their visual text remains unchanged.
- Raw captures never reach queue state, logs, cache keys, or model input. Unmatched and ambiguous patterns fail closed, and relative-time entries expire instead of becoming stale.
- AMOS user edits change matching order as configured. Zenka and LLM extensions stay within authorized namespaces, require valid match and non-match examples, and cannot activate broader or secret-preserving rules without AMOS user authorization.
- Generalized fixed outcomes enter CPU pre-rendering and feed segmented-template selection, so recurring messages play entirely from cache.
- Repeated notify shapes are learned without retaining a new raw-text corpus or removed identifiers, enter the pre-render queue at the recurrence threshold, and are demoted after disuse.
- Secret-bearing history classes and slot values are refused, and fixed templates cannot carry an unredacted slot into inference or playback.
- Fixed segments and numbers 0 through 99, authorized zenka names, generic host labels, units, joining words, and ntime-span components reuse cached references. Unknown values render only the missing slot.
- A fully covered message performs no inference, a partly covered message renders only uncovered slots, and mixed voice or model references are refused.
- Segment joining preserves words and loudness, applies natural-pause cross-fades, and produces the same deterministic parent reference as one-pass text.
- Parent playback remains valid after requester exit and component pruning. Repeated full messages from different requesters share one parent render and reference.
- Popup and ticker delivery continues when tts is absent, muted, busy, or fails.
- Signing, failure, and user-question classes remain held by default, speak during quiet hours and do-not-disturb only after their own override is enabled, and remain independent of one another's settings.
- Low-value media-availability classes have no effective override and stay held even when work-class overrides are enabled. Global mute suppresses every class, and visual delivery continues.
- Timed do-not-disturb, unmute, expiry, and resolved-user-blocking cancellation.
- Live end-to-end sign prompt, failure, pending question, and low-value recurring notify flows with audible pattern-generalized segmented speech, cache reuse across distinct raw ids, correct per-class quiet behavior, and no effect on signing or answering.

### Phase 4: interaction-leased speaking targets

Add audio-capable presence registration, the short session-and-host target lease, interaction renewal, contender slots, and remote request routing.

Tests:

- Present, gone, unknown, reconnect, duplicate registration, and subscription-race snapshots.
- Initial eligible interaction acquires the target, repeated interactions renew it through `base.interval.next`, and a fast chat remains on one host with stable context.
- Competing requests wait in first-come order without stealing the target, receive their slots after lease lapse, and cannot create simultaneous playback on multiple hosts.
- Presence loss ends the lease immediately, stops playback, and retains eligible requests. Ambiguous initial presence and tts-only connections cannot acquire a target.
- Requests contain redacted text only and unauthorized host routes are refused.
- A reference missing on the selected host is deterministically re-prepared there, keeps its requester completion semantics, and remains playable after the originating session ends.
- Live two-host test using generic host aliases, proving lease renewal during active chat, target transfer after lapse, and sound only at the current leaseholder's local output.

### Phase 5: speaker mediation, zenka voices, and optional p7 audio streaming

Enable speaker claims and summarization for model-caused zenka requests, direct speech for unclaimed requests, and per-elf voice mappings using the default or consented voice profiles. Independently prototype p7-link audio streaming after the local remote-host phase passes.

Tests:

- Every zenka can submit technically valid speech, while priority, voice selection, redaction, and class policy remain enforced.
- Claude, Kimi, coding, and another responsible agent can claim only eligible model-caused requests, receive safe context, and renew claims through `base.interval.next`.
- While claimed, original speech stays before rendering and only a still-relevant, newly redacted summary is spoken. Suppress, escalate, defer, stale-condition, and duplicate-cause outcomes behave as specified.
- Unclaimed requests speak directly after the speaker-claim wait, and a lapsed claim releases the original for direct speech without losing its deadline or class policy.
- Elf identity to voice authorization, forbidden reference paths, rate limits, and priority restrictions.
- Voice-cache separation and consistent voice across reconnects and default-voice swaps.
- Audio-frame ordering, integrity, backpressure, cancellation, mute, and presence loss.
- Encrypted-link integration and confirmation that PCM never enters logs.
- Live model-action test proving a responsible speaker summarizes several zenka requests once, plus live direct speech when no speaker claims and conversational latency and interruption tests for each enabled voice.

### Phase 6: network-kitten avatars and vision-ranked selection

Add deterministic network-kitten candidate generation through `invoke-model`, small and large asset derivation, native candidate and score records, independent `lm-vision.analyze_image` assertions, `vision-batch` orchestration, ranked alternatives, AMOS user override and pinning, and notify and viewer voice pairing. Run this phase after or alongside Phase 5.

Tests:

- Every non-elf zenka receives a kitten and every elf retains its own look. Repeated name checksums produce the same base seed and traits, different zenka names produce different candidate sequences, and all candidates use one versioned style.
- Candidate generation through `invoke-model` occurs once per candidate, cached masters produce both sizes without another render, and playback performs no image inference.
- Small-clarity, shared-style, distinctness, artifact-free, kitten-presence, and notification-suitability criteria each issue an independent assertion for every candidate, with no use of the shared-response lm-vision batch path.
- True, false, and unknown answers map correctly to native scores. Unknown required assertions cannot auto-select, bounded retries use `base.interval.next`, hard gates reject unsuitable candidates, and ranking follows configured weights.
- `vision-batch` cancellation, resume, per-job collection, and partial failure preserve independent candidate and assertion results in native records.
- The best fully scored candidate becomes the starting avatar, ranked alternatives persist with scores and model and template revisions, and AMOS user override or pin survives rerenders and automatic selection.
- Explicit rerender keeps the current avatar active until a replacement is selected, and selected assets, alternatives, and overrides survive restart and presence-host changes.
- Notify icons show the small origin avatar and the viewer shows the large one during direct speech. Speaker-mediated playback keeps the origin kitten with a speaker indicator and the responsible voice, while elves use their own look.
- Missing avatar assets retain existing visual behavior and never delay or fail audio.
- Live image-model and lm-vision test using generic zenka names, checking actual small-icon readability, set coherence, distinctness, artifact detection, AMOS user override, and visible notify and viewer pairing during speech.

## Owner decisions

1. **License scope:** personal, research, and non-commercial use is approved on every AMOS-user-controlled host. Commercial use remains outside this deployment's license scope.
2. **Default voice:** use a female, elf-like built-in or consented reference voice where possible. `tts.voices` lists choices and `tts.voice <voice-id>` changes the default for future renders. Existing references retain their original voice.
3. **Quiet policy:** overrides are independent per message class. AMOS-user-enabled work-relevant classes such as signing, failures, and AMOS user questions may speak during quiet hours or do-not-disturb. Low-value classes such as media availability never do. Global mute still wins.
4. **GPU policy:** urgent speech may use `urgent-shared` admission in parallel with other GPU users when measured free VRAM is sufficient. It never evicts or interrupts a running job. Refusal or inadequate VRAM selects CPU fallback. Ordinary and background rendering remain idle-only.
5. **Cache policy:** enforce a total byte budget and size-dependent maximum ages. Small phrases live longest and large renders expire sooner. Pinned phrases are exempt from age and budget-driven pruning.
6. **Speaking target:** one session and host holds a short interaction-renewed lease using `base.interval.next`. Fast interaction keeps context stable. On lapse or presence loss, queued requesters receive their slots in order.
7. **Speaker policy:** every zenka may technically speak. Model-caused requests go to the causing model or another responsible agent for reaction and summarization. Only a still-relevant summary is spoken while a speaker claim is active. A zenka speaks directly only when no speaker claims its request.

#,,.,,.,,,,.,,.,.,,,.,...,..,,,,,,..,,...,,,.,..,,...,...,,..,.,.,,,,,,,.,,.,,
#YXSWA5MH36ZZ2Z2MQV33T7H7QBTGEN6XAQYMIJVXLLIQGDCYORLIZ5AJHQLUUPO2PGJKSUO53RNHG
#\\\|BJT4I7JNZQTZNQYRXGCWXTRFWTLNUAV6T65RF2PH3ZW5WKK2ZTZ \ / AMOS7 \ YOURUM ::
#\[7]YFKCMG6D74DM7PYWEXZSIJSKI5CLMOGY2GRYSBLT3T7GDOZXLKDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
