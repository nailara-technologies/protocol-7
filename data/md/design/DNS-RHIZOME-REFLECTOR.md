# dns rhizome reflector : a call that reaches over the wall

idea of Taeki, 2027-01-02 : our dns as an outside reflector for discover. all
hosts can ask our nameservers, so they find each other where multicast does not
get through. a design, nothing of it is built.

## what it does

- a host leaves a short sealed call at our nameserver, by a dns query
- the others of its group ask the same place and get the calls that lie there
- `discover` hands them on to `nodes`, like the calls of the local network. it is
  one more ear, no second registry
- a call is an offer, never a right. pins decide, as for multicast

## the place

- a name that changes : from a secret of the group and the time, by BMW. to
  others it is a random word, yesterday's tells nothing about today's
- two places are valid around a change, so clocks may be off
- unknown places answer like an empty one, so nobody learns that a group exists

## the call

    <sealed call in up to 4 labels> . <place> . meet . <zone>     leave
    <random word> . <place> . meet . <zone>                       ask

- inside : key id, time, inner address and port, signature by the host key
- calculated : 125 bytes fit beside place and zone, 120 are needed. ipv6 is a
  second call
- the random word and ttl 0 keep resolvers between from giving old answers
- 5 calls fit into one udp answer, more go over tcp, which nameserv speaks

## the mirror

- calls are kept in memory for 13 minutes, never in a zone file, never synced
- the nameserver cannot read them. it knows place, size, time and who asked
- limits : calls per place, size, rate per asker. a call with a wrong shape is
  dropped without an answer that differs

## from the rhizome specification

taken :
- no centre : a host leaves its call at every one of our nameservers and asks any
  of them. one may be gone, nothing has to be copied between them
- a life time by kind : what changes quickly lives shortly
- ask several at once, the first answer counts, the others add
- neighbours only : a host asks for its group, never for a list of all
- the place of a node from its key id, from `base.p7ref.self`. comes later, for
  more hosts than one group

left out :
- name, place, cost, memory and load in open records. useful inside a group, so
  they may go over the link once two hosts know each other
- `harmonic=384615` as a proof. it is the same word for everybody, whoever reads
  it can write it. the signature takes its part
- dnssec as the only proof : it speaks for the zone, not for the host

## what exists

- `nameserv.publish-node` asks nodes for a command that is not there under this
  name. `discover-nodes` blocks the zenka while it waits. both use open records
- the signed query of data/tasks/dns-knock-dynamic-ingress.md is the same shape
  with another answer : an address to dial. build the query part once for both
- EXTERNAL-ACCESS-ARCHITECTURE.md lists dns as a channel that only delivers

## limits

- finding is not reaching. a host behind nat can call out and is not reached from
  outside. two of them need a third that both dial
- whoever watches the nameserver sees which addresses share a place
- the first step stays by hand : the signature, and the pin of the root

## steps

1. `discover` tells `nodes` again after a restart of it, as links do now. today
   only changes are told, tachyon forgot azurum that way
2. place and call as pure functions with tests, nothing on the network
3. the mirror in `nameserv`, in memory, on one server first
4. leave and ask in `discover`, without blocking
5. this host behind windows finds azurum without a link

## who belongs to the group

[ Taeki ] signed into the group once is the minimum, and enough to see each other
in a local network and to open links there. most of it is built :

- the root key of the AMOS user certifies a host root once [ `p7-keys
  certify-host`, TRUST-CHAIN-STEP2.md ], each host pins that root by hand
- `discover` sends the chain in every call and marks a host whose root is
  certified by a pinned one. no secret is needed for that
- missing : on the hosts looked at, no root is pinned and the chains have one
  step, so hosts know each other by single pins
- missing : `external` does not open a link because of such a mark. a signature
  says who it is, the way in is still ssh or a listener

the signature says WHO belongs to it. the place in the dns needs something only
the group knows, and signatures are public. that is the second layer of the trust
chain vision, the ring :

- the secret is never given by hand. a host with a valid signature gets it over
  its first link, or sealed to its key when it is certified
- first version : one secret per epoch, new when a host leaves. the structure of
  mls later, as decided there

## open

- may a host open a link by itself to one that is certified, or does it ask the
  first time

#,,,,,...,...,.,.,,.,,...,..,,,..,,,,,,,,,..,,..,,...,...,,..,,,,,,..,,..,,.,,
#HRM7JBRMCWQKECH24OHQXLR2PIXQGCIXBFJPPTAKKID6G3AQYI4F6AXLUIZYC2WCYLBKR4XX44HXU
#\\\|ZMAOZJ6YA6JQUOZ7WCKVM5A4765HVYKGJ5ORBCDQJNVTOVB7ECW \ / AMOS7 \ YOURUM ::
#\[7]2PUPNS4EP6EPBSY2AWXTXTS5ZTEQXLP2I4RPZ2NV3FSFVMSXZ2AY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
