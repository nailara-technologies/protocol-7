# mirrored nesting : what runs, what it lacks, where it joins

overview of 2027-01-02, read from the code. nothing was changed for it. ideas
of Taeki are marked. the test for a passage is in COMPATIBILITY-GATE.md.

## three parts that have not met

### cube-13
- two sides in one process : its own sockets [ port 13 ] and users inside, a
  client of the main cube outside. inside it is the cube, outside a zenka
- chooses by content : of 13 streams only the active one goes on, `jump true`
  and `jump root`, a boundary marker at every change
- lacks : other hosts. a sealed inside, zulum is connected to both cubes

### external
- the way to other hosts, retries, a clock per link
- two filters : its command list outwards, `link.cfg.back` for what a linked
  host may send back, by the role in the own host record
- lacks : a choice by type, both filters are lists of names

### @INDEXCUBE
- the memory of a way : push, pop and verify, each step signed and bound to the
  step before. an invalid chain is neither extended nor popped
- lacks : users, only orbital and space modules push. verify knows its own key
  only, so a way across several zenki would be refused

## down is built, up is not

- [ Taeki ] what the nested scale lacks is the virtual part, and the same can be
  said of the parent scale, they are likely mirrors that complete each other
- down : `a.b.c.command` takes off one name per hop. no limit of depth was found
  in the routing, apart from rights at every hop
- up : `..name.command` is in `base.handler.command.route_to_target` under 'tree
  upwards' and answers 'not implemented yet'. the absolute form `^network.node`
  is an empty branch too
- a first piece of up runs : `link.cfg.back`, for named commands of one link

## the mirror

| | down, the nested one | up, the parent |
|---|---|---|
| a name stands for | a whole network | the whole rest of the world |
| it sees the other as | one zenka | one cube |
| index cube | push | pop |
| started by | the one above | is there first |
| virtual when | the root it is given is made | the parent it asks is made |

- virtual is the same thing in both directions : a name that answers alike,
  whatever stands behind it
- up needs the stricter filter. what comes from below is a request, never a right

## depth

- [ Taeki ] mirroring to a limited self-similar depth, 2 or 3
- fits how a hop works : one that knows itself, the one above and those below
  needs no more, three levels seen, any depth reached by repeating
- two would be enough to pass a message on. the third is what lets a node see
  that it is itself a child, with two it takes itself for the root
- not measured. time grows with every level, a link to another host takes about
  8 ms both ways

## order of steps, each one useful alone

1. verify with the key of each step, from the pinned keys of the host records
2. `..name.command` answered by the one above, with an empty list at first
3. `external` pushes and pops, the way goes along with the command
4. a type beside the name in both filters
5. a child with a made root, as a test without risk : the far side of the stargate

#,,..,,..,...,.,,,..,,...,...,.,.,..,,,,,,,,,,..,,...,...,..,,,.,,.,,,.,.,.,,,
#AMIFON34ERHAUFTDETWJZDVWHRW4SQZPKUQQZU7PGECJH7RNCXCSOGLRMXCQ2YWRSXLEEZGNZ6C7K
#\\\|KCHRE74RSYIEMHI77LQWBQZSL3XIDOXA7LPKAR7TAPPQL7YZZEA \ / AMOS7 \ YOURUM ::
#\[7]2E4EKLAJ55HXJG6K463VLE26CAAVX25K5I24OMP4QKMF4PVKVMCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
