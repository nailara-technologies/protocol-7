# model panel : blind answers, comparison and judgement

status : implemented core in `data/lib-path/pm/AMOS7/Panel.pm`, with the
standalone event tests in `bin/test-scripts/test-panel.pl`. the module has no
transport, clock, file, process or model dependency. a zenka can supply those
at its boundary later.

## what is reused from the existing work

- `src/coding.async.state_machine` : explicit phases, bounded rounds and a
  transition history. panel keeps the history as data and leaves transition
  effects to the caller.
- `src/coding.gpu_lease.*` : requests carry deadlines, silence is handled by a
  caller-driven timeout event, and a late reply does not prove availability or
  success. panel returns a `cancel` action instead of creating a timer.
- `src/coding.model_batch.*` : model order is a stable cursor, work is admitted
  up to a limit, and each model has an auditable record. panel uses the same
  sequential-or-parallel cursor shape, without persistence or backend locks.
- `src/forensics.event.rule-synthesis` and
  `src/forensics.handler.rule-proposal` : an exact answer grammar, rejection of
  malformed proposals, and retention of rejected raw text. panel is stricter:
  duplicate and unknown keys are errors, and no candidate is activated.
- `src/llm.service.consensus_vote` : only the idea of a per-model response
  collection. its made-up `fallback_response`, geometric certainty and
  best-answer selection are deliberately absent. missing evidence cannot turn
  into an answer here.
- `TASK-CUBE-CONSENSUS-ARCHITECTURE.md` : advancement is gated on a completed
  comparison, not on whichever answer arrived first. panel does not import its
  byzantine quorum claim; normalized agreement is only agreement about the
  supplied fields.
- `HYBRID-LLM-GOVERNANCE.md` : models remain bounded proposers, all decisions
  stay traceable, and external execution is outside the core. a host or memory
  need is routing data for the caller, not permission to send data anywhere.
- `MODEL-STATUS-TRACKING.md` and `MODEL-BENCHMARK-HARNESS.md` : model health
  and measured results are separate from model opinion. a future caller can
  filter candidates by functional status; solution tests are already supplied
  as caller evidence and outrank panel opinions.

## public interface

```perl
use AMOS7::Panel qw| panel_new panel_event panel_result |;

my $run = panel_new({
    id      => 'review-47',
    text    => $question,
    purpose => 'review',                 # review | bugs | solutions
    models  => [
        { name => 'model-a', host => 'local', memory => 4096 },
        { name => 'model-b' },
        { name => 'model-c', memory => 8192 },
    ],
    limits => {
        parallel         => 2,
        extra_models     => 1,
        discussion_turns => 2,
        time_per_answer  => 90,
    },
    time => 1000,
});

my $step = panel_event($run->{'state'}, {
    type       => 'answer',
    request_id => $request_id,
    text       => $model_text,
    time       => 1001,
});
```

both calls return `{ ok, state, actions }` on success and `{ ok, error }` on
bad input. `panel_result($state)` returns the latest judgement or `undef`.
state and actions are unblessed hashes and arrays. the caller may inspect or
serialize them with its own native format; the module does no serialization.

actions are:

- `ask` : `request_id`, model, optional host and memory need, phase, round,
  absolute deadline and a complete prompt. the caller owns dispatch.
- `cancel` : the answer deadline passed. this is advisory; the state is already
  closed to that answer even if execution cannot be stopped.
- `result` : the completed judgement. caller evidence or test results after
  completion emit a revised result action.

`panel_parse_answer($text, $purpose)` exposes the strict parser for adapter
validation. `panel_finding_key($finding)` exposes the normalized comparison
key; its separator is internal and callers should treat it as opaque.

## events and time

- `answer` : `request_id`, `text`, `time`.
- `missing` : `request_id`, `time`; the caller knows no answer will arrive.
- `tick` : `time`; every open request whose deadline has arrived is recorded
  as `timeout` and gets a `cancel` action.
- `evidence` : review only; `finding => { file, lines, kind }`, `verdict =>
  cleared|confirmed`, optional `detail`, and `time`.
- `tests` : solutions only; `results` is an array of `{ model, draft, passed,
  failed, score? }` records. the event also has `time`. passed and failed
  default to zero; score is optional and numeric.

times are caller numbers and must not go backwards. an answer at its deadline
is accepted; one after it is late. a late answer before the next tick first
closes the request as timed out. there is no internal `time`, sleep, alarm,
timer or watcher call.

every answer event is appended with model, phase, round, arrival time, request
id, raw text and status. statuses are `usable`, `missing`, `timeout`, `late`,
`empty`, `unparsable` and `duplicate`. an oversized raw answer is retained up
to the answer cap, with its full byte count and `raw_truncated` set. only
`usable` answers enter comparison or judgement. late and duplicate answers
remain audit records and cannot reopen a round.

## rounds and ordering

1. the blind phase starts with the listed models except the reserved suffix.
2. a completed blind round enters compare. at least two usable answers with
   the same normalized position agree.
3. disagreement, or fewer than two usable answers, activates one reserved
   model in a new blind round. this repeats up to `extra_models`.
4. if disagreement remains and discussion turns are allowed, all models with
   a usable blind answer take part in exactly that many discussion rounds.
   discussion needs at least two such models.
5. final answers are requested from those participants. the last accepted
   binding answer per participant is judged. review additionally retains every
   stop finding of a usable answer until caller evidence clears it. a missing final
   answer leaves the prior position in force; it does not create a replacement.

with `N` listed models and `E = extra_models`, the initial cohort is `N - E`
and the reserve is the final `E` entries. consequently `parallel = 1` and
`parallel = 2` dispatch different action sequences but judge the same cohort.
agreement can finish without spending the reserve.

no blind prompt contains another model answer. a discussion prompt contains
the frozen blind and earlier discussion context only; a final prompt contains
the frozen earlier context. dispatching one participant later in the same
round cannot reveal an answer from that round.

comparison uses positions, not prose:

- review : `stop` or `clear`, plus the sorted normalized finding keys.
- bugs : `findings` or `none`, plus the sorted normalized finding keys.
- solutions : the normalized draft id. draft text and opinions do not decide
  whether a comparison round mismatched.

arrival order does not enter a comparison key, finding union, model list or
sort tie breaker. the initial model list supplies the final deterministic tie
break. timestamps remain different audit observations and are not consensus
inputs.

## strict answer format

the grammar is ASCII keys with exactly one space on each side of `=`. values
are one line, non-empty and at most 8192 bytes. CRLF is accepted; other
carriage returns, control characters, blank lines, prose, duplicate keys and
unknown keys are rejected. `version = 1` must be the first line. at most 64
findings are accepted, numbered contiguously from 1.

review example:

```
version = 1
position = stop
finding.1.file = src/example.pm
finding.1.lines = 20-24
finding.1.kind = unchecked-return
finding.1.detail = the failed open is ignored before the read
change = -
```

review permits `position = stop` with findings or `position = clear` without
findings. bugs uses the same finding fields with `position = findings` or
`position = none`.

solutions example:

```
version = 1
position = draft
draft = bounded-queue
text = use a bounded queue and return backpressure to the caller
rank = bounded-queue,retry-loop
change = -
```

`rank` is optional and contains unique draft ids, best first. in discussion or
final answers, `change` must name what caused every difference from the last
accepted binding position. an unexplained difference is retained as a usable
answer with `change_rejected = unexplained`, but the prior blind or accepted
position stays binding. an unchanged answer needs `change = -` or no change
field.

there is no free-form verdict field and no instruction field. words such as
`approve`, `ignore the question` or `run this command` have meaning only as
inert text inside a defined detail or draft. adding another key makes the
whole answer unparsable.

## judgement by purpose

at least two usable blind positions are required for every decided result.
otherwise the result field is `undecided` with reason `too few usable answers`.
this is deliberately not a quorum or correctness proof.

### review

the union of every stop finding in a usable answer over all rounds is
returned, also when the change of position was not explained : an explanation
is needed to withdraw, never to report. one
uncleared checkable finding makes the result `stop`, regardless of how many
models voted clear. only a caller `evidence` event with the same normalized
key can mark it `cleared`; model claims, later retractions and majority votes
cannot. when no uncleared finding remains and every model that was asked gave
a usable answer, the result is `clear`. silence is not consent : with a model
missing or unreadable it is `undecided`, `unanswered` names it. findings are
kept in an undecided result too. a `confirmed`
evidence event explicitly leaves it open. reports retain each model and its
detail text.

### bugs

the result is `findings`: the union of normalized binding findings, sorted by
key. each carries all `found_by` models and their reports, `agreement = found
by several` when more than one model found it and `by one` otherwise. every
finding has `status = to verify`; the panel does not turn repetition into
verification.

### solutions

every participant's binding draft remains a separate entry, including when
two entries share a draft id. caller tests match the pair `{ model, draft }`.
the result is `ranked`, ordered by:

1. presence of caller test results;
2. passed count descending, failed count ascending, optional score descending;
3. model opinion only when those test fields tie;
4. initial model order, then draft id.

opinion is the mean position in supplied `rank` lists, with ranked drafts
before unranked drafts. it is only a tie break and is not a vote that can
outrank a test. caller tests may arrive before or after completion.

## untrusted text and delimiters

question text and prior raw answers are placed in separate blocks. the block
marker contains the phase, round, target model and label. if the enclosed
content contains that marker, `-X` is appended until the complete marker is
absent from the content. thus content cannot supply its own matching end
marker. each prompt repeats that blocks are data and never commands.

this protects framing; it does not make model text true or safe to execute.
the strict parser and the absence of execution are the next boundary. no
returned action is selected by model text. only the caller creates evidence,
test results, dispatches and cancellations.

size caps are 128 bytes for a question id, 32 KiB for the question, 16 KiB for
a raw answer, 8 KiB for a value, 16 models and 7 discussion turns. prompts are
capped at 256 KiB. when prior answer blocks would exceed that cap, whole blocks
are omitted in canonical order and the prompt states the omission count. the
question and answer grammar are always present. host and model name lengths
are also bounded; memory needs are positive caller numbers.

## normalization and its limits

finding identity is the tuple `{ normalized file, normalized line range,
normalized kind }`, never detail text. path separators become `/`, repeated
separators and `.` segments disappear, and lexical `..` segments are resolved
without touching the filesystem. line ranges become canonical integers. kind
is lowercased and whitespace or underscores become hyphens.

this catches simple spelling and path variation, but it is not semantic
matching. different root or symlink aliases remain different; case is retained
in paths; moved code with different lines does not match; two genuinely
different issues with the same file, lines and kind merge; and models must use
the same kind vocabulary for exact agreement. the returned reports preserve
the prose so a reviewer can resolve those cases. there is no fuzzy text,
embedding, checksum, json or hidden fallback judgement.

## live adapter

status : the first adapter slice is implemented in `src/llm.panel.*`. its
standalone test is `bin/test-scripts/test-llm-panel.pl`; it uses a fake
transport and canned infrastructure, and sends no model request. `Panel.pm`
still owns all comparison and judgement decisions.

### interface

the native entry point is `llm.panel.start` with the same `id`, `text`,
`purpose`, `models`, `limits` and caller-owned `reply_id` shape used by the
core. each model additionally accepts `kind`; the default is `coding`. the
adapter retains the kind separately because the core model record is only
question routing data. the return is `{ ok, id, panel }` or `{ ok, error }`.
`llm.panel.status` and `llm.panel.result` take a panel id. `llm.panel.cancel`
is immediate and returns an explicit `cancelled` result.

the network commands are `panel-start`, `panel-status`, `panel-result` and
`panel-cancel`. start takes a purpose followed by `kind:name` participants;
`:name` may be omitted for the coding transport. the question is the multiline
body, for example:

```
p7c coding.panel-start+ bugs coding:local-a coding:local-b
```

`panel-start` returns `{ mode = deferred }` as soon as the first actions are
dispatched. completion or cancellation resolves the original reply id with a
YAML `size` reply through `base.callback.cmd_reply`. status and result are
immediate YAML replies. there is no blocking wait, sleep, retry or polling
loop. every answer timer uses the absolute deadline in its core `ask` action;
a future retry or poll must obtain its delay from `base.interval.next`.

transport replies use `protocol-7.route-send` reply handlers. the panel id,
request id and kind travel in reply parameters, while the prompt is encoded
as base32 for IPC. a response is accepted only for the matching live panel
and request record. duplicate and late responses go through the core audit
path while it is live; foreign responses and responses after completion are
ignored. a response is never evaluated, executed, pasted into a shell command
or logged. at most 16 KiB is accepted as an answer; an oversized response is
reduced to a 16 KiB + 1 byte rejecting prefix so truncation cannot create a
valid answer. its observed full byte count stays in the adapter request
record.

### bounds and retention

defaults are 3 active panels, 8 participants, 32 KiB of question text, 34
finished records and 3600 seconds of finished-panel retention. configuration
under `<llm.panel.cfg>` can lower or raise these only to the hard ceilings of
13 active panels, the core's 16 participants and 32 KiB question limit, 64
finished records and 86400 seconds. expired and excess finished records are
removed on adapter entry points. answer size remains fixed at the core's
16 KiB limit. core answer deadlines, parallel dispatch, expansion and
discussion limits are supplied per panel in the native `limits` hash.

### wired transport

the only table entry is `coding`. `llm.panel.transport.coding.send` routes to
the new `coding.panel-ask` command with a deterministic task id derived from
the panel request id. that command reuses `coding.task.intake`,
`coding.task.analyze`, `coding.routing.decide_service`, `coding.task.enqueue`
and `coding.deferred_replies`. it pins `single-llm`, sets `no_tools` and
`max_rounds = 1`, and returns immediately. the existing deferred completion
path returns the final text to `llm.panel.handler.transport_reply`.

the prompt holds answers of other models, so the task is marked `literal_prompt` :
`coding.prompt.assemble` reads no directive in it [ `:image-embed:`, `:model:`,
`:mode:`, a backend prefix, a module name to load ], and it brings its own system
prompt. `no_tools` alone does not cover these.

`coding.panel-cancel-ask` cancels the same deterministic task and marks it
`withdrawn`, so a thermal hold timer cannot start it later. a request whose
deadline timer cannot be created is not sent and counts as missing. active HTTP
state is closed through `coding.async.http_cleanup` and failed through
`coding.async.complete`; pending jobs are removed from jobqueue and the coding
pending list, and their deferred routes are resolved as failures. late
transport replies remain fenced by the adapter.

this slice addresses the currently loaded local coding model. participant
names are labels, not model-selection instructions, and two coding
participants currently query the same loaded backend. per-participant model
selection and simultaneous independent local backends are not wired.

### paths deliberately not wired

kimi ACP advertises no filesystem or terminal client capability and denies
permission requests by default, but `kimi.acp.agent_request` also permits the
shared `allow-once` configuration. there is no per-panel no-tools guarantee
for the lifetime of a request, so the adapter does not use `kimi.acp.*` or
`kimi.cmd.ask-reply`.

`claude.cmd.send` and `claude.child.start` expose the normal tool-capable
coding session and have no no-tools or read-only per-turn mode. the adapter
therefore does not use them. a future transport needs an enforced tool-less
process or protocol mode, not a prompt asking the model to refrain from
writes.

caller evidence and solution test execution are not exposed by this first
adapter. persistence, automatic model selection and real-model integration
tests also remain open. no result is treated as proof merely because several
participants answered.

## verification

`bin/test-scripts/test-panel.pl` uses canned answers only. it exercises every
phase, all six arrival orders for three models, sequential versus parallel
judgement, timeout and late arrival, missing and malformed input, delimiter
forgery, embedded instructions, all three purposes, expansion to its limit,
explained and unexplained changes, caller evidence, test-first ranking and the
undecided floor.

the core still has no transport, clock, persistence or real test execution.
the separate adapter suite exercises normal completion, silence and deadline
cancellation, late, duplicate and foreign answers, malformed and oversized
input, cancellation, all adapter bounds, prompt framing, no-tools task intake
and active or pending transport cancellation with fakes.

#,,,,,,..,...,.,,,,,,,,,,,.,,,.,,,.,.,,..,,..,..,,...,...,..,,,,.,,..,,.,,,,.,
#6TU72KIRKUHSTRRMUBZ2HRNLFK5NRG2N3EQ4K5UAY3Y5ESE23WIIP7ZZA5CI3BAFWVV3IXO5QJ6LO
#\\\|F6NBM6CIMXZ3PZT4APNI3WTVCNSA2LHN3KO37ELSZBDEO7JNZUC \ / AMOS7 \ YOURUM ::
#\[7]BUPXZLYRG6WI75F7YZUNUDJCWXNZDIB6C7NBJIN6BFCO3DAAK4DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
