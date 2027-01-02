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

what the older designs already decide :

- EXTERNAL-ACCESS-ARCHITECTURE.md : a key certified by the root of the AMOS user
  is the one automatic case, everything else waits in the approval queue. so a
  certified host may open its link without being asked about
- HOST-SETUP.md : `host-edit` leads a new host through probe, pin, certify and
  install, the phrase of the root is typed there and never stored
- `external.authorize-link` lets nobody in without a list of commands written
  before. the signature says who belongs to us, the list says what they may do

## onboarding from the menu

[ Taeki ] a way to authorize it in protocol-7-menu. the menu has a queue of open
questions with an indicator, and tts already says that one waits.

1. `discover` hears an unknown host and gives its key to `authorization`. known
   and certified ones pass without a question
2. `authorization` puts one question into the menu : name, address, where it was
   heard, key id in groups to compare with the other screen
3. later \ not ours \ add. `not ours` is remembered for this key, so a stranger
   in a cafe network asks once at most
4. `add` starts the steps of HOST-SETUP.md in `host-edit`. where the root has to
   sign, the request goes to the sign agent

- a click is a message today. it travels through the cube, and who may write to
  the menu could send one, so it starts the steps and approves nothing
- it becomes an approval with the session between menu and agent of todo Y7O and
  B2K : bound to the real user, carrying the request id and a checksum of what was
  shown. until then the terminal of the agent is the place

- strangers cannot flood it : one line for all that wait, the limits of the queue
  hold
- texts of a stranger are data : name and address are checked and shortened, never
  taken as markup or as a command
- several desktops may show the question. one answer takes it from all of them

## the root signs in the agent

[ Taeki ] like the sign agent of today. VAULT-AGENT-SIGNING.md, USER-ROOT-KEY.md
'sign agent' and todo Y7O hold the parts : a process of the AMOS user, never a
zenka, one approval on its own terminal, no general "sign this".

- an operation of its own, `CERTIFY` : host name, public key of the host root, how
  long it is valid. fields, never ready bytes
- the agent builds the statement itself with the format of `trust.statement`, shows
  it in words and signs exactly that : who, key id in groups, what it may certify,
  until when, what changes against the statement before
- the answer is the statement, `host-edit` verifies and installs it
- the same terminal and the same keys as for a commit, but a clearly different
  look, so nobody approves a host by habit
- the key for source files stays unlocked while the agent runs. the root does not :
  its phrase is asked for each certification and the key is wiped after it. a new
  host is rare, the root is worth more than a commit
- the phrase is typed into the agent only, not into the menu, and no longer into
  `host-edit`. that one keeps its own way where no agent runs
- asked again with other fields, it is another request : an approval belongs to
  what was shown
- missing in the agent : it has one key for its whole life, read from a file. the
  root needs a second one for a moment, also derived from a seed phrase

## the touch as the second signature

[ Taeki ] the two security tokens of cfg/zenki/udev/rules-set-up.U2F-tokens. what
one knows, and what one has. levels 1 and 2 of WEB-UI-USER-LOGIN.md, category
`token` of USER-ROOT-KEY.md.

- a token signs a challenge of 32 bytes together with its counter. the checksum of
  the statement is the challenge, so a touch signs this one certification and no
  other. simulated, the other host and a changed counter were refused
- it has no display : a touch is worth what was read before in the agent
- udev is the bell, it says that a token is there. any device can claim a model, the
  proof is the signature
- the check belongs to the base, p-256 by CryptX, see
  data/tasks/device-database-auto-install.md. `AMOS7::KeySnapshot` knows one type
  of signature so far and needs this one too
- all tokens are registered from the start, one of them is put away

looked at 2027-01-02, the black one : u2f only, no fido2. it can sign, it cannot
keep or derive a key that encrypts the root. it answers from wsl through usbipd on
a port of the machine, behind a small hub it was seen but took no packet. a user
needs a udev rule to reach it. tried with the real token : a touch signed a test
statement, valid for that host, refused for another one.

- tried without a touch, five times each : a normal request is refused with 6985, a
  request to sign without one with 6a80. no signature came back
- asked only whether it knows a key it says 9000 without a signature, the standard
  has 6985 there. so nothing is concluded from a status alone
- the verifier demands the flag for the touch inside the signed answer all the same,
  another model may sign without one
- the token forgets its channel after a few seconds of silence, so each request
  opens a new one. it blinks by itself while it waits for the touch

## when all tokens are lost

[ Taeki ] a key in the vault that can do the same, registered like a token, not used
while a token is there. so nobody is locked out, unless it is chosen.

- it is one more signer of the category `token`, made at the same time as the first
  token is registered. USER-ROOT-KEY.md has it as 'one wrap in the vault'
- whoever can open the vault then needs no token : the second factor is as strong as
  the vault and its passphrase. so the vault is not opened by the phrase of the root,
  else one secret would be both factors
- that it is not used while a token is there is a habit, the signature itself is valid
  at any time. so its use is never silent : every host tells it, and says which token
  was expected
- exclusive is a choice per snapshot : only tokens count. it is refused with fewer
  than two tokens registered, and says in words that losing them is final

built 2027-01-02 : `authorization` starts with the first unknown key, pinned hosts
are not sent to it. open and refused keys are written at the end of the zenka and
taken again at its start, `key-not-ours` refuses one, `key-reconsider` lets it ask
again. the file never brings an approval, and at most 130 keys wait.

the question : `authorization` asks in the menu, one per key, `later`, `not ours`,
`add`, again after about 47 minutes and then rarer. it shows the host root, the same
as `p7c host-root-id` over there. an answer can put off or refuse, never let in.

missing for it : `add` starting host-edit prefilled, `CERTIFY` in the agent with the
touch.

#,,,.,,.,,...,.,,,,,.,,.,,...,,..,..,,..,,.,,,..,,...,..,,,.,,,,,,,..,.,.,,,,,
#P2NX7XG23CL7BAXZM3CGRUFT3SQ2G2MDUDMGPC6B42QH67TYZB6BVW4CGPKIND2RA6NK7ZNJEGPVY
#\\\|EA3HOCOSHHWJ4GQMXN3GNZMGKOEU4ZCOXNMFABQMYJ3A45HUIWA \ / AMOS7 \ YOURUM ::
#\[7]I3IRYYOURYMZVCMUO2JJ4ZEG4JBYAHF22R7SVI5NQZMNGEFRZEBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
