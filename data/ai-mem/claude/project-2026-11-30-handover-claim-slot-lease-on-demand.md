---
name: session-handover-claim-slot-lease-on-demand
description: 2026-11-30 late : stuck claim slot after gpu yield fixed, coding asks the lease only with gpu work, models.claims view, grace 247 s ; claim priority plan [ later ]
metadata:
  type: project
---

continues [[session-handover-lease-temp-perl-dunst]]. commit 06c750a59d, pushed.
coding + models reloaded \ restarted with it ; NOT yet seen through one full live
handover -- first check next session.

## fixed

- "claim capacity reached" with coding holding the lease and idle : the yield
  released the claim by coding's own `task-<x>` id, models keys claims by the task
  zenka id [ e.g. XGSJCZY ] -- coding never learns that id. nothing was released,
  the paused coding task was never resumed [ only a same-id re-enqueue resumed ],
  the next yield paused it again -> level 0 `invalid transition paused`
- now : yield keeps the claim [ touch renews it ], pauses once [ skips already
  paused ], `coding.gpu_lease.resume_tasks` resumes on BOTH resume paths :
  verify_inference_startup [ init spawn ] and helper.resume_task_queue_for_backend
  [ lease grant spawn + self-test -- verify does NOT run there ]
- send_request \ http_error : no second pause, no retry for a yield-paused task
- coding asks the lease only with gpu work [ `coding.gpu_lease.has_work` ] :
  spawn gate, after a yield, and coding.task.enqueue asks when gpu work arrives ;
  a grant without work is released at once
- deadlock avoided : gpu unloaded -> 0 slots -> models never claims -> coding never
  asks. inference-status reports `lease_model_id`, set-local-models counts it
- `p7c models.claims` : read-only claim listing [ age, touched, lease, instance ]
- models.cfg.gpu_lease.grace 120 -> 247 s [ cfg/shared-params ] : editing prompts
  \ picking reference images outlasted 120 s, two needless round trips

## lessons

- a coding restart frees models claims cleanly [ coding-online releases the old
  instance's ] ; a models restart would leave the task zenka claim up to 600 s
- the models lease 'waiting' list outlives a coding restart : `p7c
  models.gpu-lease-release coding` clears it
- log files : /var/log/protocol-7/darksun-11.<zenka>.zenka.log [ protocol-7 owned ]

## plan, later : claim priority

when gpu work grows past images + jobsite assessments [ owner 2026-11-30 ] :
- priority on the task \ claim -> how long a lease holder keeps the gpu before
  handover : low = full grace, normal = part, urgent = handover at once
- one scale for both sides : invoke-web renders rank too [ a batch render does not
  push an urgent coding task aside ], models compares, no per-zenka special case
- delays from base.interval.next [ lease type ], never literal
- minimum hold for a fresh holder unless clearly outranked : no equal-priority
  ping-pong
- likely categories : interactive render [ user waiting ] \ batch render \ coding
  task a user waits on \ background coding [ assessments, sweeps, model batch ] \
  maintenance [ self-test, reviews ] -- set the levels from the real mix, not now

#,,,,,.,,,,,.,,..,,,.,.,.,,,.,..,,..,,.,,,,,.,..,,...,..,,,.,,,,,,..,,.,,,...,
#7BOUBHBH3S334YFUXQWGTRS3YM5EXDBH6MTV4XPA3E2FQIOACN5EAAT27OZVGQJCEEA74K7S636VC
#\\\|3ZJAXS2XIFRRQ5HHVQQYC7QETCXXGCECRY6DINC2NVUFLXP5CSA \ / AMOS7 \ YOURUM ::
#\[7]SXWV6L2VC23KVIRRVSBNXIV3NSEXNDIJWWQYFOXUURFTNQJK54CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
