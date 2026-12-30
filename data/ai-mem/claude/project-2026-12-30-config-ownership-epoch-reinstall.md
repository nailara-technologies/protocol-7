---
name: config-ownership-epoch-reinstall
description: design 2026-12-30 : per-file config key ownership [ reload drop, filters, forensics ], profiles, time as validator, epoch reinstall + overlay, local change comments
metadata:
  type: project
---
design thread with Taeki 2026-12-30, after 129 [ d340c6f1e4 : reload clears + rebuilds own <zenka>.cfg ].

**1. key ownership [ next generic step ]** : `loaded-configs` already lists the files ; add which keys each file set
[ order kept, includes counted to their include ]. on reload : keys a file no longer sets and files gone from the list
drop their keys [ last remaining setter wins ] ; a changed include list no longer means "restart needed".
**2. security, dual use** : filter rules per file namespace [ warn first, never only block ] + forensics : unexpected
namespace mixing, files overwriting each other, visible without disallowing. removals matter too : whitelisting makes a
removal close, not open. but a removal can fall back to a safe default and still switch off observation [ log level,
capture ] : mark such keys [ e.g. class observability ], log their removal higher, report to another zenka.
**3. profiles over strict specification** : a profile = a known include [ shared-params, base-commands .. ] with its
expected namespace ; zenki declare profiles, only the remainder gets looked at -- includes stay the minimizing unit
[ same layering as cfg/base-commands ].
**4. time as validator** : a key visible through many reloads \ reviews earns trust [ "was meanwhile looked at" ] ;
young mixes get attention. slow first, then realtime.
**5. epoch reinstall** [ earlier idea : servers expire, a week ; epoch more balanced ] : counters risk buildup in long
running installs -- lossless reinstall from the clean template, forensic overlay capture of old vs template. fits
[[main-standby-disk-alternation]] : template on standby, roles switch, the old disk is the overlay. local changes get
looked at within an epoch, flow back into the template [ continuously optimized default ], never forgotten.
**6. local change comments** : `## :local: why: .. route: <template|profile|host|drop> until: <ntime>` [ all four pass
is-true + harmony ; expires: also passes ; local: reason: keep: note: intent: fail ; framings pass too : ::local: :.until.: ; chains share colons and read as namespace paths : :reason:local: :reason:depend(s): :local:route: pass, :local:reason: :local:until: :local:keep: fail -- format open to experiments, fixed when a forensics zenka reads it ] -- overlay review sorts by them, only unnoted changes need a human.
**7. forensics zenka** reads the same comments during operation : expired until:, unnoted changes, note vs reality
drift -- the epoch overlay then only confirms.

**Why:** a coherent roadmap from the reload fix to install lifecycle. **How to apply:** 1 first [ small brief on
loaded-configs ], 2+3 build on its table, 5-7 with the disk alternation work. related [[handover-2026-12-30-night]].

**8. namespaces, local to global [ Taeki, same evening ]** : TRUE resolves to unique [ FALSE = too ambiguous for the
referenced context ]. chains add context until unique : `:reason:local:`, `<epoch>:<key>:<name>`
[ data/tasks/epoch-validity-search-protocol.md ], `Q: <ntime> : .. .: A!` [ bin/question ]. local -> global is
contextualization too : chain length gives uniqueness, many references give the global attribute -- no central
register, a reference cloud \ rhizome, discoverable by following references. global true-only filesystem namespace :
n7fs + checksum addressing [ CHECKSUM-NESTED-ADDRESSING-AND-EPOCH-VALIDITY.md ] + epoch scoping.

#,,.,,..,,...,,.,,,.,,.,.,..,,,.,,.,.,..,,,,.,..,,...,...,,..,,,.,.,.,,,.,.,,,
#TG6JYFJFCSLMGRQSVZPYAVCNPG2DDJR56UTWRHXHURKMWPS6HHOOPCOFDI7A5HCAFQDDR7YNQ2KC6
#\\\|HQICXYJRNPAS625SV4DKZOUH7ZKUPJHOUJWYO3ZIFDHYFGFX37Q \ / AMOS7 \ YOURUM ::
#\[7]UBJFBSIW4GB54TLAIHAQX2WVRU5FY2MUEY7DD6QA7HZU7WTBNWAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

**9. security as nested rings [ Taeki, same night ]** : best possible \ practical security per context, honest about
each layer's limits -- layers exist in parallel anyway. multi-channel proof + risk-aware strategic disclosure [ video
can read PINs \ handwriting now : GPT-6.3 Astra demos 2026-12 ]. cascade encryption [ categorically different
families, independent keys ], movement through the network as a layer [ roaming, :adopt-zenki:, epoch reinstall,
blind replicas ]. depth is a dimension : attacks must coordinate across independent rings at once -- only if the rings
fail independently [ diversity, no shared library \ key ]. rings : categorically different like independent networks,
nested. the core protects the agreement [ work arrives anonymized, uncorrelatable ], outer rings protect the
participants' operation + privacy. 5 of 7 consensus [ TASK-CUBE-CONSENSUS-ARCHITECTURE.md ] = the compact,
forensically self-expanding minimum keeping values + results true [ 5 = TRUE ].
**10. low friction** : a functional structure with low friction self-stabilizes while losing mass [ dedup ] ; effort
spent propping up integrity marks where it is not harmonic yet. comfort = low friction with the people around it
[ cold-queue takes more GPU work on freezing nights, less on hot ones ; discomfort ends in a poweroff ].

#,,,.,.,,,,..,,,,,,.,,,..,,..,.,,,..,,...,...,..,,...,...,.,,,.,,,.,,,.,,,...,
#6DOGAPEWHSSZU6IA4EPQB2TTCNYGSP4736KJW5POGUINANNWVAPVE4DZRTHSFXUCGRVOXAX72EANQ
#\\\|RIXK6LQFKA7M6Q7IHM5NQZZUD4B67YAO5SPDCBUELVQDLX2MH4U \ / AMOS7 \ YOURUM ::
#\[7]6WU7IQRBKWQFWBDORPBKZDLZM7P5VCPFYVQQK4URUKQ6XAWOUYDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

**11. signed deployments + the last-to-die shell [ Taeki, 2026-12-30 day ]** : the v7-zenki managed `source` zenka
applies signed deployment requests [ target commit by checksum, zenki to reload, test gates, rollback ] ; with
signatures the route is irrelevant [ cube, ssh, relay, even DNS -- own DNS servers direct when the setup allows ].
signed receipts : withholding is not silent, a missing receipt reroutes. likelier than hostile : the path the upgrade
is meant to fix is down -> route diversity is a requirement ; dead-man switch : no signed "still reachable" after a
deploy -> the host rolls back. replay protection [ ntime, nonce, epoch window ], revocation. complement : a shell \
exec zenka that is the last to die -- preloaded, mlocked, own socket, built-in commands [ no disk, no fork \ exec ],
signed one-shot commands, active only when the regular path is broken or stalled ; resilient like a rootkit but
declared and visible, key offline, drastic actions possibly 5 of 7, every use logged AND analyzed in real time
off-host, multi-channel alerts to the real admin for containment + repair. design start : PATH-ROLES.md deploy notes.

#,,,,,,,.,..,,,,.,,..,,.,,,..,..,,,.,,...,..,,..,,...,...,...,,,,,,,,,,,.,..,,
#RCFTSGDK4337CYS6MPOC6AILWCIHZ66VROEGQZIP37XEN7HA3MTPHJUBBL3FYRKHZK4Q224MGXFZG
#\\\|W3CNLD5ZDAAECVSNL4YCPKMTAC2URLDHWCLWXCDR7WQS5SLDP6D \ / AMOS7 \ YOURUM ::
#\[7]U5JVUMIIA4MPBG235PVGYTCPTHFPCM72J7TAJVCG72YTUFTHIIDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
