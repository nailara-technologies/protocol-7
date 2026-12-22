# remote desktop and input sharing

status : design study, 2026-12-22. the examples use host-a, host-b, and host-c
for hosts owned by the same person. this is a design, no implementation is
implied.

source basis : `VISUAL-MIDDLEWARE-OMNI-VISION.md` distinguishes real forwarded
input from simulated input. `HEADLESS-X11-AND-HOST-ADMINISTRATION.md` prefers
xvnc for virtual server administration and keeps vnc behind an authenticated
tunnel. `LIVE-WINDOW-AND-IDLE-RESOURCES.md` supplies the miniature and large
view model. `PIXEL-CHANNEL-SURFACE-STREAMING.md` supplies the persistent
receiver surface used below. the implementation references are the X-11 and
X-11-pointer zenki, `remote-cam.*`, `stream_child.*`, `p7c`, `p-7-r`, the auth
wire v2 and link-upgrade notes, and the WSLg memory notes.

## decisions in brief

- run an input-router zenka on each participating host. it can capture for a
  neighbouring host, accept injection from one, or do both during a return
  crossing. X-11 remains the display interface and monitor registry.
- start with native X11 laptops, XInput2 capture and XTest injection. add a
  uinput backend later for compositor-independent injection. treat WSLg as a
  separate constrained integration, not as proof that the X11 path works.
- use the screen-setup minimap as the shared-input layout editor in phase 2.
  remote monitors carry host labels and a second colour, touching edges become
  edge links, physical dimensions guide crossing speed, and live changes and
  preview-with-revert keep a bad arrangement from trapping the pointer.
- carry input over a persistent authenticated p7 link with a reliable ordered
  control stream. keep visual updates on a separately scheduled surface lane
  so a picture never delays a key release.
- keep vnc, Spice, and RDP as adapters for good, each a dedicated zenka, and
  choose among them by measured quality on the actual links. they serve
  clients that speak only those protocols and act as graceful fallback when
  the native path is unavailable. a per-host-pair selector tries native first,
  then the adapters in configured order, and the control marker shows the
  active path. the x11vnc-first proposal for a running laptop desktop still
  awaits owner confirmation, while xvnc remains the headless server path.
- develop XDamage capture into a native plugin framework for screen-update
  algorithms. the pixel-channel tile surface is the first plugin and baseline.
  independent visual layers adapt separately to latency, throughput,
  congestion, and their content.
- support both whole-desktop forwarding and isolated application forwarding.
  GTK zenki come first, with their own surface and application-scoped input
  and clipboard grants. the table-cam zenka on host-c is the first continuous-
  traffic application test before general per-window forwarding.
- make control visible and revocable on both hosts. deliberate local input on
  the controlled host revokes by default, with a configurable policy. a revoked
  source stays held off despite retries until a deliberate new grant.
- use follow as the default text clipboard mode between granted own hosts,
  with on-request and off modes per pair. secret-source content requires an
  explicit request, and PRIMARY remains off unless enabled per pair.
- every loss of control integrity releases every key and button injected by
  that session and returns the source pointer to its saved home position.

# part 1 : shared input

## 1. roles and session lifecycle

host-a has the physical keyboard and pointer in the usual example. its capture
role notices a configured edge crossing. host-b's injection role owns the
remote pointer and receives host-a's keyboard stream. when the pointer returns,
the roles become idle again. the keyboard stream always follows the host on
which the shared pointer currently resides. the window manager on that host
still applies its normal focus policy.

a control session has an epoch, a negotiated layout revision, a direction, and
one of these states : idle, crossing, remote-active, returning, fenced. an epoch
changes on every reconnect, grant change, display-layout change, and forced
release. events from an older epoch are ignored. a new epoch accepts no key or
button press until both sides have completed an explicit release-and-neutral
step.

entering host-b works as follows :

1. host-a detects outward motion through a configured edge and saves a home
   position just inside that edge.
2. it asks host-b to enter at the mapped destination coordinate. the request
   carries the new epoch and the current source modifier state.
3. host-b validates the grant, clears any state left by the preceding epoch,
   places the remote pointer, shows its controlled indicator, and acknowledges
   readiness.
4. host-a grabs its pointer and keyboard, hides its local cursor for the active
   period, and begins forwarding. motion gathered during the handshake is
   accumulated without changing the order of button or key transitions.
5. leaving reverses the sequence. host-b releases the session's injected keys
   and buttons and acknowledges. host-a then ungrabs, restores its cursor, and
   warps to the saved home position or to the corresponding return-edge point.

a refusal or timeout before the acknowledgement leaves host-a local. a failure
after activation invokes the same fenced cleanup on both sides. there is no
automatic resumption of held input after reconnect. the user crosses an edge
again with all physical keys neutral.

deliberate local input on the controlled host revokes the source by default.
this policy can be changed per host pair. local physical input is distinguished
from the session's injected events so the revocation cannot trigger itself.
revocation creates a held-off state that survives disconnect and reconnect.
the source receives no automatic re-grant, repeated attempts follow a named
backoff rhythm, and only a deliberate new grant on the controlled host ends
the hold-off. this prevents a buggy source from fighting the local user in a
reconnect storm.

## 2. screen layout and edge crossings

the layout is a native p7 configuration tree of hosts, monitors, and directed
edge links. each host obtains its physical monitor rectangles from X-11's RANDR
registry. a monitor record has a stable local label, its rectangle, rotation,
scale factor, physical width and height where xrandr reports them, and an
optional pointer-speed override.

an edge link names :

- source host, source monitor, source edge, and the usable interval on that edge
- destination host, destination monitor, destination edge, and its interval
- entry-offset rule, pointer-speed ratio, and whether the reverse crossing is
  configured

### screen-setup as the shared-layout editor

screen-setup supplies the editing surface in phase 2. its existing layout model
computes the virtual-desktop bounding box, its Cairo minimap draws scaled
monitor rectangles with labels and offsets, and monitor-at-point distinguishes
a real monitor from a void. its window-intent drag pattern sends changes through
X-11 and keeps pending and confirmed geometry distinct. the shared-input editor
reuses these primitives in a new monitor-arrangement mode. the current mode
continues to move window overlays, while the new mode moves monitor records.

monitors belonging to other granted hosts appear beside the local rectangles in
a second colour with their host label. the editor obtains their rectangles and
physical dimensions through the authenticated layout subscription. dragging a
remote monitor changes the proposed relational layout, not that host's physical
xrandr configuration. touching monitor edges generate the directed edge links
and their usable intervals. a gap remains a wall, and overlap or ambiguous
contact is refused rather than guessed.

the offset along a touching edge is part of the generated link. entry preserves
that contact offset in physical space, so crossing does not produce a pointer
jump. the existing fractional edge mapping is the pixel fallback when physical
dimensions are unavailable. the editor can show the proposed entry point and
return point on both rectangles before a link is confirmed.

when both monitors report physical dimensions, relative crossing speed follows
physical travel. source pixel deltas are converted through source pixel density
into physical distance, then through destination density into destination
pixels. this replaces the earlier default ratio of one with a physical-size
ratio. a per-monitor override remains available, and missing or implausible
dimensions use the configured pixel ratio instead. fractional fixed-point
remainders still prevent drift.

screen-setup's X-11 screen-change STRM subscription refreshes the local monitor
set live. each host's input-router publishes equivalent revisions for the shared
editor. an unplugged monitor disappears from the proposed map and immediately
fences an active crossing that used it, while other links remain visible with
their revision state. monitor-at-point and the virtual bounding box are rebuilt
before any new crossing is armed.

a new shared arrangement follows the DPI preview pattern. previewing fences
active input and shows pending edge links on every participating host. the
layout becomes persistent only after explicit confirmation and acknowledgement
of the same revision. closing the preview or reaching its named revert deadline
restores the previous confirmed layout automatically. a wrong arrangement can
therefore expire before it strands the user between hosts.

this directed representation supports unequal monitor counts and partial edge
adjacency without pretending that all hosts share one X11 root. a host-a right
edge can lead to the left edge of host-b while a different interval leads to a
second monitor or remains a wall. reverse links are explicit, so an accidental
crossing cannot select an unreviewed host.

crossing requires both contact with the boundary and outward device motion. raw
relative motion remains available after the pointer can move no farther. a
small configured hysteresis prevents immediate bounce-back. once a crossing is
armed, the pointer must come back inside by the hysteresis distance before the
same edge can arm again. display hotplug or RANDR revision changes invalidate
an active crossing and cause a safe release until the layout is reviewed.

the entry coordinate preserves the fractional position along the shared edge.
it is clamped to the usable destination interval. source and destination
coordinates remain integer physical pixels, with fractional motion retained in
fixed-point accumulators so repeated small movements do not disappear.

## 3. capture and injection backends

### X11 capture

before a crossing, XInput2 raw motion supplies device deltas while QueryPointer
or XI2 geometry supplies the current root position. raw events identify the
physical device and continue when the pointer reaches the root boundary. after
a crossing, XGrabPointer confines local pointer delivery and XGrabKeyboard
keeps subsequent keys on the capture connection. XI2 raw key press and release
events supplement the grabbed core events where supported.

the existing X-11 host mode already connects to the user's display, tracks
RANDR monitors, queries and warps the pointer, and handles grabbed hotkeys. its
current core-key handler and WarpPointer helper are not an input forwarding
stream. XI2 selection, raw-device bookkeeping, grab ownership, and cleanup are
new backend responsibilities. X-11-pointer can inform cursor presentation, but
its root-cursor blanking is not a substitute for grab ownership.

only the active capture role grabs the keyboard. passive monitoring must not
interfere with ordinary typing. the local reclaim key is registered before any
remote activation and is handled before forwarding. synthetic events injected
on behalf of another host are never recaptured as fresh physical input.

### XTest and uinput compared

| backend | reach and mapping | privileges and cleanup | design role |
|---|---|---|---|
| XTest | injects into an X server, including XWayland where the compositor accepts it. absolute root coordinates, buttons, keys, and wheel map directly to X11 | uses the session's display authority. the injector must keep a ledger because X server key state can outlive a client disconnect | first backend on native X11 laptops and virtual X displays |
| uinput | creates a kernel-level input device visible to X11 and Wayland compositors. relative motion is straightforward. absolute placement depends on compositor output mapping | needs a narrowly scoped device permission and supervised device lifetime. closing the device releases its held state | later backend for compositor-independent injection and a path toward Wayland |

uinput solves injection below the compositor. it does not by itself provide
Wayland capture, per-window identity, or a global coordinate space. a future
Wayland capture backend should use the desktop portal and an appropriate input
handoff interface, with compositor-specific protocol support kept optional.

### WSLg and Weston limits

WSLg puts XWayland below Weston while the Windows side owns the visible host
pointer. the repository's memory notes record that XWarpPointer can change only
XWayland's internal pointer position without moving that visible pointer.
synthetic input and cross-output absolute positioning are therefore unreliable
for this purpose. Weston can clamp programmatic movement at an output seam,
and its client-side deiconify and notification behavior also differs from a
normal window manager.

the first WSLg offering is view-only or explicitly experimental per-window
forwarding. it must not be presented as seamless shared input. a complete WSLg
backend needs a Windows-side capture and injection companion, an explicit map
between Windows outputs and XWayland outputs, and tests for focus and cursor
ownership. a compositor grab is not a general remote-input mechanism and has
its own stale-grab hazards.

## 4. event meaning, modifiers, repeat, scroll, and hi-dpi

each control event carries the session epoch, a monotonically increasing
sequence, source monotonic time, device class, and its native payload. motion
uses signed fixed-point relative deltas plus an absolute resynchronization
coordinate at entry. button, wheel, and key events are transitions. a separate
modifier-state message reconciles the complete injected modifier mask.

the receiving zenka keeps a ledger of every key, modifier, and button injected
by the current epoch. release-all means every entry in that ledger. it does not
try to release keys physically held by host-b's local user. the ledger survives
long enough for a replacement injector to clean up after a restart.

- modifiers are synchronized on entry and reconciled before the next non-
  modifier key whenever source and target masks disagree. a key physically held
  across an edge is suppressed until its real release, then its next new press
  behaves normally.
- key repeat is generated by the target display from one forwarded press and
  the eventual release. detectable source auto-repeat pairs are collapsed so
  network jitter cannot change repeat rate. a delayed or broken link triggers
  release rather than replaying a burst of old repeats.
- pointer buttons use the same ledger as keys. drag state cannot cross an epoch
  boundary implicitly.
- wheel detents and smooth-scroll deltas are accumulated exactly and retain
  their order relative to button and key transitions. they are never discarded
  as if they were pointer motion.
- shared-input coordinates are physical X11 pixels. when physical monitor
  dimensions are known, the pointer-speed ratio comes from destination and
  source pixel density so motion has similar physical travel across the seam.
  a configurable per-monitor override accounts for user preference. missing
  physical data uses a configured pixel ratio, initially one.
- for a forwarded picture, the viewer maps its content rectangle to the remote
  capture rectangle independently of window decorations and letterboxing.
  input outside the content rectangle stays local. GTK or SDL logical
  coordinates are converted through the actual render scale before mapping.

## 5. clipboard sharing

clipboard permission is independent of input and visual permissions. each host
pair has three modes :

- **follow** : the text clipboard goes with the pointer. this is the default
  between granted hosts owned by the same person.
- **on-request** : the target asks for a value. the source shows a one-line
  request with origin, selection, and size, then allows or refuses it without
  revealing the contents in the request.
- **off** : no clipboard offers cross the pair.

a dedicated clipboard-mode key cycles these modes for the active pair. the
control marker on both hosts always shows the current mode. mode changes are
local policy events and take effect before the next clipboard generation.

text uses the CLIPBOARD selection. PRIMARY is off by default, has a separate
switch per pair, and follows the same mode, secret, and size rules. content
from a password field or a marked secret source never follows automatically.
it is available only through an explicit on-request approval. secret marking
uses desktop or application metadata rather than inspection of the contents.
X11 has no universal password-field signal, so the backend must support the
available toolkit hints, and on-request remains the safe per-pair policy for
clients whose source cannot be classified.

when the active host's clipboard changes, its clipboard owner records a new
content generation and, in follow mode, offers UTF-8 text to the other host.
the receiver can fetch the value lazily. after transfer, the receiving zenka
owns the local X11 selection and answers local target requests from the
offered data. an origin and generation identifier prevent two hosts from
repeatedly overwriting each other. entry into a host transfers only a
generation that the destination has not already acknowledged, and only under
the configured clipboard direction and mode.

the initial text size cap is 1 MiB per value, with a clear refusal above it.
clipboard contents are never written to the event log. on disconnect, the last
fully received local value remains usable, while incomplete offers disappear.
on reconnect, generations are reconciled before any new overwrite. revocation
of input control does not silently change the selected clipboard mode.

images come later as typed, length-bounded p7 chunks with lazy target
negotiation. classic image encodings belong only at the selection-conversion
edge. image sharing needs its own size limit and permission because an image
offer can otherwise move much more data than ordinary text.

## 6. authenticated transport and latency

`p7c` is the local command path to the host's cube over its Unix socket, with
kernel peer credentials. it is also the local control and configuration path
for the input-router zenka. it is not a per-event cross-host client.

for a host-to-host session, the link holder opens one persistent byte stream
through the host record's transport. direct cube links use the existing
external-link path where available. for a server exposing only ssh, the
`p-7-r` pattern uses `ssh -W` on a socketpair to reach the remote cube's
local-only listener without opening a local forwarding port. the managed link
keeps that transport alive and supervises its child. the p7 pin names the
remote host record, never the tunnel's dial address.

on that stream, auth-keypair wire v2 checks the delegated host-root pin and the
client identity before use. link-upgrade is mandatory. ephemeral Curve25519
keys and signatures from both long-term identities bind the authentication to
this exact link. ChaCha20-Poly1305 protects subsequent frames, with separate
direction nonces and fail-closed errors. a plaintext fallback is forbidden.

the input-router uses this persistent session directly. spawning `p-7-r` for
each event would repeat connection and authentication latency and would lose
ordered session state.

two logical lanes share the trust association :

- the control lane carries enter, leave, input, acknowledgement, clipboard,
  indicator, revocation, and liveness messages. it is reliable, ordered, and
  prioritized.
- the surface lane carries visual tile updates. it has bounded queues and may
  discard superseded visual states before transmission.

separate authenticated connections are preferred when active visual forwarding
would otherwise block control behind a large write. on one connection, surface
chunks must be small and interleaved under a scheduler that always drains
control first. neither arrangement may let a bulk STRM reply occupy the input
route indefinitely.

initial interactive budgets for a LAN are :

| stage | target per event |
|---|---|
| capture, sequence, and local queue | 1 .. 3 ms |
| key or button encoding and scheduling | at most 1 ms, with no batching delay |
| motion batching window | at most 4 ms |
| one-way network and receiving queue | 2 .. 10 ms on a healthy LAN |
| injection and target event processing | 1 .. 5 ms |
| presentation wait | up to one display refresh |
| complete key or button path | normally below 35 ms, p95 below 60 ms before presentation |
| complete motion path | normally below 45 ms, p95 below 75 ms before presentation |

these are acceptance budgets to measure, not current measurements. a forwarded
view adds capture age, surface scheduling, decode, and its own presentation
wait.

## 7. batching, slow links, and dropped links

control batches preserve transition order. the sender may coalesce adjacent
motion records by adding their deltas, but it flushes pending motion before a
button, wheel, modifier, or key transition. acknowledgements are cumulative by
epoch and sequence, allowing the sender to bound unacknowledged state without
acknowledging every packet separately.

the sender keeps exact transition events until acknowledged. motion can be
replaced only by a later accumulated motion state that preserves the same final
delta and ordering barrier. a full transition queue or an event older than the
interactive deadline fences the session instead of dropping or delivering
stale input. release-all and revocation bypass ordinary batching.

while remote-active, short input-session heartbeats supplement the ordinary
link heartbeat. the latter supervises the connection and is too slow to protect
held keys. the owner-selected initial safety timeout is 777 ms without a valid
control message or heartbeat. it is a per-pair configuration key with a named
interval rhythm, measured in phase 1 rather than fixed in the protocol.

on slow-link detection, host-b immediately releases its epoch ledger and stops
accepting older events. host-a stops capture, restores local cursor and grabs,
and returns its pointer home. both hide the remote-active indicator and show a
brief disconnected state. a dropped link follows the same path locally even
when the release message itself cannot arrive. reconnect starts a new epoch
and requires neutral physical input.

## 8. security and user control

a grant names the source host identity, destination host identity, session
user, direction, and capabilities. capabilities are shared-input, view,
control-in-view, and clipboard, with optional monitor or window restrictions
and an expiry. the destination checks the grant in addition to cube command
access and host-root authentication. revocation closes the active epoch and
runs release-all.

only explicitly paired owner-controlled hosts can request these grants. first
contact and key changes follow the existing host-root verification rules.
visual and input services listen through the authenticated cube path rather
than opening public service ports.

host-b shows a persistent, high-contrast border or strip while host-a controls
it, naming host-a, the active capability, and the per-pair clipboard mode. a
view-only session also shows a visible state on the host being viewed. host-a
shows the active destination, link health, and the same clipboard mode. the
indicator is part of the display backend and does not rely on a desktop
notification service. a revoked source is shown as held off until a deliberate
new grant.

each host has a configurable local take-back key. on host-a it releases grabs
and ends the crossing. on host-b it revokes remote injection immediately, even
if the link has failed. deliberate local pointer or keyboard input on host-b
also revokes by default, unless that pair is configured differently. either
path activates the held-off state and its retry backoff, so regaining control
requires a deliberate new grant on host-b rather than a successful reconnect.
the audit log records grant use, epoch start and end, refusal, revocation,
hold-off, clipboard mode changes, and clipboard size metadata. key contents,
pointer trajectories, screen pixels, and clipboard contents stay out of it.

# part 2 : visual forwarding

## 1. capture and serving options

| option | best fit | costs and limits | proposed role |
|---|---|---|---|
| xvnc integration | a new virtual graphical session on a server, including the fullscreen admin profile | needs a virtual session and a vnc-to-viewer adapter. it does not show an existing physical display | retained headless server path, following the existing headless X11 design |
| x11vnc integration | the existing Xorg display on host-a | capture cost rises with full-screen changes. whole-screen exposure and local session permissions need care | proposed first bridge for the near running-laptop use, pending owner confirmation |
| own XDamage stream with delta and compression | native whole-screen or region forwarding over p7 | requires capture, receiver-model repair, encoder scheduling, and viewer work | native plugin direction, with the pixel-channel tile surface as the first algorithm |
| isolated application capture | one GTK zenka and only its windows, with less background exposure and no desktop grant | occlusion, resizing, Composite redirection, window membership, and application-scoped input need explicit handling | table-cam first, then a general per-window source using the same surface protocol |
| existing xpra mode | a newly started application in its own virtual display | it is application forwarding rather than capture of an arbitrary existing screen | retain as an adjacent option and reuse its local-socket and child-supervision lessons where useful |

xvnc and x11vnc stay bound to the local session boundary and are reached only
through the authenticated path. their own password is not the security
boundary. an adapter can consume their rectangle updates and publish them to
the common viewer surface. this gives an early useful viewer while the native
capture backend develops, and it stays useful afterwards. vnc is an adapter,
not a stepping stone to be retired. Spice and RDP are adapters beside it, and
the adapter used for a workload is selected by measured quality on the actual
links rather than by protocol seniority.

the present X-11 capture-window and capture-region commands are one-shot scrot
or ImageMagick wrappers. they are suitable for snapshots and tests of geometry,
not for continuous capture. a live XDamage backend should use shared-memory
pixel reads where available, bounded damage queues, and nonblocking encoder
children. `stream_child.*` already supplies nonblocking child pipes, pending
write handling, process-group teardown, reaping, and interval-based cleanup.
its line framing stays at helper boundaries, while the inter-host protocol uses
native p7 frames and streams.

### whole desktops and isolated applications

whole-desktop and application forwarding are parallel source types with
different grants and input boundaries.

| source type | what the viewer receives | grant and reach |
|---|---|---|
| whole screen or desktop | every pixel and window on the selected display or monitor | view or control of that display, with the seat-level input rules from part 1 |
| isolated application | one application-owned surface containing only that zenka's permitted windows and overlays | no other desktop pixels, window enumeration, seat injection, or desktop clipboard access. input and clipboard are limited to the granted application |

an isolated grant names the zenka instance and application session, not only an
X11 window id. later windows join only after the local application broker
verifies that they belong to the same granted session. destroying the last
window or revoking the application ends its surface and input epoch. capture by
window id alone does not isolate input, so XTest seat injection is paired with
an application-scoped delivery path or replaced by targeted GTK event delivery.

for GTK zenki, the source options are :

| option | benefit | limitation and role |
|---|---|---|
| Broadway GTK backend | GTK renders the application for a remote browser client without capturing the desktop | browser lifecycle, toolkit-version behavior, and its own input protocol need an authenticated adapter at the edge. evaluate it as an application bridge |
| offscreen surface streamed as a pixel-channel surface | native application boundary, direct access to composed widgets and overlays, and direct use of native update plugins | needs a GTK render hook and size, DPI, focus, and close negotiation. this is the preferred zenka-native direction |
| XComposite capture by window id | works with an existing unmodified GTK window on X11 and reuses native capture | occlusion, child-window membership, resize, and window identity need care. this is the early path for existing applications |
| separate Xvfb or xpra-like per-application display | the application starts in a display containing nothing else, giving a natural capture and injection boundary | adds a virtual display and requires launching the application there. the existing xpra mode makes this a useful comparison |

the zenka-side render hook belongs after GTK has composed the application and
its overlays. it publishes an application-owned surface rather than reading the
root window. viewer and zenka negotiate content size, scale, and physical DPI
before rendering, then renegotiate on resize without confusing logical and
physical pixels. focus, new-window membership, close request, and application
exit are explicit session messages. a viewer close asks the application session
to close and does not terminate the desktop or another window.

clipboard follows the same application grant. the broker reads or publishes a
selection only for the granted application while it is active, using the
follow, on-request, off, secret, and size rules from part 1. it never treats
the desktop's global selection as implicitly available to the remote viewer.

the first application test is table-cam on host-c, viewed and controlled from
the laptop host-a. its GTK viewer already produces continuous 640x480 raw
preview frames and overlays, with named actions for overlay, rotation, zoom,
snap, and close. that provides real image and interface update traffic and a
useful remote camera window. the test compares XComposite capture of the
existing window with the offscreen render hook, measuring bandwidth, end-to-end
latency, cpu, and tile age under continuous frames and overlay changes.

### bridge protocols and the native plugin model

| choice | strengths | costs and fit in this design |
|---|---|---|
| vnc \ RFB | simple framebuffer and rectangle model, broad server support, direct fit for x11vnc on an existing display and xvnc on a virtual display | easiest early adapter. codec choice and adaptive behavior depend on the server. its framebuffer orientation provides less explicit layer and content information |
| Spice | separate display, input, cursor, and media concerns, active desktop and VM integration, established handling of changing image and video content | a strong quality candidate where its agent and server model is available, especially for the nested VM and xspice endpoint in the field-of-announcements design. integration is more involved than RFB rectangle consumption |
| RDP through FreeRDP and xrdp | mature session, graphics, codec, input, clipboard, and virtual-channel facilities. FreeRDP supplies client-side integration and xrdp a server-side path | most natural for a complete remote session and worth benchmarking for headless administration. mapping its session and channel model onto existing-display capture and protocol-7 grants adds complexity |
| native update plugins | replaceable screen-update algorithms selected by content, link conditions, and receiver capability. tiles, progressive or algorithmic pixel distribution, damage-driven regions, and per-layer encoders can coexist | this is the long-term native framework. it carries protocol-7's surface state, lazy recovery, grants, and independent layer adaptation without making one bridge protocol's representation permanent |

bridge evaluation uses the same 1366x768 workloads, latency and throughput
profiles, induced congestion, and packet-loss profiles. measurements compare
time to useful picture, freshness by region, text clarity, full-motion quality,
cpu, memory, and fairness to other traffic. each bridge feeds the common
viewer and remains behind protocol-7 authentication and grants. the best
measured bridge can differ between an existing laptop display, a virtual
server session, and a VM.

a native screen-update plugin receives source and damage state, layer identity,
receiver state, and the current resource budget. it offers candidate updates
with region, revision, precision, estimated bytes and cpu cost, supersession
rules, and acknowledgement requirements. the common framework retains epoch
handling, age tracking, lazy recovery, bounded queues, integrity, and native p7
negotiation. a plugin must work within its cpu and memory allotment and expose
enough receiver-state information for safe late updates and repair.

the pixel-channel tile algorithm is the first plugin and the guaranteed
baseline. other plugins can distribute algorithmically selected pixel samples
progressively, encode exact damage regions, or specialize for a content layer.
the age matrix then tracks logical regions and revisions independently of the
plugin's wire representation, so moving beyond fixed tiles does not discard
freshness accounting or lazy recovery.

cursor, focused text and interface elements, photographic or video content,
and static background are independent layers. each can select a different
algorithm, precision, refresh rhythm, and recovery policy. a congested link can
preserve lossless focused text and cursor motion while video loses fine planes
and the background ages. quality and algorithm choice are therefore per layer,
not one global setting for the whole screen.

### adapter roles and the fallback selector

the foreign bridges are adapters to the status quo and stay for good. the
native components do not make them obsolete or redundant. they play two roles.

- **adapter role** : a user whose client speaks only vnc, Spice, or RDP
  [ an existing viewer, a phone app, a managed desktop ] reaches a p7 host
  through the matching adapter without installing anything native. the
  adapter sits behind protocol-7 authentication and grants like every other
  surface source, so the foreign protocol's own password is never the
  boundary.
- **fallback role** : when the far side runs no p7 components, or the native
  link layer is broken or degraded [ udt blocked, tile transport failing, a
  version mismatch ], an adapter keeps a picture and input flowing over the
  path that still works. a worse picture beats none.

**fallback selector** : the choice is made per host pair.

1. native first, whenever both ends offer it and its link is healthy.
2. then the adapters in the configured order for that pair [ a per-pair key
   holding an ordered list, with a default order taken from the measured
   quality of the workloads above ].
3. the selector retries upward to the native path on the rhythm given by
   `base.interval.next` [ type declared with the other session timers ], so a
   recovered link returns to native without a flapping switch and without a
   literal interval.
4. a pair may pin one path or disable an adapter, and the selector never
   crosses a path the pair has disabled.

the control marker shows the active path [ native, vnc, spice, or rdp ] next
to the clipboard mode, so the user always knows which path carries the
session and when a fallback is in force. a change of path is logged once and
shown in the marker, and a switch releases held keys and buttons under the
same integrity rule as any other loss of control.

**one zenka per adapter** : every adapter is a dedicated zenka [ one each
for the vnc, Spice, and RDP bridges ], started on demand with the usual
`start.on-demand` configuration and an idle timeout. unused, an adapter is
not running and costs no cpu, memory, or open port. the modularity is what
removes the overhead : the selector asks the cube for the adapter zenka only
when the chosen path needs it, the native path never loads adapter code, and
a fault in one adapter cannot touch the native surface or another adapter.
each adapter feeds the common viewer surface and takes the same grants, so
adding or dropping one changes configuration, not the core.

## 2. what the viewer reuses

`remote-cam.sdl_loop` already owns an SDL surface, decodes camera pictures,
scales them to the allocated window, centers the result, hides the local cursor
where appropriate, and paints an unreachable state. the live-window design adds
miniature and large views, remembered geometry, dim slow previews, a fluid
large view, and one player resized rather than duplicated.

the remote viewer keeps those presentation elements and replaces the polling
HTTP source with an event-driven surface consumer. SDL blits become updates of
damaged viewer rectangles. scaling and letterboxing retain the source aspect
ratio. the unreachable overlay becomes an age indicator over the last valid
surface, with explicit states for connecting, live, degraded, and revoked.

the current camera loop's synchronous fetching and full-image JPEG decoding
are not the transport model for a desktop. input and p7 events remain in the
zenka event loop, while expensive decode or helper work stays nonblocking.
miniatures use lower capture rates and precision. the large focused view gets
priority, matching the idle-resource rule that quiet work drops at once and
ramps up slowly.

## 3. relation to pixel-channel surface streaming

the first native update plugin applies the pixel-channel design to desktop
surfaces. the receiver holds the last value of every pixel. there are no
mandatory frames or keyframes on this plugin's native wire. each 4x4 or 8x8
tile and colour channel progresses independently, with bit-planes sent most
significant first. an update carries its surface epoch, tile address, channel,
plane, and native payload, protected by the authenticated link and BMW or AMOS
integrity checks. later plugins keep the common epoch, receiver-state, and
integrity contracts while choosing different update representations.

XDamage supplies candidate dirty regions rather than a frame schedule. the
sender expands those regions to tiles and compares each tile with its model of
the receiver's surface. the next update is selected by change, perceptual or
semantic weight, and age. pointer, focus, active window, and text receive high
weight. static backgrounds use increasing refresh intervals, temporal noise
suppression, and hysteresis. a slow full-precision sweep guarantees eventual
convergence and protects small text and slow fades.

a short look-ahead window lets superseded intermediate states fall out before
sending. persistent changes and recent motion gain priority. scene cuts,
focus, pointer shape, and pointer position use the out-of-band priority lane.
pointer position should remain independent of large picture updates so the
remote cursor can stay responsive over an aged surface.

a late joiner displays incoming live tiles immediately while a low-priority
full sweep fills unknown regions. reconnect keeps the old picture visibly
marked as aged and starts a new surface epoch with a repair sweep. a resize or
changed source geometry creates a new layout epoch and remaps the viewer only
after its dimensions are known.

the sender's receiver model needs explicit repair. receivers periodically
report BMW or AMOS checksums for selected tile regions and the planes they have
applied. a mismatch schedules authoritative tile data at increasing precision.
sequence gaps and epoch changes also trigger repair. on a reliable p7 stream,
most intentional loss happens when the scheduler drops a superseded queued
update, so those drops must be reflected in the sender's model as unsent rather
than acknowledged.

vnc rectangle updates can feed the same surface. a rectangle is converted into
tile writes, while a vnc full update becomes a full-surface sweep. this keeps
the viewer, priority model, age display, and input mapping common across vnc
and native XDamage sources. vnc codec behavior remains inside its local
adapter and does not change the native p7 surface format.

## 4. tiles over UDT and lazy recovery

the planned UDT layer in `PROXY-EXIT-ROUTING.md` stage 7 adds an unreliable or
partly reliable datagram transport for the surface lane. live updates travel
as independent tile datagrams. a lost tile leaves its previous value in the
receiver surface and never holds up newer tiles, other channels, or input.
reliability is selected by message class. layout changes, grants, control
messages, and the part 1 input stream remain on their reliable authenticated
path, while latest-state visual updates can be loss-tolerant and unordered.

each datagram carries the surface epoch, tile address, channel, plane, source
revision, and native payload. a late datagram is useful only when it belongs to
the current epoch and cannot move that tile backwards from a newer applied
revision. superseded late data is discarded. recovery datagrams are themselves
loss-tolerant, so losing one does not create a synchronous retransmission wait.

### the age matrix on both sides

sender and receiver each keep a native age matrix with one entry per tile and
channel. the receiver records the last applied source revision, the highest
applied plane, and the monotonic time of the last confirmed update. the sender
records the latest source revision, damage time, last send time, and the last
update that the receiver confirmed. periodic native acknowledgement summaries
reconcile the two matrices without requiring a reply for every datagram.

each side derives time since last confirmed update from its own matrix. the
sender marks entries as estimates until a receiver summary confirms them.
these ages drive scheduling independently of capture rate. a tile can be
unchanged and young, changed and waiting behind higher-priority work, or stale
because an update was lost. those states remain distinguishable.

the matrix also has a visual representation. an optional age-map view colours
tiles by confirmed age and can focus the oldest or most visible entries. this
makes freshness per region observable beside the picture itself and gives the
adaptive-quality measurements a direct diagnostic view.

### recovery separated from the live stream

live scheduling and recovery scheduling are separate lanes with separate
queues. the live lane carries the newest damage. the recovery lane runs only
when bandwidth remains after control and current live updates. it re-sends the
oldest and most visible stale tiles from the source's current state rather than
replaying a historical queue.

both lanes score work using the pointer neighbourhood, the focused window,
damage frequency, and tile age. current pointer and focus updates can preempt
ordinary recovery. recovery candidates are re-evaluated when selected. a tile
whose lost revision was superseded is dropped from the recovery queue, and only
its newest useful state can be sent. receiver repair hints guide this scheduler
but never demand an immediate retransmission at the head of the live stream.

until UDT exists, exactly the same matrices, queues, and age-map view run over
the existing reliable p7 link. because that link does not expose datagram loss,
the matrices measure damage age, queueing, send lag, and receiver confirmation
lag. intentionally superseded queued updates are marked unsent in the sender
matrix. the later UDT adapter adds real loss, duplication, and reordering as
transport inputs without changing the surface, viewer, or recovery model.

## 5. input inside the forwarded view

view and control are separate grants. entering a viewer does not automatically
grab the keyboard. the user explicitly acquires control by clicking or using a
configurable control action, after which the same input-router epoch, event
ordering, modifier ledger, key repeat, release-all, and take-back rules from
part 1 apply.

the source of events is the viewer host. the destination is the host owning the
captured display or window. viewer coordinates are mapped through the visible
content rectangle into remote physical pixels. per-window forwarding adds the
remote window's current content origin and refuses injection when the window
is hidden, destroyed, resized during an unresolved geometry transition, or
outside the grant.

focus loss, pointer exit when configured, local take-back, grant revocation,
and surface-link failure all end control independently of picture freshness.
a stale but visible picture never means that input is still safe to send.
view-only mode has no injection channel at all.

an isolated application view activates only the application session named by
its grant. pointer coordinates resolve against that application's own surface,
and targeted GTK or per-application-display delivery keeps events away from
the remote seat. focus changes and close requests stay within the same session.
the clipboard broker likewise exposes only the granted application's selection.
crossing outside the application surface returns input to the local host and
never converts the application grant into desktop control.

## 6. bandwidth, cpu, memory, and adaptive quality

a 1366x768 surface contains about 1.05 million pixels. one uncompressed 24-bit
picture is about 3 MiB, or 4 MiB in a 32-bit capture buffer. uncompressed at
15 pictures per second would be about 360 Mb/s, and at 30 about 720 Mb/s.
these rates explain why full raw streaming is only a diagnostic mode.

the following are planning envelopes for one laptop-sized desktop, to be
replaced by measurements from the phases. they assume damage-aware capture,
bounded queues, and adaptive compression.

| workload | expected planning range |
|---|---|
| idle after initial convergence | below 0.2 Mb/s, excluding the separate input lane |
| initial compressed fill | about 0.3 .. 3 MiB, strongly dependent on text, wallpaper, and photographic content |
| ordinary editing and window changes | about 0.5 .. 4 Mb/s |
| sustained scrolling or large window movement | about 4 .. 20 Mb/s |
| full-motion video or animation | about 10 .. 40 Mb/s with lossy refinement at 15 .. 30 updates per second |
| input control with motion and acknowledgements | normally below 0.1 Mb/s, with priority capacity reserved above its average |

lossless full-motion output can exceed these ranges. the native surface should
then age low-priority detail instead of building an unlimited queue. vnc rates
vary widely by codec and content and need the same workload measurements.

cpu planning targets for an ordinary editing session on a recent low-power
laptop are 10 .. 30 percent of one core for capture, delta selection, and
encoding, plus 5 .. 20 percent for viewer decode and presentation. full-motion
scenes may saturate a core. the vnc bridge needs its own baseline because its
capture and codec path differs. idle converged surfaces should fall below a
few percent of a core. servers should have per-session cpu admission limits so
several active viewers cannot consume every core.

the 32-bit source and receiver surface models need about 8 MiB together.
capture scratch space, a short look-ahead window, tile bookkeeping, and bounded
codec queues bring a practical additional budget of roughly 16 .. 40 MiB per
active surface. this is separate from the zenki and desktop session. the
headless administration design estimates about 400 .. 500 MB for its fuller
graphical profile, with the fullscreen admin profile preferred on small hosts.

adaptive control is independent per layer. it uses measured round-trip
latency, jitter, throughput, acknowledgement age, surface age by region,
capture and encode time, and queue depth. latency and throughput steer both
algorithm selection and quality. a layer may change plugins when its content
or the link changes instead of only lowering a global bitrate.

congestion control paces the total surface lane and watches rising latency,
jitter, and queue growth so it can back off before loss. packet loss becomes
an additional signal on UDT rather than the first warning the controller
heeds. recovery traffic yields first. the surface lane follows a configured
fairness policy with other traffic on the same link, while the small control
lane keeps its reserved priority.

the quality ladder is :

1. drop superseded queued states and slow static backgrounds first.
2. reduce capture rate and the look-ahead latency budget for interactive
   regions, then reduce low-priority colour and fine bit-plane updates.
3. select the algorithm and precision per layer from measured quality and
   cost. preserve pointer, focus, active text, and a slow full-precision
   convergence sweep for as long as possible.
4. when latency or queueing rises, reduce paced surface rate before loss
   becomes sustained, suspend low-priority recovery, and yield capacity to
   other traffic.
5. when cpu is the limit, lower capture rate and encoding complexity before
   starving the input lane. a cheaper plugin can be selected per layer.
6. restore quality gradually after sustained headroom. use named interval
   rhythms and hysteresis so quality does not oscillate.

# part 3 : phases

each phase produces a useful increment with its own acceptance checks. phase 1
is deliberately sized for one implementation brief.

## phase 1 : pointer and keyboard between two native X11 laptops

scope : one controlling host-a and one controlled host-b on one LAN, one
1366x768 monitor on each, one right-to-left edge mapping and its configured
return. use XInput2 raw motion, XGrabPointer and XGrabKeyboard while remote,
XTest injection, a persistent authenticated link, and native p7 control
frames. include sequence and epoch handling, exact button and wheel events,
modifier ledger, target-side key repeat, visible controlled indicator, local
take-back, default revocation on deliberate controlled-host input, held-off
retry backoff, the configurable 777 ms safety timeout, and link-loss release.

exclude clipboard, multiple monitors, the screen-setup editor, visual
forwarding, uinput, Wayland, and WSLg from this brief. the hand-written native
configuration contains only the pair, the two edge links, the grant, the
take-back key, the safety-timeout key, and the local-input revocation policy.

acceptance :

- cross in both directions without a pointer jump beyond the documented entry
  mapping, then type, hold a key for repeat, drag, and scroll on the expected
  host.
- cross while a modifier is held and confirm that no unintended repeated or
  stuck modifier results.
- delay and drop the link during a key hold and during a drag. both sides
  recover local control, host-b releases the epoch ledger, and reconnect
  replays no old input.
- use take-back on either host without depending on the peer. generate
  deliberate local input on host-b and confirm immediate release and
  revocation, then keep reconnecting from host-a and confirm bounded backoff
  with no re-grant until a deliberate new grant on host-b.
- measure the part 1 latency budgets, verify release after the configured
  777 ms safety timeout, and confirm that an ungranted peer cannot activate
  injection.

## phase 2 : complete shared-input topology and text clipboard

add multiple monitors, partial directed edges, RANDR revision handling,
physical-pixel and hi-dpi mapping, and text clipboard generations with loop
prevention. extend screen-setup with the shared-layout monitor edit mode,
remote-host colours and labels, contact-derived edge links and entry offsets,
physical-size pointer scaling, live screen-change revisions, and confirmed
preview with automatic revert. implement follow, on-request, and off per pair,
the clipboard-mode key and markers, the size cap, secret-source suppression,
and the separate PRIMARY switch.

acceptance : unequal monitor layouts cross only through configured intervals,
hotplug causes safe release and updates every map, and fractional motion does
not drift. dragging host-b beside host-a creates the expected edge and offset,
entry has no pointer jump, and physical-size scaling is continuous across
monitors with different DPI. an unconfirmed or closed preview restores the old
layout, while confirmation activates the same revision on both hosts. in
follow mode, UTF-8 text moves with the pointer only in the granted direction
and repeated entries do not echo values. on-request shows the source's one-line
approval and transfers only after consent. off transfers nothing. a password
field or marked secret source never follows automatically, PRIMARY stays off
unless enabled, both markers track mode changes, and disconnect leaves only
fully received text available.

## phase 3 : measured view-only bridges, x11vnc-first proposal

proposal pending owner confirmation : begin with x11vnc for the near use of
sharing a running laptop desktop. add the SDL live-window surface consumer,
miniature and large views, age overlay, authenticated per-host view grants,
and bounded helper lifecycle. evaluate Spice and RDP through FreeRDP and xrdp
behind the same viewer contract and choose each bridge by measured quality on
the actual links. vnc remains an adapter for good. xvnc remains the source
for a new headless server session when that existing administration path is
scheduled.

acceptance : a user can view and independently revoke a running desktop and
keep the last aged picture visible through reconnect. compare the available
RFB, Spice, and RDP candidates for initial fill, idle, editing, scrolling,
full-motion quality, latency, throughput, congestion fairness, cpu, and memory
at 1366x768, then record which bridge serves each workload best. exercise xvnc
with the same viewer when the headless session path lands.

## phase 4 : control in the forwarded view

connect the viewer to part 1 with explicit control acquisition, separate view
and control grants, exact content-rectangle mapping, and all release and
take-back behavior.

acceptance : view-only never injects, control follows focus and geometry
changes, scrolling and key repeat match the shared-input path, and a stalled
surface or failed link cannot leave held input.

## phase 5 : isolated GTK application forwarding with table-cam

forward table-cam from host-c to the laptop host-a before general per-window
forwarding. compare XComposite capture of the existing GTK window with an
offscreen render hook that publishes the composed application and overlays as
an application-owned pixel-channel surface. add application membership, size
and DPI negotiation, focus and close messages, application-scoped input, and
the scoped clipboard broker. evaluate Broadway and a separate Xvfb or
xpra-like display as alternative application bridges where available.

acceptance : the remote window shows live camera frames and overlays and only
the granted table-cam session is visible or reachable. input and clipboard
never cross into another application or the desktop seat. new-window
membership is verified, resize and DPI remain aligned, focus loss releases
input, and viewer close reaches only table-cam. measure bandwidth, end-to-end
latency, cpu, and tile age under continuous preview traffic and overlay
changes, and compare the capture and offscreen paths for quality and isolation.

## phase 6 : native XDamage pixel-channel surfaces

build the native update-plugin framework and its first tile plugin with
shared-memory XDamage capture, tile and channel priorities, progressive planes,
receiver-model checksums, late-join sweep, and adaptive quality. retain the
measured bridges as alternatives. add sender and receiver age matrices, the
age-map view, and decoupled low-priority recovery over the existing reliable
link.

acceptance : run the pixel-channel experiments for still and moving pictures,
loss and late join, measure freshness per region at fixed bandwidths, verify
that dropped updates age rather than corrupt the picture, and show that input
latency remains within budget during surface saturation. introduce send lag
and superseded queue drops, confirm that both matrices distinguish them from
unchanged tiles, and confirm that spare-bandwidth recovery sends only current
useful states without blocking live damage. verify that measured latency,
throughput, and queue growth steer quality per layer and that the surface lane
backs off before sustained loss while remaining fair to other traffic.

## phase 7 : UDT tile transport and lazy network-loss recovery

add the planned UDT adapter for loss-tolerant live tile datagrams and the
separate recovery lane. retain the reliable authenticated path for layout,
grant, and input messages. reuse the matrices, scheduler, and viewer from
phase 6.

acceptance : inject loss, duplication, delay, and reordering. a lost tile never
blocks newer tiles or input, late superseded datagrams never regress the
surface, and the age map identifies the affected regions. the oldest and most
visible current stale tiles recover when bandwidth is free, superseded
recovery entries are dropped, and the surface code behaves the same as over
the reliable-link adapter.

## phase 8 : alternative update algorithms and independent layers

add progressive or algorithmic pixel distribution, damage-driven region
updates, and per-layer algorithm selection beside the baseline tile plugin.
keep logical-region age accounting, supersession, acknowledgement, and lazy
recovery consistent across plugin representations.

acceptance : compare at least one algorithmic plugin with the tile baseline
for speed and perceived quality. cursor, focused text, video, and background
select independent algorithms and quality under changing latency, throughput,
and congestion. switching a layer preserves its receiver model and epoch,
stale regions still recover lazily, and focused text can stay sharp while
video and background degrade independently.

## phase 9 : general per-window and multiple live surfaces

generalize the earlier isolated GTK application work to per-window capture,
window lifetime and resize fencing, focus weighting, and several miniature
surfaces feeding one large focused view.

acceptance : occlusion and destruction are handled without leaking another
window's pixels, input never lands outside the granted window, miniatures age
cheaply, and focus shifts bandwidth without restarting the player.

## phase 10 : compositor backends

add narrowly permissioned uinput injection, evaluate portal-based Wayland
capture and input handoff, and define the separate Windows companion needed
for WSLg shared input.

acceptance : native Wayland injection and capture work through their declared
interfaces, closing uinput releases all device state, and WSLg claims are
limited to whatever the end-to-end Windows-output mapping tests actually
prove.

## owner answers

1. **both sides control takeover** : deliberate local input on the controlled
   host revokes by default and is configurable per pair. a revoked source is
   held off, retries are backed off, and no automatic re-grant or reconnect
   loop is allowed. only a deliberate new grant restores control.
2. **input safety timeout** : start at 777 ms and expose it as a per-pair
   configuration key.
3. **clipboard** : follow is the default between granted own hosts, with
   on-request and off modes per pair. password-field and marked secret content
   requires explicit on-request approval. text has a size cap and images come
   later. PRIMARY is off by default with a per-pair switch and the same rules.
   the control marker shows the mode and one key cycles it.
4. **x11vnc and xvnc** : the proposal is x11vnc first for the near running-
   laptop use, with xvnc retained for the existing headless administration
   path. this proposal still awaits owner confirmation.
5. **adapters and native updates** : vnc, Spice, and RDP are adapters kept for
   good, each its own zenka, never obsolete once the native components land.
   they serve existing clients and act as fallback, chosen by the per-pair
   selector described in part 2. the candidates are compared by quality on
   the actual links. the native framework uses replaceable screen-update algorithms, with tiles first and
   progressive, algorithmic, damage-driven, and per-layer plugins following.
   independent layers adapt separately.
6. **adaptive bandwidth** : measured latency and throughput steer quality per
   layer. congestion awareness backs off before loss and stays fair to other
   traffic on the link.

### still open

- the default local take-back key from question 1 still needs a binding.
- question 4 awaits confirmation of the x11vnc-first proposal.
- question 6 leaves the starting per-host cpu ceilings and the exact
  photographic-detail versus text-sharpness tradeoff to workload tuning.
- question 7 still needs an owner decision on narrowly permissioned uinput on
  the owned laptops and a Windows-side companion for full WSLg support.

## adapter status : vnc-adapter

the first foreign-protocol adapter is implemented as the on-demand `vnc-adapter`
zenka. `share <display> [ view-only | control ]` starts one supervised x11vnc
child bound to `127.0.0.1`, returns a fresh password to the requesting peer, and
shows the peer, mode, and clipboard mode in the X11 marker. `stop` and `status`
complete the basic control interface. the port is reached through the same
authenticated persistent p7 host-link or `ssh -W` socketpair used by input-router
and is never opened to the network.

view-only is the default and clipboard is off with `-noclipboard -noprimary`.
control needs both the explicit request mode and a configured owner grant.
deliberate non-XTEST local input stops control and holds the peer off until the
local `grant <peer>` command records a new deliberate grant. cube presence
notices and a 13-minute `base.interval.next` idle rhythm end the share. x11vnc
child exit and zenka shutdown use the same cleanup path.

the initial stub tests cover argument construction, localhost binding, secret
redaction, presence-gone, idle stop, and control grants. the generic camera
display is the first live test target. live X11 marker behavior, real local-input
revocation, and authenticated p7 reachability remain live-zenka acceptance steps.

#,,..,.,.,,.,,.,,,,,.,..,,,.,,,,,,,..,.,,,..,,..,,...,...,,,,,.,,,,,.,,,.,,,,,
#HK5JWIESRXCP4KHRTLG3UFCWFTGUEOB3STHANFMW7LAFMCBWJ3T3HZM2PTR6ITTCVVBSUQDZLQ5OS
#\\\|VJIQ4EZGRVEEKJDISQ6DTZHHFL5QLKF57MGQ5QRJGDMXHJDZ6QH \ / AMOS7 \ YOURUM ::
#\[7]4YG5M6CSF6M67XEED2MXWDYA3JXETSZQB4TFUPNWSAZDWHMFDGBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
