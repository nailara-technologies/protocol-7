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
- the first meeting stays by hand, a group needs its secret from somewhere

## steps

1. `discover` tells `nodes` again after a restart of it, as links do now. today
   only changes are told, tachyon forgot azurum that way
2. place and call as pure functions with tests, nothing on the network
3. the mirror in `nameserv`, in memory, on one server first
4. leave and ask in `discover`, without blocking
5. this host behind windows finds azurum without a link

## open

- where the group secret comes from : given over an existing link, or derived from
  the root key of the AMOS user. the second needs no giving, but every host would
  need something of that root

#,,..,...,.,,,.,.,,..,..,,.,,,,.,,,..,,..,.,.,..,,...,..,,...,,,,,.,,,,.,,,,,,
#JQXKNPGQC5VE4AYPAYAE5FNDY4EPNCJAK2QHHYXBCN3L723DEVCVGQZUIYNUH4DEWAWPW3GLGYCGQ
#\\\|UNUOOBJ3SEBTI7WY52ON3SPR3P4WTD72WLWJHLLRV2JGNZCQHH2 \ / AMOS7 \ YOURUM ::
#\[7]2BNKUAMSI5NOWPTZWE26JRSEPEXETW3QJF6JKUZ7N2GPHYXNXEBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
