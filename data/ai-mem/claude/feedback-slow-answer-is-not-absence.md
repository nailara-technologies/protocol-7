---
name: slow-answer-is-not-absence
description: a request timeout must not declare a peer absent when it answered recently ; per-request timers race repeated requests
metadata:
  type: feedback
---

2026-12-03 : invoke-web asked models for the lease on every queue poll, each
request armed its own 5 s timer. one slow answer [ vram query under a busy
gpu ] fired a timer while a newer request was in flight -> "models gone" ->
the queue paused for a handover resumed without a lease. the same handler
also treated models' own 'pending or refused' as silence.

**Why:** absence decisions with side effects [ resume, spawn, give up ] built
on one timer per request misread load as absence.

**How to apply:** record the time of ANY real answer of the peer ; a timeout
only means absent when nothing came back for a long span [ 60 s ]. tell a
peer's own refusal text apart from a cube refusal. related : the other side
of a lease \ claim must state why it grants [ 'claim' ] so a grant is not
returned as "no work" [[feedback-route-send-buffers-timer-gets-event]].
also : `kill 0` on a pid of another user is EPERM -> looks dead ; check
/proc/<pid> instead [ a batch watcher reported 4 s for a running child ].

#,,..,,,.,..,,.,.,,..,...,.,,,,.,,.,.,,,.,..,,..,,...,...,..,,...,.,,,,,,,..,,
#MGS3EQCGKPY3TTR6UU4JNUFKGSOCMUM7Y3WAGRSZDAKRFAKZKO5A72Q643C5KKD2PAK42766IEQKW
#\\\|CM3NG7UEYVLY46DNNK2KF6JIBPFEPUEFQ537XFHGIWTFXZ772T7 \ / AMOS7 \ YOURUM ::
#\[7]DUSSEDJBJ2YY3GTXGEMYX2BTSGR6RUJJE5FVVOQGNYKSMQUM4GDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
