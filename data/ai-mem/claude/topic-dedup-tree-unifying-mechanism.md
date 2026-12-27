---
name: dedup-tree-unifying-mechanism
description: "the deduplication tree is the core mechanism that fully represents reasoning-chain validation, task-tree routing, coding-zenka tiered escalation, and templated-output QA as four applications of one convergence-vs-divergence primitive"
metadata:
  node_type: memory
  type: project
  originSessionId: f389ff82-5ffe-4566-bc0c-7ec2e472fbe6
---

## the core claim

the **deduplication tree** [[topic-reasoning-chain-repository]] is not one of
several related ideas — it is the single mechanism that **fully represents**
the others. confirmed directly by the user: "it is the one that can fully
represent the others." everything below is a perspective/application of the
same primitive, not a peer alongside it.

## the primitive, stated once

run the same generative task across **multiple independent attempts**
[ different models, different runs, different perspectives ]. **convergence
is the validation/confidence signal** — independent attempts reaching the same
root/conclusion is what makes it trustworthy, not any single attempt's
internal confidence or a grader model's say-so. **divergence triggers
forensics** — where/why did the attempts branch, not "which one is right."
**converged results amplify into reusable templates.** this is exactly
[[topic-reasoning-chain-repository]]'s own stated mechanism: "deduplicate
reasoning chains — same root reached independently = high confidence...
converging chains → new templates (amplified)... diverging chains →
forensics."

## the four applications, and why each is the same mechanism

1. **reasoning-chain validation** [[topic-reasoning-chain-repository]] — the
   original conception. small-model naive pattern recognition + large-model
   structural depth + convergence across independent runs = ground truth, not
   hallucination.

2. **task-tree routing** [[topic-task-tree-design]] /
   [[topic-task-coordination]] — deciding which branch to trust, retry, merge,
   or escalate in a multi-parent task graph is the same "converging branches
   reinforce, diverging branches need forensics" logic, applied to task
   execution outcomes instead of reasoning-chain roots.

3. **coding-zenka tiered escalation** [[coding-zenka-improvement-pipeline]] —
   "is this attempt good enough, or do we need another pass / a stronger
   model" is a degenerate **1-vs-1** case of the same convergence check
   [ tier0/tier1 already landed ; this generalizes it to N-vs-N ].

4. **templated-output / commit-message QA** [ this session's starting point ] —
   instead of one model drafting and a second model "reviewing" [ a grader
   relationship ], it is more correctly N independent attempts where
   *convergence itself* is the confidence signal — not one model grading
   another's prose.

## what makes the dedup tree automatable at scale — the missing piece this session supplied

you cannot cheaply check whether independent attempts converge if the output
is free-form prose. **format-template matching + regex-verifiable structure**
is what turns "do these N independent attempts actually agree" into something
a machine can check, not something requiring a human or an expensive
LLM-judge call every time. structured, template-matched output is also what
makes the converged result usable downstream **as regular zenki data** —
the same standard any other zenka's output already meets — rather than a side
channel a human has to read. this connects directly to [[topic-reasoning-namespace]]'s
template system and to the general project throughline in `topic-network-as-computer`
/ `topic-namespace-tree-intelligence` [ structured network-native data, not prose ].

## why this is worth building now, not later

the project's own bar for generalizing [ "wait for two or three independent
pressure points," see `topic-hybrid-namespace-routing` ] is met: reasoning-chain
validation, task-tree routing, and coding-zenka tiering each independently
already want this shape, and templated commit-message QA is a fourth, cheap,
high-volume proving ground. high-throughput exercise [ every commit, not just
rare high-stakes paths ] tends to shake out a shared engine's edge cases fast,
for free, just from volume — usually stabilizing the underlying machinery
faster than low-frequency edge-case usage would.

## status

vision-level, not yet a design doc. no implementation, no chosen first
concrete build target beyond the observation that commit-message QA is the
cheapest place to start. next step, if/when picked up: a refinement-loop +
threshold-based-scheduling design doc, in the style of the AMOS7::SHM design
series [[topic-amos7-shm-phase1]], grounded in whatever of
[[coding-zenka-improvement-pipeline]]'s tiering machinery is reusable as-is.

#,,,,,.,,,,,.,.,.,,.,,..,,,..,.,,,.,.,,.,,.,.,..,,...,...,...,,,,,...,,,.,...,
#D54AAPB63NBTBUPDJCKEVFLYIHGHLSQ2JKDLBTF7O7YXSA4HSI65GJE2DZFNEBRYZJVSIMMLTWXTE
#\\\|TXPLQVL6SFXQ7MQYQOK3L7YIDDKYSUF4WX6YUQDPRBY3UUSME7G \ / AMOS7 \ YOURUM ::
#\[7]PS2FYOV6QQ4G36SCTDPMZ77THVAJHQALTVH7NIY37LEOCH4R42DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## inherited attention [ Taeki, 2026-12-27 ]
a new attribute of dedup-tree nodes : a shared frame \ layout \ style node carries not only content but the
ATTENTION it imposes -- where to look, what is current, what order, what matters. instances below it inherit
that attention without restating it [ a style transfer passes it on with the style ]. ties to frame intelligence
[ the structure steers, near invisible ] and to giving models our own uis [ project-2026-12-27-character-zenka-idea.md ] :
the composite kitten view [ current large, history strip ] is the first concrete node -- every view deduplicated
against it inherits how to be read, by models and by people.

## colour as the tree [ Taeki, 2026-12-27 ]
fits "all colors accounted for" [ data/md/development/VORTEX-LAYER-IRIS-CONNECTION.md, template 9 vortex :
hue family = namespace \ entropy type ] : the hue drift ranges and intensity ranges ARE the tree -- branches are
hue ranges, nesting narrows them. an item's total value is its position in it [ or its branch nodes ], so its
colour is its address and inherited attention reads straight from intensity : salience = how bright its branch is.
all items together account for the whole spectrum, proportions exact.
one mechanism, many readings [ Taeki ] : the same proportional dedup-tree multiplication serves attention priority,
search match highlighting in a data set, distribution maps, and the processing history on a processing substrate
field \ node array -- each is a weighting multiplied down the tree, shown as intensity within the branch hues.
models get the same live overview \ dynamic dashboard of these readings, with history [ Taeki ] : an anomaly is
visible at once as an imbalance in the field, so a model becomes curious about it without having seen it before.
after one investigation the pattern is graphically known : a recurrence is recognized on sight and reported like a
dashboard reports, with the latest findings attached -- curiosity for the new, recognition for the known.
feedback stream over static patterns [ Taeki ] : "normal" is learned continuously from the stream, so it drifts
slowly along with the network ; static patterns describe an earlier network state and silently go stale.
the grid guards against destructive drift [ Taeki ] : parameters mapped onto cube geometry keep a fixed frame -- the
baseline may drift inside it, the geometry does not. live proportion changes can re-balance the parameters against
the geometry, so slow decay shows as a shape leaving its cell instead of becoming the new normal.
layers by time scale [ Taeki ] : fast layers [ curves, graphs, thresholds ] show the moment, proportions move slower
and are more stable -- pin them as the reference the fast layers balance around.
nested rebalancing [ Taeki ] : the network rebalances as a whole AND each layer rebalances on its own by the same rules
-- that is what makes it stable. like the contextualized resource pools : their buffers keep the functions they supply
running and give enough time to reorganize, so no change has to be absorbed all at once.
the buffered delay pays for itself [ Taeki ] : a rebalance that waits a moment computes one response that weighs all
priorities together, instead of sequential reactions that each fix one thing and risk congestion or oscillation.
the stream is not the entropy master [ Taeki ] : everything can still be sequentialized into the available slots for
execution, but the order must come from a proportional parent logic -- a sequence on its own decides by arrival, not
by balance.
ties to spatial and temporal compartmentalization [ Taeki ] : proportions decide space [ which cell, which node ]
and time [ which slot ] by the same tree, so distribution is never added on afterwards -- it is a native part of the
algorithm itself.

#,,..,,.,,...,,,.,,,,,,..,,.,,,.,,,,.,.,,,.,.,..,,...,...,,.,,.,,,,..,.,,,.,.,
#5EDTPMQK675HO3Z36PIKCU6WG4SR5EHYCHFVVLSYJZ42X45YQIUKRUXAZPPEH4KFR2JWIUROACCOM
#\\\|PBURTMTDHJHSPKRVAE2UYT4BRBCSHRIV4VXRF4SUFDLJVT76YUT \ / AMOS7 \ YOURUM ::
#\[7]GARXHLWRJTFSVRSBNRI4UM2J7UV6LPQNS5KKIYOFUSWIG3SMKKBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
