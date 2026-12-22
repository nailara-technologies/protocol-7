# standby disk upgrade

design study, 2026-12-22. the running system remains the known-good system while the other enrolled disk is upgraded, tested, and offered to the next normal reboot. roles change only after a clean snapshot boot and a successful first real session.

## decisions

- one new `standby-upgrade` zenka owns the state machine and all durable attempt records. it drops privileges after starting a small root worker, following the `debian.start.apt_child` pattern.
- the root worker has fixed operations for identity checks, private mounts, target-chroot package work, target-only grub work, VM lifecycle, and teardown. it accepts no shell text, paths outside the attempt workspace, or arbitrary package commands.
- `osf-cache[standby]` downloads into a dedicated writable staging cache. completed archives survive restarts. verified segment receipts allow an interrupted file to resume without trusting unverified bytes.
- the existing `debian` zenka keeps managing the running host. standby package work never goes through its running-system install queue.
- `v7-zenki` mediates suspend and firmware transitions. it already owns host power operations and the verified one-shot `BootNext` precedent.
- only `root_a` is upgraded in the first design. `root_b` remains available for reinstalls and experiments. no package, grub, checksum, copy, or VM setup step targets `root_b`.
- promotion first sets one-shot `BootNext` to the tested disk. the saved `BootOrder` keeps the old disk first. after the first real session and hardware checks succeed, `BootOrder` changes to the new disk first with the old disk second.
- a failed snapshot boot or failed first real hardware validation produces one user-visible test-failure message. routine waits, refusals, retries, and successful completion remain in the small progress element and its detail view.

## facts from the existing tree

- `bin/p7-host-build` identifies a disk by an exact serial from its layout, refuses duplicate serials and busy devices, and expects per-disk volume-group names. the two-root profile provides EFI, `root_a`, `root_b`, swap, and `/data`.
- the builder writes fstab and crypttab by UUID. its further-system grub entries also select filesystems by UUID and disable os-prober. its EFI installation uses the removable path with no firmware write.
- `debian` starts its root runner before `root.drop_privs`, serializes package jobs, validates names again in the root process, and handles output asynchronously. its queue is process state, so the standby job needs its own durable journal.
- `osf-cache` persists versioned native YAML holdings through atomic temporary-file replacement. it fetches 64 KiB leaves from several holders, verifies each leaf against a BMW384 merkle tree, verifies the completed archive again, and only then renames it into the cache.
- the normal `osf-cache` instance reads the running system's apt lists and cannot write the root-owned system archive cache. a standby-specific instance therefore needs its own lists and archive directories.
- `v7-zenki` stays root and owns suspend, RTC wake, and power-cycle operations. its power-cycle path validates `BootNext` by reading it back and undoes it when a later step fails.
- the current desktop notification dialog is a stub. the menu already has a provider-update route, so the small progress element can use that route while the test-failure message needs a real notification surface.

## disk-pair enrollment and ownership

automatic discovery can inventory devices, but it cannot make a disk eligible for writing. eligibility comes from a root-owned pair registry created from the two host-build layouts or by an explicit owner enrollment action.

each disk entry contains:

- host identity and pair identity
- disk serial and, where firmware supplies one, another stable hardware identifier
- expected device size and complete GPT partition UUID inventory
- EFI partition UUID and expected removable loader path
- PV UUID, volume-group name and UUID, and the expected logical-volume inventory
- filesystem UUIDs for EFI, any separate boot partition, `root_a`, `root_b`, and `/data`
- the root-slot assignment and the inner identity record expected in `root_a`
- the enrolled firmware boot number and the firmware device-path binding, once firmware enrollment exists

volume-group names remain distinct per disk and retain the host-build truth and harmony checks. the registry contains no device names such as `sda`, since those names can change.

### recognizing the running disk and root

the worker resolves the running root filesystem from the mount table through its filesystem UUID, logical volume, volume group, PV, partition, and parent disk. it compares that whole chain with the registry. the other enrolled disk is the standby candidate.

the selected root slot is read from the registry and checked against the inner identity record after a read-only mount. an empty, inconsistent, or experimental root is not upgraded silently. it becomes a reinstall request for the owner instead.

### recognizing a writable standby

a candidate must pass all of these checks immediately before every write-capable phase:

1. exactly one physical disk matches the enrolled serial and other available hardware identifiers
2. its size, partition UUIDs, PV UUID, volume-group UUID, logical volumes, and filesystem UUIDs match the registry
3. the target PV belongs only to the expected volume group and resides on the candidate disk
4. no duplicate volume-group name or UUID exists on another attached disk
5. no candidate filesystem, swap, mapping, or logical volume is mounted or active outside this attempt's private namespace
6. the read-only mounted `root_a` inner identity record matches host, pair, disk, slot, and filesystem UUID
7. its fstab, crypttab, and initramfs inputs refer to the enrolled disk and expected slots
8. the running root and running EFI partition resolve to the other disk

a mismatch closes the attempt without a write. device disappearance and reappearance requires the full check again, even when the new device name equals the old one.

### foreign and dual-boot disks

an unregistered disk is ignored. the worker never activates all visible volume groups, mounts a disk to discover whether it looks useful, runs os-prober, or chooses a candidate by size, label, or device order.

an enrolled disk with an additional or changed operating-system partition fails the exact inventory check until the owner enrolls the new layout. a dual-boot installation on any unregistered disk therefore has no influence on package planning, grub generation, firmware selection, or VM device assignment. grub contains explicit Protocol-7 entries only.

## components and privilege boundaries

### `standby-upgrade` controller

the controller runs as the Protocol-7 service user after startup. it owns scheduling, native records, cache requests, package-plan comparison, progress publication, detail queries, and recovery decisions. it cannot mount a filesystem, open a raw disk, change firmware, or access another user's session.

on two-disk hosts it starts with the base service set so recovery does not depend on an on-demand request. startup always performs journal reconciliation before accepting a new attempt. only one attempt per pair exists, and a host-local lock prevents two controllers from starting one.

### root worker

the controller forks this worker before `root.drop_privs`. startup validates the worker and library ownership as the Debian root runner does, clears inherited module-loading environment, and registers the child with `v7-zenki` for lifecycle management.

the worker uses a private mount namespace with private propagation. its command set is specific to the phases below. device paths, UUIDs, package plans, firmware entry identifiers, and VM arguments are validated against the attempt record on every call. file descriptors not needed by an operation are closed, especially descriptors for the running disk.

the worker is root for raw identity reads, exact volume-group activation, optional encrypted-volume opening, mounts, chroot, package and initramfs changes, target EFI writes, firmware reads and writes, and final synchronization. it drops to a dedicated unprivileged VM user for QEMU after opening only the required read-only backing descriptor, temporary overlay, and KVM descriptor.

### `osf-cache[standby]`

this instance has a service-user-owned attempt cache and a copy of the target's apt lists. it reuses the existing archive-name quoting and multi-holder merkle fetch. the controller asks for a batch of exact archive anchors from the frozen plan.

completed archives are reusable after any restart. a native per-file receipt records the expected size, merkle root, verified leaves, and partial-file identity. on resume, a leaf counts only when its receipt and partial extent pass verification. all other leaves are fetched again. completion retains the existing whole-file verification and atomic rename.

the distribution mirror remains the fallback after the holder lookup policy is exhausted. apt still validates repository metadata and downloaded archives at the distribution boundary. Protocol-7-owned records use versioned native YAML and BMW384 identifiers.

### `v7-zenki`

`v7-zenki` asks the controller for suspend preparation before setting an RTC alarm or starting suspend. it also performs the firmware transition through a narrow internal operation that reads back the result.

at every boot it starts reconciliation early enough to resolve an interrupted real-boot attempt before another upgrade begins. it does not package-upgrade the running host as part of this work.

### desktop and detail access

a `standby-upgrade` menu provider supplies phase, a small determinate or waiting indicator, and an optional next-reboot marker. `protocol-7-menu` renders it using the host's existing visual style.

owner-only status and history commands expose the attempt id, enrolled disk identities, package counts, plan changes, verification results, VM log, firmware state, and recovery reason. secrets, vault values, and raw credentials never enter these records or views.

## durable native records

the pair registry lives below `/etc/protocol-7` on each enrolled root. runtime state lives below `/var/protocol-7/standby-upgrade` with these logical records:

- `pair` records the enrolled identities, next attempt sequence, and last committed role generation
- `current` records the active attempt id, phase, desired recovery action, and update counter
- `attempt` records source and target identities, root slot, frozen package plan, archive batch, checksums, test evidence, saved firmware state, timestamps, and terminal reason
- `handoff` is the small boot-boundary record present on both roots with the same attempt id and sequence
- `archive-receipts` track verified cache files and resumable leaves
- `manifests` hold sorted path, type, size, and BMW384 digest entries for root and EFI content, with explicit volatile-path exclusions
- `history` retains terminal attempts and condensed logs in native form

record replacement uses a same-directory temporary file, file synchronization, atomic rename, and directory synchronization. a phase record is written before its externally visible action and again after its verified result. corrupt or unsupported records stop automation rather than being discarded.

the active root and target root receive the same handoff before promotion. at later role transitions the controller updates the peer record through an identity-checked private mount. reconciliation compares both records when both disks are available and uses the highest fully valid generation. an ambiguous generation favors the old boot order and requires no package rewrite until resolved.

## state machine

### `idle`

there is no active attempt. the scheduler waits for an enrolled pair, AC power or an allowed battery policy, suitable temperature, free staging space, and no owner pause.

a missing standby, foreign disk, incomplete enrollment, or unavailable dependency returns here with a detail reason. these conditions produce no user message.

### `detect`

the controller asks the worker for the running-root chain and candidate identity. it records source disk, source root, candidate disk, target `root_a`, and their immutable identifiers.

success enters `claim`. any ambiguity returns to `idle`. if this is recovery, the recorded identities guide reconciliation instead of selecting a new target.

### `claim`

the controller allocates the next pair sequence and attempt id, writes `current`, and takes the single-attempt lock. the worker repeats identity checks and creates the private attempt workspace.

success enters `mount-inspect`. interruption repeats the claim only after the old lock owner is gone and both identity chains pass again.

### `mount-inspect`

the worker activates only the target volume group with a target-PV filter, opens only enrolled encrypted mappings when configured, and mounts target `root_a` read-only. any separate boot partition and EFI are also read-only. `/data`, swap, and `root_b` stay unmounted.

the worker checks the inner identity and boot configuration. success records the pre-upgrade package and boot manifests and enters `plan`. failure tears down in reverse order and returns to `idle` or `needs-attention` according to whether owner action is required.

### `plan`

the target apt metadata is refreshed using the target's sources, suite, architecture, and keyrings. temporary name resolution belongs to the attempt and is removed during teardown. package services are prevented from starting in the chroot.

a simulated distribution upgrade produces the exact install, upgrade, and removal plan with package versions and architectures. suite changes, a request that cannot resolve noninteractively, removal of a protected boot or Protocol-7 component, and an unexpected modified-configuration conflict park the attempt for owner review.

the controller freezes the metadata and plan, copies the target lists to the cache instance, and enters `download`. if metadata changes before apply, the state returns here for a new plan.

### `download`

`osf-cache[standby]` fulfills the frozen archive batch from verified local holdings, peers, and then mirror fallback. the small progress element reflects verified bytes and archives.

when all archives are present, a target-chroot download-only rehearsal uses the same frozen metadata and staging cache with external network disabled. it must prove that the whole plan is available without another fetch. success enters `ready-apply`.

this state is safely resumable across sleep and restart. completed files remain valid, verified leaf receipts resume, stale requests are cancelled, and incomplete or changed files fail verification rather than entering the cache.

### `ready-apply`

the worker rechecks identity, free space, package plan, and archive completeness. it writes the pre-apply manifest and marks the attempt `apply-started` before making the target root writable.

controlled suspend waits at this boundary. an owner cancel returns to download or idle after read-only teardown. success enters `apply`.

### `apply`

the worker binds only the required pseudo-filesystems, a minimal target device view, and the staging archive directory. the running system's block devices, `/data`, and package cache are absent. external network is disabled.

the exact frozen distribution upgrade runs noninteractively with modified configuration files preserved and every new conflict recorded. target service starts and restarts are suppressed. package hooks see only the target tree and target boot devices.

success enters `boot-config`. a package error enters `recover-apply`. a controlled suspend request waits for apply and teardown to finish. an external sleep, process death, or power loss is recovered by the journal and package database inspection.

### `recover-apply`

the worker repeats identity checks and mounts the target read-only for inspection. it records interrupted package transactions, unfinished configuration, lock ownership, and available archives.

no other package manager may still be alive. the worker then completes pending package configuration and the frozen plan using the staged archives, returning to `boot-config` only after package checks pass. if the plan cannot be completed offline, the state returns to `download` with the same attempt and a revised verified batch.

### `boot-config`

the worker updates target initramfs content as required by the package plan and ensures an explicit stable grub entry for target `root_a` by filesystem UUID. a matching test entry uses the same kernel, initramfs, root selection, and normal arguments plus the attempt's test marker.

os-prober remains disabled. the normal default entry remains `root_a`. a one-shot test-selection mechanism chooses the test entry only for the VM.

the worker regenerates target grub configuration inside the chroot. the removable EFI loader is installed or repaired only on the target EFI partition and with no firmware write. BIOS installation, where enrolled, likewise names only the target disk. no bootloader command receives the running disk.

success enters `verify`. interruption repeats target-only grub generation and all verification before any test.

### `verify`

package verification requires a clean package audit, no half-installed or half-configured packages, consistent dependencies, and exact agreement with the frozen install, upgrade, and removal plan. any retained configuration conflict is listed for the owner and blocks promotion until its policy is accepted.

boot verification requires matching kernel and initramfs files, a valid default entry, the explicit test entry, target-only root UUID references, the expected removable EFI executable, and target-consistent fstab and crypttab references.

the worker streams regular root, boot, and EFI files into the native BMW384 manifest. volatile runtime paths, logs, the attempt's own journal, package caches, `/data`, swap, and `root_b` have explicit exclusions. a second pass after the VM must reproduce this manifest exactly.

success synchronizes the target filesystems, records `verified`, unmounts deepest first without lazy detachment, deactivates only the target volume group, and enters `test-prepare`. a busy mount blocks progress and keeps the old boot order.

### `test-prepare`

the worker repeats disk identity and confirms no target mounted or active component remains. it creates a temporary copy-on-write overlay and temporary virtual firmware variables in the attempt workspace.

the real standby disk is the only disk backing made available to QEMU. its backing descriptor is read-only and snapshot mode directs every guest write to the temporary overlay. no running disk, host data path, host device, USB device, or host filesystem share is passed through.

success enters `test-boot`. any setup error returns to `test-prepare` for a bounded retry or to `needs-attention` for a missing VM dependency, without changing firmware.

### `test-boot`

QEMU runs with KVM, virtual UEFI, the temporary variable store, and generic virtual hardware. it has no external network route. the VM sees a writable virtual disk backed by the read-only real disk and disposable overlay.

a test-only boot path starts the installed system, reaches the normal service set, starts a graphical or configured test session, and emits the attempt id plus explicit boot and session markers on the serial channel. the same path shuts the VM down cleanly. the test path is inert under the normal grub entry used for real boot.

success requires the correct attempt marker, clean root and service startup, a live Protocol-7 session, a graphical or configured session, and clean shutdown. timeout, kernel failure, missing marker, session failure, unexpected reboot, QEMU exit, or host-log evidence of a backing write enters `test-failed`.

after every QEMU exit the overlay is closed and the real target manifest is checked again. a changed real disk is a safety failure and can never promote.

controlled host suspend is deferred during the VM. if an external suspend interrupts it, wake discards the overlay and runs a fresh test after full identity verification.

### `test-failed`

the worker closes the VM and all target resources, retains the condensed serial log and failure evidence, clears any pending test selection, and leaves the saved firmware order unchanged.

the controller publishes one test-failure message with a details action. automatic package downloading may continue in a later attempt only after the owner selects retry, since repeated promotion candidates with the same boot failure would otherwise generate noise.

### `needs-attention`

this terminal state covers owner decisions and environmental blockers that are not failed boot tests. the worker closes target resources and preserves the package plan, logs, and recovery point. examples are an identity-layout change, an unattended encryption secret that is unavailable, an unresolved package conflict, and a missing VM dependency.

the detail view explains the required action. there is no popup. after the owner resolves it, reconciliation resumes at the earliest phase whose inputs changed, with full identity verification before any write.

### `ready-promote`

the verified attempt waits for the normal next reboot. the progress element shows readiness without requesting a reboot. controlled sleep and RTC suspend cycles are allowed.

immediately before promotion the worker rechecks both disk identities, target manifest, enrolled firmware entries, and current firmware state. any change returns to the appropriate earlier state.

### `promote-next`

the controller writes matching `awaiting-real-boot` handoffs to source and target roots and synchronizes both. the handoff contains attempt sequence, source and target firmware bindings, expected target root UUID, saved `BootOrder`, previous `BootNext`, and test evidence id.

`v7-zenki` sets one-shot `BootNext` to the target's enrolled firmware entry and reads it back. persistent `BootOrder` still has the source first. failure restores the previous one-shot value, keeps the saved order, and returns to `ready-promote` with details.

success enters `awaiting-real-boot`. there is no automatic reboot and no success message.

### `awaiting-real-boot`

startup on either disk reconciles the handoff before scheduling other work.

on the target, the controller verifies the running disk and root UUID, then enters `real-session-check`. on the source, a handoff with no committed outcome means the target did not complete its trial. the controller restores the saved order, clears stale one-shot selection when present, records the fallback on both roots when possible, and emits the test-failure message.

because `BootNext` is one-shot, a subsequent reboot naturally uses the old order even when the failed target could run no Protocol-7 code. firmware boot selection remains available for the immediate failed-boot case.

### `real-session-check`

the target must reach the same normal session level expected of that host and complete real-hardware checks. KVM evidence cannot satisfy these checks.

- the running root and EFI chain must equal the tested target
- package state and target boot manifest must still agree with the verified attempt, allowing only declared runtime paths
- the configured desktop or session must be usable
- expected WLAN hardware must be present, its configured connection must associate and obtain an address when WLAN is the selected uplink, and power-save behavior must match the hardware profile
- TLP must start cleanly, load the expected ThinkPad configuration, and report the configured charge thresholds and active AC or battery policy
- `/data` must mount from the target's enrolled filesystem and the local n7fs replica must pass its startup consistency checks

a failure restores the source-first order, records the failed real trial on both roots, and emits the same test-failure category of message. the next reboot uses the source disk. a session that has simply not happened yet remains pending without a failure message.

success enters `commit`.

### `commit`

the controller writes committed handoffs to both roots, advances the pair role generation, and then sets `BootOrder` to the new main disk first and the old disk second. it reads the order back and clears obsolete one-shot state.

the new main is now eligible to upgrade the old disk in a later attempt. a firmware failure at this final step preserves or restores the old order and leaves the reason in details. the verified package and boot evidence remains available for diagnosis.

the progress element returns to idle without a success notification.

## suspend, RTC wake, and restart behavior

suspend preparation has three answers:

- `ready` means a durable boundary is already present. this applies to idle, download after receipts are flushed, ready-apply before the write marker, verified, ready-promote, awaiting-real-boot, and terminal states
- `cleanup` means a read-only inspection or planning operation can close its private mounts and then answer ready
- `defer` means apply, package recovery, target boot writes, final checksum synchronization, QEMU, or firmware mutation is in progress

`v7-zenki` sets the RTC alarm only after ready. an RTC cycle may therefore sleep through download waits and retry delays, while the short apply and test windows keep the host awake. retry timing uses `base.interval.next` rhythms rather than fixed linear delays.

after wake, the controller treats elapsed network operations as unknown, cancels stale replies by attempt and request sequence, verifies persisted receipts, and resumes the recorded phase. timers are recreated rather than assumed to have fired during sleep.

after a Protocol-7 restart, the root worker is reattached only when its registered pid, attempt id, and operation sequence still match. otherwise the worker is stopped and the operation is reconciled from disk and package state. no completion is inferred from a missing process.

## failure handling

### power loss

the running disk has received no package or bootloader upgrade. its attempt journal identifies the last action. on the next boot, identity checks precede all recovery.

- during metadata or download, verified cache content is reused and the rest is fetched again
- during apply, the target enters `recover-apply` and completes package configuration before any new plan or test
- during grub or verification, the target repeats those phases and receives a new manifest
- during teardown, the worker checks mounts, mappings, and volume-group state explicitly and finishes only the attempt's cleanup
- during the VM, the overlay is discarded and the real target must match its pre-test manifest
- during handoff or firmware mutation, both records and firmware are read back. the saved source-first order is restored unless a complete committed generation proves otherwise

### standby missing or replaced

a missing disk pauses the attempt without selecting another device. disappearance during a writable phase is treated like power loss for that target. a replacement disk must go through explicit enrollment, since matching a model or device name is insufficient.

### test boot fails

no promotion occurs when the snapshot test fails. the old order and old one-shot state remain active, target resources are closed, logs are retained, and the user receives the single test-failure message.

a first real boot that cannot reach a session uses the one-shot fallback to the source on the following reboot. the source records and reports the failed trial. real WLAN or TLP failure follows the same source-first fallback.

### package or cache failure

missing holders move to mirror fallback. unavailable mirrors, insufficient space, inconsistent package state, changed metadata, and configuration conflicts remain detail-level states. the running system is never used as a substitute package target, and no partial target can reach VM promotion.

### foreign or ambiguous devices

the attempt closes before activation or mount whenever identity is incomplete or duplicated. recovery never relaxes this rule. attaching another installed system does not alter the explicit grub entries or VM device list.

## safety invariants

1. the running root is never the package-upgrade target
2. a disk becomes writable only after the full enrolled identity chain and inner identity agree
3. target selection uses immutable identifiers rather than device names
4. `root_b`, target `/data`, target swap, and all unregistered disks remain outside the upgrade mount set
5. all packages required by the frozen plan are present before the apply marker
6. target package hooks and grub operations see only target devices and explicit Protocol-7 entries
7. QEMU receives only the standby backing, opened read-only, with all writes in a disposable snapshot
8. pre-test and post-test manifests prove that the real standby did not change during the VM
9. firmware promotion is read back and has a recorded source-first fallback
10. the first real session and hardware checks precede persistent role alternation
11. every restart reconciles durable state before issuing another write
12. user messaging is limited to a failed snapshot or real-boot trial

## same-kind copy extension

the alternation memory also allows one upgrade and test to seed another same-kind root. that extension can consume the verified package plan and file manifest, but it needs a separate copy state with destination identity, filesystem creation or reuse policy, per-file verification, boot UUID regeneration, and another snapshot boot on the destination.

a copied root receives new host-independent filesystem and boot configuration only where the layout requires it. host keys, user data, and attempt records are not cloned blindly. the main disk's `root_b` remains excluded, and a copy is promoted only after its own real destination passes the same verification gates.

## owner questions

1. should firmware enrollment create named entries for both disks once during host build, given that the current builder installs only the removable EFI path and leaves firmware unchanged?
2. is one-shot `BootNext` followed by persistent `BootOrder` after real-hardware success the desired alternation policy, including its need for a following reboot after a dead first real boot?
3. is `root_a` always the production slot on both disks, with every standby `root_b` equally reserved for experiments?
4. does the required snapshot session mean a graphical Protocol-7 test session, an actual automatic desktop login, or both?
5. when Ethernet is docked, should WLAN validation be informational, and which TLP measurements are mandatory before committing the new main?
6. must local n7fs replica health block commitment, or may holders reconcile after the new main commits?
7. should an owner retry a failed VM test manually as proposed, or may one automatic retry run for a clearly transient VM failure?
8. how should unattended access to encrypted standby volumes work when a layout enables LUKS?
9. which VM memory, CPU, and elapsed-time limits suit the X220T without making the running desktop sluggish?
10. should the same-kind copy extension remain a later phase, and which hosts are considered identical enough to share a tested root image?

#,,.,,...,..,,..,,.,,,.,,,..,,.,,,..,,...,...,..,,...,...,,,.,,..,,,.,,.,,.,,,
#V7WQKYJOWLVIR6WT6NP3A6CEXM26DTEWEKZHRDTQEIE6J7ATGZN6WQTXGP275ETSFYI236MKJS2TI
#\\\|EWZYPBGCJZRKWTX72XIBLSFX3DB2QDIEKRFYWJ6PSXJMXC3CIC6 \ / AMOS7 \ YOURUM ::
#\[7]CRXDC6XE4DYG2B7HVAXBBWTUMXEQ2IG3BCMXDWD4SO5LFPKRZMCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
