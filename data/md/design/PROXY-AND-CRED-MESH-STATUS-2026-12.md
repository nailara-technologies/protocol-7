# proxy exit routing and cred-mesh : status and next slices

written 2026-12-22 [ read only study, base 217f164493 ]. sources : PROXY-EXIT-ROUTING.md, CREDENTIAL-FABRIC-INTEGRATION-AND-UI.md, CREDENTIAL-LAYERS.md, src/proxy.* [ 28 files ], src/cred-mesh.* [ 47 files ], src/transport.* [ 21 files ], cfg/zenki/proxy, cred-mesh, credentials, bin/test-scripts, git log of those paths. nothing was run : no zenka started, no network. what the code does at run time is read from the source, not observed. host and exit names are generic [ exit-a, host-a ].

## 1. proxy

### staged plan of the design [ section 6 ]

| stage | state | evidence |
|---|---|---|
| 1 records [ `range_class`, `region`, `traffic_budget`, role `exit` ] | **not built** | `host-edit.record.field_names` is `name addresses link_user ssh ssh_port transports af pin_from owner owner_key roles user_groups`. the three words appear in no file of src, cfg or data/yaml. the block table has no seed entry and no file |
| 2 wiring [ proxy reaches transport, registry keyed by exit, socks5 handle, owner marks ] | **built, not exercised live in this study** | commit cde6f72001 [ 2026-11-20 ] : `transport` is in the proxy's `modules.load`, `transport.registry` keys are `quality{exit}{type}{dest}`, `demoted{dest}{exit}{type}`, `active{dest}{exit}`. `transport.handle.quic-hysteria` returns a connected socket through `transport.handle.socks5`. `transport.profile.match` reads `cfg/transport-exit-groups.v7` [ site group -> exit endpoint ]. that file holds only a commented placeholder, so no site group is marked and nothing is routed through an exit yet |
| 3 learning [ visit log with exit and outcome, site-yaml status per class, connection signals, probe, owner mark command ] | **not built** | `proxy.log.visit` still writes count, last visit, template and a stub quality [ `0.5 generic \ 0.9 passthrough` ]. no exit, no outcome. `site-yaml.fetch.backoff` is still one global delay. no owner mark command. the transport `probe.timer` exists but probes path quality, not verdicts |
| 4 capacity [ usage per exit, daily allowance, reserve, weighted pick, region binding ] | **not built** | no usage counter, no budget field, no weight in `transport.select` |
| 5 tunnel [ B2K channel, exit service on nodes, link supervisor ] | **not built** | `external.link.open` is the only link module. no channel \ exit service \ supervisor module. the transport handles are `direct-tcp`, `quic-hysteria`, `socks5` [ client ] and `udt-tunnel` [ stub ] |
| 6 new nodes as exits | **not built** | depends on stage 1 |
| 7 UDT, path parallelism | **not built** | `transport.handle.udt-tunnel` is a stub |

### the updates

| update | state | evidence |
|---|---|---|
| exit pool [ 2026-11-20 ] : two or more range classes | **not built** | needs stage 1. the proxy entry point exists |
| vpn providers as exits [ 2026-11-21 ] : generic `wireguard` exit in its own namespace, local socks port | **not built** | no module, no profile, no handle with that name. the socks5 client would be the proxy side of it |
| shared route knowledge [ 2026-12-11 ] : three kinds of exit use, rate-limit replacement, consensus sync, services graph | **not built, design only** | nothing in src. the proxy has no notion of the kind of use |

### other facts that affect the next work

- `proxy.transport.select` returns undef when `transport.select` is not co-loaded. today it is co-loaded, so the reply is real, but `proxy.handler.connection` still builds a fixed `transport` block [ `type direct, quality 1.0` ] in the context and `proxy.cfg.transport = direct`. whether the selected exit reaches `proxy.outbound.connect_or_use` on the CONNECT path needs one live check [ see slice P1 ].
- `proxy.template.passthrough.connect` and `proxy.template.passthrough` are the only users of `connect_or_use`. the direct fallback is a blocking `IO::Socket::IP` connect with a 7 s timeout : one dead target stalls the proxy loop for up to 7 s.
- `proxy.selector.zenka_assert` is a stub that always returns false. `proxy.selector.match` calls it as an integration point.
- CONNECT tunnels never show a status code, as the design says. verdict learning for CONNECT rests on the weak connection signals only.
- tests : none for proxy or the exit path in `bin/test-scripts/`. the only related tests are `test-credential-access.pl`, `test-host-edit-transport.pl`, `test-link-transports.pl`.

## 2. cred-mesh

### what works end to end today

- **slot registry and store** : `register`, `resolve`, `rotate`, `list-slots`, tier-1 store `store.local` sealed by the key-holder child, rotation strm to subscribers [ `subscribe_rotation`, `handler.rotation_strm` ]. proxy and transport subscribe and flush caches by slot [ `proxy.handler.cred_rotated`, `transport.handler.cred_rotated` ].
- **key holder** : `key_holder.parent` \ `.child`, ENCRYPT \ DECRYPT \ SIGN over a socketpair, child started before `root.drop_privs` so it holds the key file as root.
- **auth relay** : `request-authorization`, `approve`, `handler.auth-relay-reply` [ approval through protocol-7-menu dialogs or by command ].
- **ui** : `ui-show` with overview, slots, slot, relays, holder, rotation log : interactive up \ down \ select \ action \ input. the vault-edit console zenka [ d076aca830, 23a82adf02 ] edits values.
- **access narrowing** : `cfg/zenki/cube/access.zenki` now grants `cred-mesh.resolve` only to `proxy` and `transport` [ and subscribe, request-authorization to proxy ]. `test-credential-access.pl` checks that nobody else may call resolve \ rotate \ approve \ list-slots \ ui-show \ interactive-*. [ CREDENTIAL-LAYERS.md section 'today' still says every zenka may call them -- that text is stale. ]
- **transport use** : profiles name slots and resolve them through `cred-mesh.resolve` [ hysteria auth, udt psk ].

### what the designs promise and is missing

| item | design | state |
|---|---|---|
| caller check inside `resolve` and `rotate` | CREDENTIAL-LAYERS stage 1 : `owner` split into holder + `consumers`, refuse non-consumers, add `cred-mesh.resolve` to cube's `source_zenka` aliases | **not built**. only `cred-mesh.subscribe_rotation` is in `cfg/zenki/cube/command_aliases`. `cred-mesh.resolve` takes any slot for any permitted caller. access is per command, not per slot : `transport` can read a slot meant for `proxy` |
| `owner` routing | dead path `<owner>.credential.resolve` | still in `cred-mesh.resolve`. no module of that name exists, `handler.route_reply` only caches. returns a `pending` marker that never completes |
| one holder [ SEAL \ OPEN, aead, key split ] | stage 2 : `sessions.holder.*` takes over, cred-mesh loads it, old child removed | **not built**. `cred-mesh.key_holder.child` still has `ENCRYPT`, twofish cbc, zero iv, no mac, one scalar for two curves |
| key at rest | UI design phase 3 : twofish with a user phrase, unlock dialog | **not built**. `fabric.secret` is base32 0600, plaintext |
| devmod commands | gate under `access.devcmd` | `cfg/zenki/cred-mesh/zenka.v7` still lists `dump set get del exec-sub eval-code` in `access.cmd.usr.cube`, and `devmod` is in `modules.load` |
| grant v1 \ `provision` \ grants tab | stages 4 and 5 | **not built** |
| one type vocabulary, vault types | stage 3 | **not built** |
| host-bound exit secrets as grants | stage 6 | the profiles still resolve slots by hand-seeded registry entries |
| `credentials` zenka retired | stage 8 | not done. its archive password is derivable from what is on disk |
| UI phases 3a \ 3b \ 4 | unlock via menu \ headless fallback \ dashboard | not built |

### known bugs and todo comments

- grep of `TODO \ FIXME \ XXX \ not implemented \ stub` over src/proxy.* and src/cred-mesh.* finds only : `proxy.log.visit` [ quality stub ], `proxy.selector.zenka_assert` [ stub ], `proxy.selector.match` [ stub integration point ]. cred-mesh has no marker comments, its gaps are written in the designs only.
- `key_holder.parent` reads the child with a 7 s blocking select : a stuck child stalls the zenka loop.
- the key-holder ciphertext is unauthenticated and malleable.
- the transport handle lifetime [ pooled or per request ] is still undefined in the design.
- passthrough streaming : `clients.http.request` buffers the whole body.
- `seed.yaml.example` uses slot owners `transport` and `weather`, which can never resolve [ dead owner path above ].

## 3. what a small always-on host needs [ arm64, little ram ]

what is read from the tree [ not measured on a device ] :

- **runs there** : cube, v7-zenki, p7-log, system, proxy [ with transport co-loaded ], cred-mesh, `external` for links, host-edit. the `minimal` profile of `bin/p7-deps` is the server base and `v7-zenki` reads /proc itself [ 491fb8fb76 ], so no extra tool is needed for supervision.
- **perl modules [ per `cfg/zenki/*/deps/p-mod` ]** : proxy 25, transport 16, cred-mesh 23. the native ones are the cost on arm64 : Event, YAML::XS, IO::AIO, Crypt::Curve25519, Crypt::Ed25519, Crypt::Misc [ CryptX ], Digest::BMW, Compress::Raw::Lzma, IO::Socket::SSL, Protocol::HTTP2. all are C extensions : a compiler and headers must exist at install, or the build must happen once on a reference arm64 machine and be copied. the `deps/os/deb` lists are empty for proxy and cred-mesh, so system libraries [ ssl, lzma, aio ] are not recorded and must be checked by `p7-deps detect` on the target.
- **ram** : not measured. each zenka is one perl process that compiles its `deps/src-used` set [ proxy 28, transport 13, cred-mesh 24 modules plus `base`, `net`, `ui`, `ascii.frame` ]. expect tens of MB per zenka, with cube + v7-zenki + p7-log + system + proxy + cred-mesh as the floor. the proxy co-loading transport means one process for both. a measurement step is slice P0 below.
- **must not run there** : coding \ llm \ whisper \ opencv \ gtk viewer and menu \ x11 stack, `ascii.frame` desktop ui, anything that loads models. proxy and cred-mesh `ui-show` are text only and fine, but the graphical approval path [ protocol-7-menu dialogs ] does not exist on a headless host : use the console `approve` fallback [ scenario 6 of the fabric doc, untested ].
- **cred-mesh specifics** : the key holder child starts as root before drop_privs, so the service must start as root on the pi. `fabric.secret` is plaintext 0600 : on a device that can be lifted from a shelf this is the weakest point. the unattended-key question [ CREDENTIAL-LAYERS open question 1 ] is a precondition for a pi that holds real slots.
- **proxy specifics** : the blocking 7 s direct connect and the blocking key-holder read both stall one loop. on a pi that serves several clients, this is felt first.
- **exits from a pi** : a pi can be the residential last-resort exit of the exit-pool update, which is why upload and the visible home address matter. it should not carry stage 5 exit service for others until budget fields exist.

## 4. next slices

each is one coding brief, testable alone. order = how much it speeds daily work and makes hosts reproducible.

### proxy

1. **P0 live check of the stage 2 path** [ small, first ]. a test script plus one command `proxy.exit-status` : for a given domain print the marked exit, the chosen profile entry, the registry slot, and whether `connect_or_use` got a `socket` from the handle. test : with a fake socks5 server on a local port and a profile entry with `endpoint exit-a`, a marked group reaches the fake server, an unmarked one goes direct. result : stage 2 is known to work or the gap is named.
2. **P1 records** [ stage 1 ]. add `range_class`, `region`, `traffic_budget` to `host-edit.record.field_names` and `field_options`, role `exit` documented, detection offers candidates with their source, owner confirms. test : `test-host-edit-transport.pl` extended, values survive a write \ read, value_set refuses anything outside the list, nothing is written from detection without confirmation.
3. **P2 block table seed and reader** [ stage 3 base ]. a native-format file `data/yaml/web-proxy/block-table` [ native, not json ] with `site group x range class -> verdict, source, expires, evidence`, one query sub `proxy.block.verdict`, `transport.profile.match` skips exits whose class is `blocked` for the group. owner marks first, no learning. test : table with one marked pair, two exits of that class are skipped, an exit of another class is chosen, an expired automatic verdict is ignored, an owner mark never expires.
4. **P3 visit log with exit and outcome**. `proxy.log.visit` records exit, status where visible, connect result, replaces the quality stub. the 7 s blocking connect becomes a non-blocking connect with the interval from `base.interval.next`. test : a refused target logs `connect-refused` with the exit, the loop is not blocked during a slow connect.
5. **P4 owner mark command + site-yaml side of the table**. `proxy.mark <group> <class> blocked|allowed`, and `site-yaml.fetch.backoff` keyed per site group so a WAF refusal marks the verdict and does not slow other sites. test : two groups, one refused, the other's delay is unchanged.

after these : capacity [ stage 4 ], wireguard exit handle, tunnel [ stage 5 ].

### cred-mesh

1. **C1 per-slot consumers** [ CREDENTIAL-LAYERS stage 1, rest of it ]. split `owner` into holder + `consumers` in the registry, add `cred-mesh.resolve` and `rotate` to cube's `source_zenka` aliases so the caller is named, refuse non-consumers and audit. remove the dead owner-routing path. resolve parsing accepts the aliased `args` form. test : a consumer resolves, a non-consumer is refused and audited, `test-credential-access.pl` still passes. the proxy and transport callers keep working.
2. **C2 devmod commands out of the permanent list**. move `dump set get del exec-sub eval-code` from `cfg/zenki/cred-mesh/zenka.v7` to `access.devcmd`, as `credentials` does. test : extend `test-credential-access.pl` with these commands.
3. **C3 seed from host config** [ reproducible hosts ]. `seed.yaml` becomes a per-host input, taken from the root owned host-config overlay, with slot names `<record>.<use>`. test : a fresh `var/` on a clean directory registers the listed slots, a second start changes nothing, a slot with a missing consumer list is refused.
4. **C4 one holder with authenticated sealing** [ stage 2 ]. SEAL \ OPEN with chacha20-poly1305, label + slot as associated data, key split by hkdf, socketpair, store migration with a dry run. test : seal \ open round trip, a value moved to another slot fails to open, a flipped byte fails, old store is migrated and verified.
5. **C5 unattended holder key choice** [ needs owner answer, question 1 ]. implement the owner's pick : a key pushed after boot, or a hardware or systemd bound key. test : a restart without the key leaves resolve returning undef with a clear reason, not a crash.

after these : grant v1 and the grants tab, retire `credentials`.

### both, for the small host

- **H1 measure** : one command that starts the proxy + cred-mesh set on a given host and prints resident memory per zenka and the module compile time, run once on a development machine and once on the small host. test : output has a line per zenka and exits 0. [ same as P0 for the numbers that section 3 lacks. ]

## 5. open questions for the owner

1. exits : unlimited exit-a takes every group it is allowed for, or a configured share [ recommendation in the design : all allowed groups ].
2. which provider, range class and region for the old exit host and for exit-b : the repo does not hold them and must not hold real names. the class labels can be generic [ class-1, class-2 ] with the mapping in the owner's private notes.
3. is `local` ever an exit, or excluded by default.
4. proxy and transport : co-load [ built today ] stays the decision ? it costs one process and spares a cube round trip.
5. block table : on the owner's hosts only, with the public-service part synced by consensus later, as the 2026-12-11 update says. confirm that stage 3 builds the local table only.
6. defaults to set : reserve level, sticky idle expiry, verdict expiry, probe rate per site group.
7. interim exit with only ssh : own key for `ssh -D`, or wait for stage 5.
8. cred-mesh : is the plaintext `fabric.secret` acceptable on the small always-on host until C5, or must C5 come before it holds any real slot ?
9. `credentials` zenka : fold into cred-mesh [ the layers design recommends this ] or keep as the policy front ?
10. the small host as a residential last-resort exit : allowed at all, and for which site groups only.
11. is a public suffix list available offline for site grouping, or a small own list first.
12. should CREDENTIAL-LAYERS.md be updated to say the access narrowing is done [ it still describes every zenka having access ] ?

#,,.,,,.,,,,.,..,,...,,.,,,,.,,,.,.,,,,,,,,..,..,,...,...,..,,...,.,.,,..,,..,
#7NUZ334UE7I46DYZC26UKNJYYU7K5KXEES4PLKPMYGBCZ2FV3KC24GBWGIQHO62JB2M2DGL4NP2ZW
#\\\|YOWDJYRWJ5AYF3ZYIV2AMHKAYXDSDQGPQSYTFL5KYFHP42NHFBU \ / AMOS7 \ YOURUM ::
#\[7]XZCGDID4DMIN7UFHFKW5PVGL5LIUGXLMAFZCXZIJDEYETQB74CBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
