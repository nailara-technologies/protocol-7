# proxy exit routing : which address a site sees

draft 2026-10-21 [ owner + claude ]. design only -- no code, no config.
builds on todo HS4 [ proxy -> external link tunnel, incl. the 2026-10-21
'blocked ranges' append ], 3W5 [ jobsite fetch nodes, permanent links on
host-edit records ] and B2K [ bidirectional STRM channel ], on
[ HOST-SETUP.md ] [ host records ], [ AUTH-LINK-BINDING.md ] [ named
links ], [ CREDENTIAL-FABRIC-INTEGRATION-AND-UI.md ] [ proxy <->
transport wiring ] and [ PROTOCOL7_TRANSPORT_HIERARCHY.md ] [ UDT ].

## situation [ owner, 2026-10-21 ]

- a few sites block or misbehave from one provider's ranges [ provider A ]
  [ eu-1, eu-2 ] : stepstone.de answers both with a WAF block [ 3W5 ],
  some video streaming misbehaves too
- so the hysteria exit on eu-1 [ unlimited traffic ] sits idle and the old exit host
  [ 1 TB \ month ] still carries the local proxy
- us-1 [ another provider, us, 1 TB ] works ; two more nodes at us-1's
  provider are planned [ us-2, us-3 ] -> 3 TB for alternate
  routing. the same nodes are 3W5's fetch nodes : one node set, two uses

the problem is not transport quality. eu-1 is reachable and fast ; the
SITE refuses the address traffic leaves from. that is a second dimension
the transport layer does not have today.

## what exists today [ read 2026-10-21, base 44371eab1 ]

- **proxy** [ `cfg/zenki/proxy/zenka.v7` ] : 127.0.0.1:8118,
  `proxy.cfg.transport = direct`. `modules.load` does NOT contain
  `transport` -- transport is its own zenka [ `cfg/zenki/transport/` ],
  so `proxy.transport.select` finds no local `transport.select` and
  replies undef. every request then leaves through
  `proxy.outbound.connect_or_use`'s direct fallback [ blocking
  `IO::Socket::IP`, 7 s ]. the context's `transport` block is a fixed
  `{ type direct, quality 1.0 }` [ `proxy.handler.connection` ].
  [ the credential-fabric doc says the proxy 'already calls
  transport.select' -- the call exists, it never reaches the transport
  zenka. ]
- **CONNECT** [ `template-selector.yaml` : `request.method CONNECT ->
  tunnel.passthrough` ] : the proxy pumps bytes, it never sees a status
  code [ HS4 ].
- **transport registry** keys : `quality{type}{dest}`,
  `demoted{dest}{type}`, `active{dest}` -- `dest` is the requested
  domain. the profile entry's `endpoint` [ e.g. `atom:443` ] is where a
  transport goes, but it is not part of any key : a hysteria entry to
  the old exit host and one to eu-1 would share one quality \ demotion slot per site.
- **profiles** [ `data/yaml/transport/profiles/` ] : `default.yaml`
  [ direct-tcp ] and `atom.yaml` [ `destination: atom.host` -- a profile
  for REACHING that host, matched by destination, not one for leaving through
  it ]. `min_quality` knows `loss_max` only ; no cost \ budget weight.
- **quic-hysteria handle** returns `proxy_url` \ `proxy_host` \
  `proxy_port` [ default 1040 ] but no `socket` -> `connect_or_use` would
  still fall back to direct even if selection ran. `transport.handle.
  socks5` [ the shared socks5 client ] exists and nothing calls it.
- **udt-tunnel** : a stub until `UDT::Simple` is available.
- **host records** [ `host-edit.record.field_names`, the single
  authority ] : `name addresses link_user ssh ssh_port transports owner
  owner_key roles`. nothing about provider, location or traffic.
- **external links** [ `external.link.open` ] : encrypted named links
  [ auth-keypair v2 + pin, link-upgrade ], reused while alive ;
  reconnect with backoff exists only for orbital
  [ `external.orbital.schedule_retry` ].
- **visit log** [ `proxy.log.visit` ] : per domain -- count, last visit,
  template, a stub extraction quality. no exit, no outcome.
- **site-yaml** fetches see content and status [ `site-yaml.async_fetch.
  reply` : the real http status, else 599 ] but its backoff is ONE global
  delay [ `site-yaml.fetch.backoff` ] -- a WAF refusal slows every site.

## 1. the exit dimension

an **exit** is the host whose address a target sees. a **path** is how
traffic reaches that exit [ external link + STRM, hysteria, later UDT ].
the two are independent :

| dimension | question | keyed by | learned from |
|---|---|---|---|
| path quality | how well do we reach the exit | exit x path type | loss, rtt, goodput, failures [ the existing quality.* ] |
| exit verdict | does the site accept the exit's address | site group x range class | block signals [ section 3 ] |
| exit capacity | can the exit still carry it | exit | traffic budget + usage [ section 2 ] |

selection order : exits the site allows [ verdict ] -> in the site's
region [ region binding ] -> weighted by remaining budget [ capacity ]
-> the sticky choice for the site [ section 4 ] -> the best path to that
exit [ quality, today's demote \ promote unchanged in meaning, re-keyed
from `{type}{dest}` to `{exit}{type}` ].

a path failure demotes a PATH, never the exit's verdict for a site ; a
site refusal marks the VERDICT, never the path. today both would land in
`demoted{dest}{type}`.

`local` [ the desktop's own address ] is an exit too, with its own range
class -- whether it is ever allowed by default is an owner decision
[ open questions ].

## 2. exit attributes from host-edit records

an exit is a host record with the role `exit` [ `roles` already exists,
free tags ]. three new fields, owner statements like the rest of the
record [ nothing a pin holds ] :

| field | meaning | example [ from the owner's statements ] |
|---|---|---|
| `range_class` | provider \ address range family a site may judge as one | eu-1, eu-2 : `provider-a` ; us-1 + us nodes : us-1's provider [ name to fill in ] |
| `region` | where the egress address geolocates [ country, optional sub-region ] | us-1 : us ; us-2 : us ; us-3 : us |
| `traffic_budget` | monthly allowance + reset day, or `unlimited` | eu-1 : unlimited ; the old exit host : 1 TB ; us-1, each us node : 1 TB |

- `host-edit.record.field_names` gains them [ value_set re-filters
  against that list, so nothing else needs to learn them ] ;
  `field_options` : `range_class` + `region` line, `traffic_budget` line
- **detection offers, the owner confirms** [ Q7O principle ] : the
  range class has candidates with sources -- the asn \ whois of the
  record's addresses, another record with the same asn -- shown with
  their reason ; never applied silently. a class is a label the owner
  owns : two asns can be one class if sites treat them as one
- the old exit host's provider and location are not stated anywhere in the repo --
  to fill in [ open questions ]
- the record stays what a host IS ; usage counters, verdicts and sticky
  state are live data of the routing side, never written into records

## 3. block knowledge : site group x range class

### the table

one entry per `( site group, range class )` :

- `verdict` : `unknown` | `suspect` | `blocked` | `allowed` | `mixed`
- `evidence` : the observations that led there [ time, exit, signal,
  source ] -- an owner can read why
- `source` of the verdict : `owner` | `content` | `connection`
- `expires` : automatic verdicts expire and are re-verified ; owner
  marks never expire

consequences, as stated in HS4 :

- one refusal seen from eu-1 marks the pair `( stepstone.de, provider-a )`
  -> eu-2 is excluded too, without ever trying it
- a new node of a known class inherits every verdict of that class the
  moment its record names the class [ us-2 and us-3 start with
  us-1's ]
- evidence keeps the exit name, the verdict lives on the class. when
  exits of ONE class disagree [ one blocked, one allowed -- per-address
  reputation instead of a range block ] the verdict becomes `mixed` and
  falls back to per-exit evidence for that pair ; the owner is told,
  the class stays a class

the first entry is known now : `( stepstone.de, provider-a ) -> blocked`,
source owner [ 3W5, 2026-10-21 : eu-1 and eu-2 refused, the old exit host and us-1
fetch fine ].

the same table serves two consumers : the proxy [ the browser's
traffic ] and site-yaml fetch placement [ which fetch node takes a
site -- 3W5's 'per-site fetch-host list' becomes a query of this table ].

### learning it when CONNECT hides status codes

signals rank by what they can see :

1. **owner marks** [ strongest ] : `blocked` \ `allowed` for a site
   group and a class, or for the exit currently used by a site
   ['this video does not play over eu-1'] -> the class is looked up from
   the record. a command plus a menu entry later ; never overridden by
   automatic evidence, only shown next to it when they disagree
2. **content-seeing fetches** : site-yaml runs on a known node, so every
   fetch has a known range class. a 403 \ 429 with a WAF or captcha page,
   a redirect to a challenge, an empty body where the site normally
   answers -> `blocked` for that pair. today's global backoff gets a
   per-site-group side : a refusal is a verdict, not a reason to slow
   other sites
3. **verification probe** : a `suspect` pair gets ONE fetch of the site's
   front page FROM an exit of that class [ the fetch node \ exit runs it,
   so it sees the status ] -- turns connection-level suspicion into a
   content-level verdict. rate-limited per site, never a scan
4. **connection signals** [ weakest, CONNECT ] : reset right after the
   tls client hello, tls alerts, a connect timeout only via one class
   while others connect, a tunnel that closes after a few kilobytes on a
   site whose sessions are normally long. these only ever set `suspect`
   -- a WAF that answers with a 403 page inside tls looks like a normal
   short session from outside
5. **plain http \ terminating templates** : where a template terminates
   in the proxy [ non-CONNECT ], status and body are visible -> treated
   like (2)

HS4's trouble signals for exit stickiness [ 401 \ 403 \ 429, login
redirects, captcha pages, rejected session cookies ] feed the same table
where they are visible ; the visit log gains the exit and the outcome per
visit so the evidence has a home.

## 4. default routing

### budget-weighted distribution, sticky per site

for a site group without a sticky exit :

1. candidates = exits with role `exit` whose class verdict for the group
   is not `blocked` [ `mixed` : per-exit evidence decides ], whose path
   is up [ nodes \ link supervisor, 3W5 ] and whose budget is not
   exhausted
2. region filter [ below ]
3. pick by weight = remaining budget for the period, spread over the
   days left [ an allowance per day, so the first week does not spend
   the month ]. a reserve [ e.g. the last 10 % -- example value, to set ]
   leaves an exit for already sticky sites only
4. the choice is sticky : the group keeps its exit while in use, plus an
   idle expiry [ value open ]. it moves only on a `blocked` verdict, the
   exit going down, or its budget reaching the reserve -- each move is
   logged, since it can break an ip-bound session

**unlimited exits** [ eu-1 ] : a weight cannot come from a remaining
budget. two readings, owner decision :
- eu-1 takes every group it is allowed for, the finite exits carry only
  what provider A cannot -- saves the 3 TB for the sites that need them
- eu-1 gets a configured share in the distribution -- spreads load and
  keeps the other exits warm
recommendation : the first, since the finite budgets are the scarce
part and the blocked sites are the reason they exist.

**usage** : the exit counts the bytes it carries per period ; the
provider counts everything on the host [ 3W5 fetches, ssh, upgrades ].
the budget field is the provider's allowance, the remaining value should
come from the host's interface counters where readable, the tunnel
counters otherwise [ open questions ].

### a site = its hostname group

a page and its cdn \ media hosts must leave through the same exit, or
the session breaks [ tokens bound to the address, geo checks per
request ]. groups, in rising effort :

- the registrable domain [ `www.` and `img.` of one site ] -- the base
- declared groups in the domain yaml [ `data/yaml/web-proxy/domains/
  <domain>.yaml`, already loaded by `proxy.selector.load` ] : a video
  site lists its media and cdn domains
- learned candidates : hosts a client first opens within seconds after a
  page host -> OFFERED as group members, the owner confirms
  [ managed abstraction ; never applied silently -- shared cdns would
  otherwise merge unrelated sites ]

a shared cdn host [ used by many sites ] rides the exit of the group
that opened it last within a short window ; outside any window it is its
own group.

### streaming

- one exit per stream : every connection of a playing stream rides the
  group's sticky exit -- never spread across exits [ different source
  addresses mid-stream look like a session hijack ]
- heavy groups weigh heavier : a group whose measured bytes are large
  [ video ] goes to the allowed exit with the most remaining allowance,
  light groups follow the weighted pick
- more capacity for one stream = **path parallelism** : more paths to the
  SAME exit [ two links, later tcp + udt side by side, HS4 'PATH' ] --
  invisible to the site. exit spreading stays for anonymous fetches only

### region binding

content region and licensing follow the egress address. a group may
carry a `region` requirement [ owner mark or domain yaml ] -> only exits
in that region are candidates, even when a farther one is allowed and
has more budget. no exit in the region and allowed -> the request fails
with a clear message naming the missing region, rather than silently
using another one.

## 5. transport under each exit

the exit dimension sits ABOVE the path ; paths change without touching
verdicts or stickiness :

- **now, interim** : hysteria [ the old exit host + eu-1, hand-written systemd ] stays
  until the tunnel works. as exits each needs its own local socks port
  [ one hysteria client per exit ], the quic-hysteria handle must return
  a connected socket through `transport.handle.socks5`, and the registry
  must key by exit, not by type. us-1 has no hysteria today -- an
  `ssh -D` dynamic forward from its host record would give a socks5 exit
  at once [ ssh IS the transport, HOST-SETUP.md ] ; but 3W5's restricted
  link key [ `permitopen=127.0.0.1:42` ] forbids it, so this needs its
  own key or the owner's ssh -- owner decision
- **target** : HS4's tunnel -- the proxy's transport handle
  `external-link` asks the external zenka for a B2K channel [ two STRM
  streams ] over the named link to the exit [ link name = record name ] ;
  the exit side connects to the target and pumps both ways. exit
  permission, backpressure, lifecycle and the per-session C25519 keys
  as in HS4. permanent links come from 3W5's link supervisor [ one link
  per record with the role, reconnect with backoff ]
- **later** : UDT under the external link [ PROTOCOL7_TRANSPORT_HIERARCHY.md,
  `transport.handle.udt-tunnel` ] -- removes head-of-line blocking
  between tunnels on one link ; nothing above changes

the proxy must reach the transport zenka for any of this : either load
`transport` into the proxy [ one process, the registry beside the
clients ] or route `transport.select` over the cube [ a separate process,
one round trip per new site group -- cheap once sticky ]. decision open.

## 6. staged plan

1. **records** : `range_class`, `region`, `traffic_budget` + role `exit`
   in host-edit ; fill eu-1, eu-2, the old exit host, us-1 [ owner statements ].
   seed the block table with `( stepstone.de, provider-a ) blocked` [ owner ]
2. **wiring** : the proxy reaches transport ; registry keyed by exit ;
   hysteria handle returns a socket via the socks5 client ; per-group
   exit choice from owner marks only [ no learning yet ]. first relief :
   stepstone and the misbehaving video sites through the old exit host \ us-1,
   everything else through eu-1
3. **learning** : visit log with exit + outcome ; site-yaml reports
   status with its node's class ; connection signals -> suspect ;
   verification probe ; owner mark command. site-yaml placement reads
   the same table [ 3W5 ]
4. **capacity** : usage per exit, allowance per day, reserve, weighted
   pick, heavy groups for streaming, region binding
5. **tunnel** : B2K channel + HS4 exit service on the nodes, 3W5 link
   supervisor ; hysteria \ `ssh -D` retired per exit once its tunnel
   carries
6. **new nodes** : us-2, us-3 -- a record with role `exit` + class
   inherits every verdict ; also fetch nodes for 3W5
7. **UDT** under the link ; path parallelism for streams

each stage works on its own ; stage 2 already moves traffic off the old exit host for
everything provider A is allowed to fetch.

## update [ owner 2026-11-20 ] : an exit pool instead of one exit host

- goal : no single exit host carries the blocked sites ; when one is retired,
  its exit role moves into the pool [ its other services move separately,
  not tied to the smtpd zenka ]
- the pool needs no "better" range : exits in at least two range classes. a
  site that blocks one class is served by another, the learned table
  [ section 3 ] decides per site group ; a second class also spreads the
  requests so one address stays below a site's rate limits
- verify each critical site with a probe from the new exits BEFORE an old
  exit goes, not after
- last resort : a residential exit through an always-on home host for a site
  group EVERY class blocks -- that group only, never the default : low
  upload, and the home address becomes the visible source
- stage order to move an exit role : 1 + 2 [ records, wiring ] then 6 [ new
  nodes as exits ] ; learning [ 3 ] and the tunnel [ 5 ] make it robust, UDT
  [ 7 ] follows the tunnel
- the proxy zenka [ src/proxy.* ] is the entry point already built ; stage 2
  wiring landed 2026-11-20 [ proxy co-loads transport, registry keyed by exit ]

## update [ owner 2026-11-21 ] : vpn providers as exits

- a widely available exit class : commercial vpn services that hand out wireguard
  configurations [ e.g. mozilla vpn, and any provider with the same form ]. one
  generic exit type 'wireguard' : a configuration file per exit, brought up in its
  own network namespace, with a local socks port the proxy zenka routes into --
  the host's own routing never changes
- each such exit is a range class of its own [ the provider's addresses ] in the
  block table [ section 3 ], with its provider's terms as attributes : what traffic
  it may carry [ e.g. no torrent ], bandwidth, region. routing only sends a traffic
  class through an exit whose terms allow it
- first consumers : jobsite \ site-yaml scans [ another range class for sites that
  block server ranges ] and the android application forwarding of
  data/tasks/input-and-window-forwarding.md [ the app's exit chosen per app ]
- credentials of a provider account live in the vault \ host config, never in
  the repo ; configurations are host secrets
- user browsing sessions use the same exits : a site group that blocks a range class
  [ the job board case ; video sites by range ] is opened through an exit whose class
  it accepts -- the block table decides for browsers as for scans
- block signals differ by layer, and the table records which one a site shows :
  a waf in front of a site [ cdn \ edge protection ] often drops the http2 stream
  [ stream reset, protocol error ] instead of answering ; a plain web server answers
  cleanly [ 403, 401 ] ; others throttle [ 429 ] or redirect to a challenge. a
  protocol-level break counts as a block when it is reproducible per site group and
  range class while another class works -- otherwise it is a network fault.
  where it breaks tells the layer : tcp refused \ timeout = network edge ; tls or sni
  refused = sni filter ; http2 stream reset AFTER tls and alpn succeeded = the request
  already reached the application path, a waf decided on headers, reputation or
  fingerprint ; a clean status = the web server. the table keeps the layer per site
  group -- another exit helps against all of them, header changes only at the waf

## update [ owner 2026-12-11 ] : shared route knowledge, three kinds of exit use

three kinds of exit use, each with its own rules :

1. **private tunnels** [ banking, privacy ] : the user's own traffic through a vpn
   exit. encrypted traffic only by default -- no plain-text protocol leaves an exit.
   stable for the length of a session where the site expects one address.
2. **public content** : no tunnel at all. a zenka with a profile for the site makes
   the request itself and passes on only the content, so no foreign bytes travel
   through it and nothing can be tunneled. the shape jobsite already uses through the
   external zenka. the safe kind to offer the public network.
3. **regional public content** : like 2, for sites that serve or refuse by region.
   the site profile also records the region a request must come from ; the zenka
   re-profiles the site from several exits now and then, as those rules change.

exits are not predictable or selectable by the requester : chosen and rotated by the
network, down to one request per exit node for anonymous safe traffic. misuse never
stays on one exit long enough to build a pattern there. the rotation step follows the
traffic category [ per request, or per session where a route needs a stable exit ].

a vpn account with several allowed connections is a pool of slots : which node holds
a slot, which provider endpoint it connects to, and when, follow predicted traffic,
latency and category -- never above the account's maximum. slots are available while
idle, utilized while carrying [ RESOURCE-ACCOUNTING-UNIFIED.md ].

### rate-limit blocks

an exit hit by an accidental block [ 403, 429, a challenge page ] is replaced at once
and the site profile's limits are lowered in the same step -- no waiting out a block on
one fixed address. the blocked exit stays unused until its block expires. each block
also refines what the profile knows about that site.

### consensus-synced route knowledge

zenki sync, per public service, by consensus :

- likely rate limits, so new exits start from what the network already learned and
  the exits together share one budget per service
- bandwidth and latency per service x exit, so a route is chosen well before a zenka
  ever tried that path itself
- blocks per hosting provider \ address range : many reports from independent
  accounts that a service refuses one provider's ranges make new routes skip that
  provider, until fresh successes or the expiry of old data say otherwise. reports
  from independent accounts weigh more than many from one ; consensus keeps a single
  wrong or dishonest report from moving the estimate

this answers the open question of where the block table lives : on the owner's hosts,
with the public-service part synced across the network by consensus.

generically the network answers with one accurate measure : the probability of
success or failure, and the expected speed, of a request over a route now
[ service x exit x provider x region x time ]. routes are chosen from it, no longer
configured by hand.

### the public services graph

the same data is a neutral public services graph and performance history : which
public services answer, how fast, from where, over time. useful in its own right, and
the visible face of what quietly protects the routes [ blocks avoided, limits kept,
misuse scattered ]. native alternatives can stand beside it as a reference
comparison, measured the same way -- the numbers make the case without any claim.
states carry hue, no dull grey [ blocked, slow, fine, native ].

### savings into circulation

every request that avoids a block, a retry or a bad route saves time, bandwidth and
exit capacity. those savings join the overflow pool and reward what contributed to
them [ exits, measurements, uptime ] -- an incentive to connect a node again. public
exits for safe requests [ kind 2 and 3 ] can earn tokens that cover an exit's cost,
such as a vpn account.

## open questions

- which sites besides stepstone.de -- and which video streaming services
  exactly ; are they range blocks or per-address reputation [ seen from
  both provider A hosts, or from one ]
- which regions a site needs [ e.g. a german site that answers us
  addresses differently ] ; us-1 fetches stepstone.de from the us fine
  today
- the old exit host : provider, range class, region -- not in the repo
- us-1's provider name as the class label
- unlimited eu-1 : take all allowed traffic, or a configured share
- usage source : interface counters on the node vs tunnel counters ;
  reset days per provider
- the reserve level, the sticky idle expiry, verdict expiry and the
  probe rate per site
- `local` as an exit : ever allowed, or excluded by default
- interim us-1 exit : `ssh -D` with which key
- where the block table lives -- the desktop's proxy, the jobsite hub,
  both [ synced over the links ] ; it records browsing, so it stays with
  the owner's hosts
- proxy <-> transport : co-load or route
- grouping : is a public suffix list available offline for the
  registrable domain, or a small own list first

#,,,.,,..,,..,,..,..,,..,,.,.,,.,,,,.,,,,,,,.,..,,...,...,.,.,,.,,,..,.,,,,.,,
#HOV7PAIIXG6MKB2YPCQ6WUJUZOXPVCJOK4JWUAF7CYR5F6KPYFRIDK6IYYRYA7FTKC3U5VSFV6N6Q
#\\\|QCVCJPGN7KWWG57K43GZAZMMCDB2UVCUGDGMNRYUPVZ3ND2HZ3K \ / AMOS7 \ YOURUM ::
#\[7]QTKPHVF73HO622G32J7W7SLISWVGIMRZKFY5ZVM6QDZL2HAWWWDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
