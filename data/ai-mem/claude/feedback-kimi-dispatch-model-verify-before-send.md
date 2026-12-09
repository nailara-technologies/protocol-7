---
name: feedback-kimi-dispatch-model-verify-before-send
description: verify the exact kimi_dispatch model string before sending, not after -- restarting from scratch instead of session_catchup+kimi_continue wastes tokens even though the session is always recoverable
metadata:
  type: feedback
---

Dispatched a task with `model: "k3"` (full `kimi-code/k3`, 1M context, more
expensive) when the intent was `kimi-code/k3-256k` (see
[[reference-kimi-k3-256k-model]]) for a well-scoped single-file bug fix.
Caught mid-run by the user; reacted by `TaskStop` + full re-dispatch from
scratch, which cost real session tokens for a mistake that a 5-second
check against existing memory would have avoided.

**Correction:** the re-dispatch-from-scratch reaction was itself wrong,
not just wasteful. I assumed a run stopped before printing its own
"resume this session" line had no recoverable UUID. It does --
`session_catchup(client: "kimi")` (no `session_id`) lists recent kimi
sessions with their UUIDs regardless of whether the run ever completed a
turn or printed its own resume line; the session log exists on disk as
soon as kimi starts, not only at completion. So the actual mid-run
model-swap path is: `session_catchup` to find/confirm the UUID, then
`kimi_continue` with the corrected model -- never `TaskStop` + restart.

**Why:** kimi sessions support switching between k3 model variants
mid-session via `kimi_continue` with no reported issues, and the session
is discoverable via `session_catchup` at any point after it starts, not
just after it finishes. There is no state where restarting from zero is
actually necessary for a wrong-model catch.

**How to apply:** before calling `kimi_dispatch`, check
[[reference-kimi-k3-256k-model]] (or equivalent current model reference)
for the right model string for the task's scope. **STALE as of the
2026-09-17 alias rename below -- don't follow the old `k3-256k`-vs-bare-`k3`
split literally, read the rename note first.** If a wrong model is
discovered after dispatch, at any point, use `session_catchup(client:
"kimi")` to find the session UUID and `kimi_continue` with the corrected
model -- do not `TaskStop` and re-dispatch.

**ROOT-CAUSE FIXED 2026-09-17, same session, commit `aa6d7f6c3`**: the bare
`k3` alias now means the 256k-ceiling variant; the expensive full-context
one is now explicitly named `k3-1m`. This wasn't just a config tweak --
per the user, it fixes the actual mechanism behind every recurrence below.
The recurring mistake was never really "forgot to check context size
separately from reasoning quality" (a discipline/memory framing) -- it's
that reaching for "k3" is a *reasoning-quality* thought ("this needs
k3-tier correctness"), and the old naming silently smuggled a *context-size*
commitment into that same word, with nothing about the name itself
signaling that coupling. **General principle, stated directly by the
user: align a mnemonic to the natural thought flow that reaches for it,
don't design safety to depend on remembering an unstated fact.** The
fix is naming, not a checklist: the option someone reaches for by default
(bare `k3`, thinking "quality") is now the cheap one, and the expensive
outlier has to be named explicitly enough (`k3-1m`) that picking it is a
deliberate act, not an accident of the natural mnemonic. Also worth
noting: fixing this doesn't recover the tokens already lost to past
recurrences -- but it's not merely "worth it going forward" in the
abstract either. Every session between when this was first noticed and
when the rename actually landed paid the same tax again; the savings
compound with how early the real fix lands, not just whether it
eventually does. See [[feedback-fix-immediately-reduces-cognitive-load]]
for the same point made more generally.

Current, correct guidance post-rename: bare `k3` (or `k3-256k`, still a
working explicit alias) for anything correctness-critical regardless of
file count -- it's the default, cheap-by-design option now. `k3-1m` only
when context genuinely exceeds 256k or video input is needed -- deliberately
the unambiguous, harder-to-reach-for name for the expensive path.

**RECURRED 2026-09-17**: dispatched a ~7-file, task-doc-driven
implementation (a coding-zenka state-machine extension) on plain `k3`,
reasoning correctly that the task was concurrency/correctness-critical
(worth k3-tier reasoning) but never checking whether the *context*
actually needed the full 1M ceiling -- it didn't, the whole file set
was a handful of Perl modules + one task doc, nowhere near 256k. Same
underlying miss as [[kimi-dispatch-pattern]]'s 2026-08-15 note ("k3
reasoning tier" and "needs >256k context" are two independent
questions; picking k3 only answers the first). User caught it same
turn by asking "would k3-256k also have worked?"

**refined mechanism, per user citing kimi's own API docs**: switching
between k3 variants via `kimi_continue` has **no disadvantage** as long
as the session's context still fits the target variant's ceiling at
switch time -- kimi only auto-compacts first on an actual context-size
mismatch (e.g. session grew past 256k, then continuing on `k3-256k`).
So a wrong-tier-for-context dispatch is *not* just recoverable, it's
recoverable at zero cost in the common case: don't hesitate to
`kimi_continue` a running `k3` session down to `k3-256k` (or the
reverse) purely because the model differs from the last call --
only worry about it if context has actually grown past the smaller
ceiling.

**k3 cost data point** [ 2026-10-05, osf-cache stage 4 ] : ONE
stage-sized k3 run [ ~22 new modules + 200-check harness, concurrent
state ] took kimi's 5h window from 18% to 100% and the 7d window from
40% to 56% -- it finished the work but hit the quota during cleanup.
the comparable stage 3 on k2.8 used ~18% of 5h. pick k3 only when its
reasoning is clearly worth roughly 4-5x the quota ; otherwise k2.8 plus
a careful review [ which caught the real defects in both stages anyway ].

**2026-10-07 harness batches on k2.8 [ data point ]** : 5 jobs [ ok() sweep 18 files, 7 drifted harnesses, full 50-harness inventory, two regression tests ] took kimi 7d ~90% -> 100% ; all passed review, no real corrections. kimi stops at **100 steps** mid-task ["Max number of steps reached"] -- `kimi_continue` the same session with a status recap + "be economical with steps", it resumes fine. give it : harness-only scope, "never weaken a check, report real src bugs instead", cite-the-commit for drift, `timeout -k 5 N` + cleanup for forking harnesses, and a pre-fix run [ `git show <fix>~1:<file>` ] to prove a new regression test fails without the fix. gotcha on my side : `pkill -f <pattern>` inside a bash loop whose own command line contains <pattern> kills that shell [ exit 144, later commands silently skipped ].

**data point 2026-10-21** : small, tightly briefed k2.8 jobs [ one module + its tests, or an audit with a report ] cost ~1 % of the 7d window each -- five such jobs fit into the last ~5 %. brief = files, exact semantics, test cases, 'do not commit \ sign', report shape.

**2026-10-30 : K3.1 low = new default [ owner ]** : K3.1 on the low setting costs ~1 % of the 7d window per task -- over 2x less than k2.8 -- at the best result quality seen from kimi so far. prefer it over k2.8 \ k3 for dispatches ; both are the dispatch defaults -- a bare kimi_dispatch already uses K3.1 low, no model arg needed.

**2026-11-13 : cost per tier, N7FS review rounds** : K2.8 Preview high [ 50 % promo rate ] = 7d +2..3 per finding [ ~500-1000 lines + tests ] ; K3.1 HIGH on a permission-model change [ forced-command receiver, signed deletes, ~900 lines ] = 7d +8 \ 5h +18. K2.8 high on finding 3 [ incremental receipts ] = 7d +3 \ 5h +7 ; its tests checked report state lines only and missed two counting bugs -- review the counts, not the labels. owner : worth it at any price for security-sensitive code holding valuable data -- fixing later costs more. use K3.1 high for permission / crypto / data-loss paths, K2.8 / K3.1 low for the rest.

**2026-12-09 : the kimi plan is about twice the claude plan [ owner ]** : the last 1 % of its 7d window holds more than it looks -- a text-only or one-profile task left the counter unchanged. at week end keep sending small, easily taken over tasks until the counter really stops, not when it reads 1 %.

#,,,.,..,,,..,,..,,,,,,.,,,,.,...,..,,,,.,,..,..,,...,...,...,.,.,.,,,,,,,..,,
#DPNOESVJ7ACGP3Y7QZN4IDTXFH3OL6Z7CMEYL4CDOGUEZMAKKWSBBC4WFMKS253AN5DGRIFH7YDTC
#\\\|XKKIEZIDPUSEPHIFNRUYOQRL3NS2KGT5Q4FZ2ZSYMRJEIOZ3ETX \ / AMOS7 \ YOURUM ::
#\[7]AIGCXH76RVHXCWH6YN2QTKNTULUHYEIRXUF4RM74DJA5M4XJEQBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

**k3.1 measured [ 2026-10-29, owner : the vendor publishes no cost, users find out ]** :
thinking low, thermal step 1 [ new shared module + 2 handler rewrites +
2 zenka.v7 + 2 whitelists, spec-precise prompt ] = 5h +2.0 \ 7d +1.0.
quality : clean refactor, ONE real bug [ `$store //= {}` on a lexical ->
orphan hash when the caller's node was undef ] -- review every k3.1 diff
for data-node ownership. strategy : claude = review \ decisions \ live
debugging ; k3.1 low = precise-spec implementation, one step per dispatch.

#,,,.,.,.,,.,,,,.,.,,,,.,,,.,,...,,.,,...,,,.,..,,...,...,,..,.,,,.,,,...,,.,,
#NWWC7O4C3NTKEATEKXYFQYG6AFQXDY47MYN6OAHSP7SEPRFQYCTYKD6H3W2UWPGXCO3IF5UQRJ3TQ
#\\\|Y6WVL5FG5VVE3M4SLAVUUY52HWL4RG6RHT4YGYX5SKDPYSNQTC4 \ / AMOS7 \ YOURUM ::
#\[7]AYUKIV3FW5RBL4PCJ3UK3XVBZ77JDN3AAYE74WU5EQ6RDESIAQBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
