# canary forensics : credentials, logins, links and files

design only, 2026-12-22. a canary has no legitimate use. its use proves
exposure, and a unique canary per placement identifies the exposed place.
this continues the honey-pot origin of protocol-7 without putting real
placements, host names, values or keys in the repository.

## 1. existing mechanisms to build on

- **cred-mesh** : `cred-mesh.register` stores holder, consumers, type and
  sensitivity. `cred-mesh.resolve` gets the authenticated caller from cube's
  `source_zenka` alias and calls `cred-mesh.consumer_check`. the holder,
  listed consumers and live grants are the current access paths. C4 is built:
  the key-holder child seals values with chacha20-poly1305, binds the seal to
  the slot and supplies keyed BMW checks. `store.local` opens the sealed
  value only during resolution. refusals already append to an owner-only
  audit log without logging values.
- **cube authentication** : `base.handler.auth` owns the session transition,
  while `plugin.auth.pwd`, `plugin.auth.auth-keypair` and `plugin.auth.unix`
  parse the claimed identity. `base.session.register_authenticated` is the
  success boundary. TCP accept records socket peer address and port on the
  session handle. unix authentication has the peer uid. keypair
  authentication already uses those peer facts for TOFU decisions.
- **presence and notification** : `cube.cmd.subscribe-presence` supplies a
  race-free present, gone or unknown snapshot and `cube.presence.notify`
  sends gone notices. `events.notify.send` reaches notify and interactive
  sessions. `notify.cmd.cue` supplies popup, alert sound and a persistent
  held list during do-not-disturb. `base.zenka.push` demonstrates deferred
  delivery, but new canary retry timing must use `base.interval.next`.
- **httpd and proxy** : `httpd.request_handler` has method, decoded URI,
  host, headers, request time and socket peer before dispatch.
  `httpd.determine_host` selects a configured vhost or a default fallback.
  `proxy.log.visit` is a per-domain summary of exit and outcome. it rewrites
  yaml and has neither client address nor user agent, so it is useful
  correlation evidence but not the canary hit journal.
- **n7fs** : immutable content is addressed by AMOS and BMW paths. holders
  have private registries, sealed replicas, receipts and checked maps.
  `AMOS7::N7FS::Holder` centralizes local and receiver reads, ranged reads,
  downloads and verification. `AMOS7::N7FS::Store` and `N7FS::Seal` contain
  the local content-open paths. placement, relay, scrub and integrity checks
  can also read bytes and therefore need explicit maintenance classification.
- **forensics** : the existing zenka writes investigation and report records
  under its var directory. its bounded sweep slices are the model for keeping
  event-loop responsiveness. a canary hit must not start a scan, an
  investigation or any other blocking work in the detector.

## 2. common model

### 2.1 identity and generation

A canary id is a native dotted id:

```
canary.<kind>.<base32-random>
```

`kind` is `slot`, `login`, `link` or `file`. generation obtains at least 32
random bytes from `base.prng.bytes`, encodes them with the native base32
routines and checks uniqueness against the private registry. ids are never
sequential and are never reused. event ids use the native id machinery with a
per-forensics-instance prefix and monotonic sequence.

Every stored record, manifest and journal frame uses native p7 configuration
encoding. BMW-512 BASE32 checksums cover canonical record bytes. canary
values, key material, URLs and placement locators do not appear in ordinary
logs or in the repository.

Generation and placement are one authenticated owner operation:

1. read a placeholder template and the requested private placement label
2. generate a fresh id and fresh material through `base.prng`
3. register the public mechanism metadata with only the canary id and kind
4. write the private placement record before exposing the canary
5. deploy the fake value, public login key, URL route or file
6. verify the mechanism without resolving or reading it as a user would
7. append a `placed` lifecycle record with the placement version

A failed deployment removes only the new, unexposed mechanism state. the
private lifecycle record remains. no generation command prints the secret or
private key to a terminal log.

### 2.2 private placement registry

The default is an owner-only store outside the repository:

```
/var/protocol-7/forensics/canary-private/
```

The directory is `0700`, its files are `0600`, and only the forensics service
identity and authenticated owner commands may read or change them. an owner
may instead configure an owner-only file below `~/.n/private-notes`. the
implementation then uses a pre-drop privileged accessor to open it and never
copies it into a world-readable runtime path.

The repository contains only placeholder templates such as:

```
canary.template.kind = slot
canary.template.id = <generated-at-placement>
canary.template.slot = <generic-slot-name>
canary.template.type = basic-auth
canary.template.value = <generated-at-placement>
canary.template.consumers =
```

A private placement record has this shape:

```
placement.<canary-id>.kind = slot
placement.<canary-id>.label = <private-placement-label>
placement.<canary-id>.host_label = <generic-host-label>
placement.<canary-id>.locator = <private-slot-or-path-or-url>
placement.<canary-id>.version = <native-version>
placement.<canary-id>.state = active
placement.<canary-id>.placed = <ntime-b32>
placement.<canary-id>.expected_sources = <private-scanner-labels>
```

The cred-mesh registry and httpd or n7fs public metadata contain the canary
id, not the placement label or locator. the detector resolves id to placement
only inside the private forensics boundary. `generic-host-label` is an owner
chosen label such as `host-a`, never a discovered public host name.

### 2.3 hit path and non-interference

Each detector performs only fixed, small synchronous work:

1. recognize the exact canary and copy safe observation fields
2. allocate an event id and stamp `base.ntime`
3. enqueue the fixed-shape event to the local asynchronous forensic writer
4. return the ordinary precomputed refusal or response

It does not wait for cube, forensics, notify, tts, dns, a process launch, disk
I/O or a network request. it adds no sleep, queue admission delay, connection
throttle or authentication penalty. a failing or absent alarm receiver does
not change the response. the ordinary proxy, authentication, httpd and n7fs
paths remain available to other users.

The forensic writer is asynchronous and appends every hit. notification rate
limiting never drops, merges or rewrites hit records. queue capacity and
writer lag are monitored independently. saturation raises a capacity alert
and a visible evidence-gap record rather than applying backpressure to the
triggering service. a deployment is not considered healthy with an
unexplained evidence gap.

### 2.4 append-only forensic record

Hits live under the private forensics directory in date-partitioned
append-only native record streams. files are opened append-only with mode
`0600`; there is no read-modify-write summary file in the evidence path.
Every frame contains its BMW-512 checksum and the previous frame's checksum,
forming a local tamper-evident chain. lifecycle and disposition changes are
new frames, never edits to an earlier frame.

Each hit resolves `canary id -> placement` and records:

- `event_id`, `canary_id`, `kind`, `placement_version`
- private placement label and generic host label
- observation ntime and append ntime
- detector zenka or n7fs component and local session or connection id
- claimed or authenticated user where available, auth method and outcome
- socket peer address and port, link type, or unix peer uid
- HTTP method, vhost label, canary path id and bounded sanitized user agent
- n7fs holder label, operation, object address and process pid, uid or
  executable label where the operating system supplies them
- `test`, `expected_scanner` or `unexpected` disposition and its rule id
- BMW checksums of variable-length evidence fields, with raw fields retained
  only in the private record when they are necessary for investigation

Passwords, submitted session tokens, private keys, fake credential values and
file contents are never recorded. public keys and sensitive variable fields
are represented by BMW checksums. source addresses come from the accepted
socket, never a forwarding header. a missing field is explicit rather than
invented.

### 2.5 alarms and presence

The first unexpected hit on a canary sends `warn` with `sound=alert` through
`events.notify.send`, targeting notify and the owner's interactive session.
The visible text contains only kind, generic placement label, source class
and observation time. it never contains a credential, URL, private path or
raw key.

The alarm engine subscribes to owner presence and uses the initial snapshot:

- **present** : send the visual and alert-sound notification immediately
- **gone or unknown** : append to the persistent held alarm list and wait for
  a presence-present notice, without starting an on-demand display or tts
- **do-not-disturb** : retain the existing ticker and held-list behavior
- **delivery failure** : retain the alarm and retry through a typed schedule
  returned by `base.interval.next`

Cube presence currently has gone notices only. phase 1 therefore adds the
symmetrical present notice for an already subscribed owner, using the same
subscriber table and live-session checks. it does not poll or autostart a
zenka. new held-delivery, summary and retry timers use
`base.interval.next` with types `canary-alarm-retry`,
`canary-alarm-summary` and `canary-presence-retry`.

Alarm rate limiting is per canary, not global and never per evidence record.
The first alarm is immediate. later alarms for that canary update a pending
count until the typed alarm rhythm permits one summary with first time, last
time and count. one noisy canary cannot suppress another canary's alarm.

Later, `TTS-ZENKA-FISH-S2.md` gains an allowlisted `canary-alarm` event class.
A selected present interactive session can receive a spoken alert through
`tts.speak-event`, using a fixed redacted template and generic placement
label. speech follows the shared presence, quiet and mute policy. visual and
held delivery remains independent of speech success. raw ids, addresses,
URLs and paths are generalized before rendering.

### 2.6 test mode and false positives

Test mode is explicit per operation and per canary:

- `canary.test-hit <canary-id> <nonce>` creates an expected test window in the
  private registry, then invokes the real detector for that kind
- the hit travels through the same journal and presence path with
  `disposition=self-test` and the nonce's BMW checksum
- the default test notification says `canary self-test` and uses no emergency
  sound, while an owner requested loud test exercises the alert path
- the test asserts the private placement join and required source fields
- expiry and cancellation are lifecycle records and use
  `base.interval.next`, never a literal test timer

Scanners and owner maintenance can fetch links or open files without a leak.
The private placement may name exact expected scanner source ranges and
maintenance operation classes. a matching hit is still journaled, marked
`expected_scanner` or `expected_maintenance`, and given a lower notification
level. an unknown source, wrong operation, expired window or wrong placement
is unexpected. there is no global scanner ignore and no deletion of a false
positive. the owner can append a later disposition with a reason.

Cred-mesh honey resolution has no expected consumer. routine slot listing is
not resolution. n7fs canaries are excluded from automatic placement, relay,
scrub, receipt sampling and garbage-collection readback, so those subsystems
do not create routine hits. an explicitly requested maintenance read is
classified only by its private window.

## 3. canary kinds

### 3.1 cred-mesh honey slots

A honey slot has a realistic type and a fresh high-entropy fake value. its
shape matches the surrounding use, such as basic auth, a bearer token or a
PSK, without copying a real provider credential. every placement has a
unique slot name and value. the value is sealed through the C4 holder with
the slot as associated data. `consumers` is empty and no grant may be issued
for a honey slot.

`cred-mesh.resolve` recognizes honey metadata immediately after registry
lookup and before revoked-state handling, `consumer_check`, `store.local` or
`perform_auth`. every resolve attempt alarms, including holder-local calls,
proxy or transport calls, console calls and calls carrying a purported grant.
It then returns the ordinary `resolve failed` result. the holder never OPENs
or hands out the fake value. there is no caller whose denied resolve is less
suspicious.

Rotation is an owner maintenance operation, not a resolve. it generates a new
canary id and sealed value instead of preserving identity across placements.
UI slot lists show only the generic slot and canary marker to authorized
owners. they never add a reveal action.

### 3.2 honey logins

A honey login consists of a realistic private user record and, where the auth
method needs it, a unique generated keypair. only its public key enters the
server's authorized-remote registry. the private key exists only in the
private decoy placement. no real person or zenka receives the private key or
password.

A shared `canary.auth.observe` hook is called by each auth plugin after it
parses the claimed username and before its normal success decision. password,
keypair and unix paths all participate. the observation contains session id,
auth method, claimed honey username, zenka, socket peer or unix uid, and a BMW
checksum of a presented public key when present. no password or signature is
journaled.

Every attempt on a honey username alarms, whether the supplied credential is
valid, malformed or absent after parsing. the session returns the ordinary
authentication error and never reaches `base.session.register_authenticated`
or link-binding success. the hook adds no verification step, delay or distinct
reply. the honey record has no command grants, so a later integration mistake
still has no authorized capability.

Presence correlation may append the owner's current session snapshot to the
private record, but the attempted session itself is the primary evidence.
TOFU processing must not turn a honey attempt into an approved persistent key.

### 3.3 canary links

Each link is a fresh random URL path on a dedicated canary vhost. the path
contains the generated link token, not a private placement label. a separate
vhost or isolated vhost group is used only for canaries, so normal site
fallbacks cannot accidentally expose one. repository templates use
`<vhost-a>` and `<random-path>` placeholders only.

After `httpd.request_handler` has parsed headers and before normal route
dispatch, an exact host and path lookup invokes `canary.http.observe`. GET,
HEAD and any other method on the exact URL are hits. query strings do not
change identity and are retained only as a private BMW checksum. the observer
records ntime, socket address and port, method, bounded user agent, vhost and
session id.

The server returns a precomputed boring response selected by the private
placement template, normally the same small not-found response used by that
vhost. it does not redirect, reveal the canary, contact the destination named
by a fake URL or wait for forensics. a wrong host, wrong path or default-vhost
fallback does not trigger the canary.

`proxy.log.visit` may gain the canary event id as correlation metadata when a
request traversed proxy, but its per-domain summary remains non-authoritative.
The authoritative fetch record is the exact httpd observation.

### 3.4 n7fs canary files

A canary file has realistic decoy content, a fresh id per placement and
ordinary AMOS and BMW content addresses. the private registry maps the id to
its tree name, content address and holder placement. public n7fs metadata
contains only the canary id marker needed by detectors. decoy content never
contains a real credential or private host fact.

Two observation layers are required:

1. **n7fs API** : instrument the common local content open plus holder read,
   range, download and verification entries. the event identifies the
   operation, local or receiver holder, root and content address. a copy is
   caught at its first source read, before bytes are returned.
2. **direct filesystem access** : a non-interposing Linux fanotify listener
   watches marked canary content and tree files for open and access events.
   it uses notification events, never permission events, so the listener
   cannot hold the opener. available pid, uid and executable identity join
   the event. platforms without equivalent observation cannot claim direct
   copy coverage.

Sealed-blob reads count even when the observer cannot decrypt them. copying
ciphertext is still removal of the canary. deployment writes and verification
of a newly written blob use an explicit private placement window. after that
window, any open or copy alarms unless it matches a declared maintenance
window or self-test.

Automatic replication and integrity maintenance exclude canary objects by
category. this keeps the invariant meaningful and avoids hidden routine
traffic. a canary's presence does not reduce retention or verification of
ordinary n7fs objects.

## 4. rotation, retirement and investigation

A hit does not automatically rotate, block a source, kill a session or erase
the canary. those actions would destroy evidence and could give the triggering
party a control lever. the owner investigates the private placement, source,
session and correlated ordinary logs first.

Rotation creates a new canary id, value or keypair, URL and placement version.
It never reuses the old material. deployment of the replacement is verified
before the old placement is retired. the old mechanism stays detect-only
until the owner removes its exposure:

- a retired honey slot still records resolve attempts but returns failure
- a retired honey login remains unauthorized and records attempts until its
  user and public-key records are removed
- a retired link returns its ordinary response and records fetches until the
  route is removed
- a retired n7fs object remains observable until the owner explicitly removes
  that placement through normal n7fs lifecycle tooling

`rotated`, `retired`, `removed`, `disposition_changed` and `test_window`
entries append to the private lifecycle stream. hit and lifecycle history is
not automatically pruned. an owner-requested archive or retention change is
itself recorded and must preserve the BMW chain's verification history.

The existing forensics investigation pipeline may consume a safe reference to
a canary event asynchronously. it must not scan logs or assemble a report in
the hit path. generalized reports name the exposure class and generic
placement only.

## 5. phases and tests

Implementation code targets perl 5.32. each phase runs the existing related
tests plus its new integration tests and checks changed code with
`bin/format-code -c`, reading its `::[` result lines. no zenka restart or
reload is part of these tests.

### phase 1 : cred-mesh honey slots on C4

Build private registry and lifecycle storage, native generation, the common
asynchronous hit writer, presence-aware alarm delivery, test mode and the
honey branch in `cred-mesh.resolve`.

Tests:

- generated ids and values are unique across many placements and use the
  native shapes, while registry and repository fixtures contain no private
  locator or value
- C4 seal and wrong-slot authentication behavior still passes, and creating a
  honey slot never logs or returns its plaintext
- holder, proxy, transport, console, stranger and grant-shaped resolve calls
  each produce exactly one hit and no holder OPEN or plaintext reply
- revoked and retired honey slots still record resolution attempts
- `test-credential-access.pl` still passes and ordinary slots resolve exactly
  as before
- every hit joins the correct private placement and appends a verifiable BMW
  chain without rewriting earlier frames
- slow, absent and failing forensics, notify and presence receivers do not
  change resolve latency class or its reply
- per-canary alarm coalescing preserves every hit, reports the suppressed
  count and does not mute a second canary
- present, gone, unknown, reconnect, do-not-disturb and held-delivery cases
  close the subscription race and use typed interval schedules
- self-test and expired-test-window dispositions are correct, and a private
  store permission or symlink error fails closed without exposing data

Live zenka checks must additionally prove pre-drop initialization,
`CORE::stat` results, real directory and file ownership and modes, root-before
`drop_privs` behavior where the private accessor needs it, actual cube
presence delivery and persistent append behavior. stub tests cannot establish
those runtime facts.

### phase 2 : honey logins

Add generated user records and keypairs, the shared auth observation hook and
private login placement templates.

Tests:

- valid and invalid password attempts, valid and invalid key signatures,
  malformed keys and claimed unix honey users all alarm with session and
  source facts
- no attempt registers an authenticated session, completes link binding,
  creates a TOFU approval or obtains a command grant
- valid and invalid attempts have the same ordinary reply shape and no added
  timer, and normal users retain their existing authentication behavior
- password, signature, private key and fake value material is absent from hit,
  auth, notify and tts records
- TCP peer, unix uid, claimed username and auth method join the correct
  placement, including reconnect and session-close races
- key rotation retires the old public key without reusing its canary id
- live checks exercise real auth plugins and session tables, not only direct
  calls to the observation hook

### phase 3 : canary links

Add dedicated-vhost templates, exact URL lookup, the httpd observer and
ordinary response fixtures.

Tests:

- GET, HEAD and another method on the exact host and path each log time,
  socket address and agent, while a wrong host, path or fallback does not hit
- missing, very long and control-character user agents are bounded and
  sanitized without losing the event id
- query changes preserve identity and only their BMW checksum enters the
  private record
- responses are precomputed and unchanged when forensics or notify is slow or
  absent, with no redirect or outbound fetch
- proxy-traversed and direct requests retain direct socket provenance, and
  proxy visit summaries are correlation only
- route removal and URL rotation preserve old hits and never reuse a token
- live httpd checks prove vhost selection, actual headers, HTTPS peer facts
  and response behavior through real requests

### phase 4 : n7fs canary files

Add private n7fs placement metadata, API observation, maintenance exclusion,
non-interposing filesystem notification and copy correlation.

Tests:

- local content open, holder read, ranged read, download and a restore copy
  each produce one correctly joined hit before data is returned
- sealed-holder reads alarm without requiring plaintext, and ordinary n7fs
  reads remain unchanged
- automatic placement, relay, scrub, receipt sampling and gc skip canary
  objects while continuing to cover ordinary objects
- declared deployment and maintenance windows are classified exactly, and an
  unknown process or expired window remains unexpected
- direct open and copy through the filesystem observer records available
  process facts without permission hooks or opener waits
- listener absence, queue saturation and unsupported platforms produce an
  explicit coverage-degraded record rather than a claim of complete coverage
- rotation creates fresh content and canary ids, and retirement never rewrites
  hit history
- live checks exercise local and receiver holders, real fanotify delivery,
  process identity, actual file modes and a real copy through the filesystem

## 6. open questions for the owner

1. Should the private registry live at the forensics owner-only path above,
   or under `~/.n/private-notes` with the pre-drop accessor?
2. Which private retention period and archival destination should apply to
   hit and lifecycle streams?
3. Should canary links return a small not-found response by default, or a
   placement-specific boring document?
4. Which scanner source ranges and n7fs maintenance windows may be marked
   expected, and who may approve those rules?
5. Is Linux fanotify a required platform dependency for n7fs canaries, or
   should unsupported hosts run with explicitly reduced direct-copy coverage?
6. Should a canary alarm be allowed to override quiet hours for speech later,
   or always follow the shared quiet and mute policy?
7. What queue capacity and writer-lag threshold should mark the evidence path
   degraded, and what live saturation limit must a deployment pass?
8. After a confirmed hit, should the owner runbook preserve the exposed
   canary for continued observation by default, or remove its placement as
   soon as the first evidence frame is durable?

#,,,.,.,.,,,,,..,,,,,,.,,,...,,.,,.,,,.,.,.,,,..,,...,...,...,.,.,,..,,..,...,
#774HYLZSKCHUZFTZ57KHM44UM3VW5T4IQYMKFS7K3E2RMHDT4V5PTWWLMZRAKZQWDCDML4SITS3L6
#\\\|BQBVAIJIRBO2XOESUN2OPW4YZAP62FQLTBF4UCXJCU25EB4YK26 \ / AMOS7 \ YOURUM ::
#\[7]TQGEXOWNMPRPZAXEB6635BD4QWXRA7GRVLOQ3FR764WHR64NYIDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
