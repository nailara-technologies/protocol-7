# memory write path : one short call, the memory zenka does the rest

status : design agreed 2026-12-16, slice 1 in work. extends MEMORY-TREE-SYSTEM.md
[ the read side ] with writing, routing public \ private, entry states and
a bounded session index.

## today

- every writer [ claude, kimi, the mcp tool ] writes a file with frontmatter,
  then edits the index by hand : several calls, the index read back each time
- `p7_memory_update` writes files itself or hands text to the coding zenka ;
  its only guard is a line count of MEMORY.md
- the claude tree holds about 840 files, 250 KB of index files. the session
  index is about 22 KB, nearly all of it marked CRITICAL : when everything is
  critical, nothing is
- public \ private is decided by each writer, from a rule it has to remember

## goal

one call with text and an optional hint. one line back. no path, no
frontmatter, no index edit, no read-back. every session starts from an index
of a fixed maximum size, ordered by what matters now.

## command

    memory.write [ kind=<k> ] [ id=<id> ] [ agent=<a> ] [ prio=<p> ] + text

    -> stored <id> public|private [ new | updated ] [ reason ]

- text : the first line is the title, the rest the body. nothing else needed
- `kind` : user \ feedback \ project \ reference, else derived
- `id` : update that entry. without it the zenka looks for a near entry
  [ memory.tree.dedup.near ] and answers `near <id>` next to the new id :
  the writer decides, nothing is merged silently
- companions : `memory.close <id>`, `memory.prio <id> <p>`,
  `memory.move <id> public|private`, `memory.review`
- the body arrives on the body channel [ like coding.submit+ ], not as args

## routing : public or private

private is the default. an entry goes to the public tree only when no rule
below matches :

1. names from the real deployment : ssh `Host` aliases and `HostName`s, dns
   names, disk serials, mac and ip addresses, local user and people names.
   the list is collected at run time from the host itself and the private
   tree : it is never stored in the repo
2. patterns : email, serial shapes, ip \ mac, home paths, tokens
3. kind `user`, and project entries that describe what exists on a machine

the ack names the rule that matched, never the matched text. a public entry
that needs a private detail is written as two : the public one with a
placeholder, the private one linking to it.

moving private -> public is always an explicit command. the reverse may happen
by itself, but a committed entry stays in the git history : the ack says so.

## who writes

`~/.n/private-notes` is 0700 and belongs to the owner, the memory zenka runs as
the shared zenka user : it cannot read or write the private side. options :

| option | for | against |
|---|---|---|
| A : memory runs as `system.AMOS-user` [ like whisper ] | one writer, both trees, files keep the owner's ownership | the zenka can read all the owner's files |
| B : a small child as the owner, only for the private tree | least rights | two processes, a second access path |
| C : an acl for the shared user on the private tree | smallest change | every zenka of that user can read private notes |

agreed : A. C defeats the purpose. with A, private entries need a gate :

- `search`, `show`, `digest` leave private entries out by default and report
  only their number
- private text is returned to a session of the owner's user only
- private text never goes to a remote model, a digest uses the local one

## entry state

frontmatter fields, written by the zenka only :

    state  = open | done | reference
    prio   = 0 .. 3
    raised = <ntime>        when prio was last set or confirmed
    seen   = <ntime>        last read or updated

- entries without these fields stay valid : state is derived once [ kind
  reference \ feedback -> reference, project -> open ] and not written back
  until the entry changes
- priority decays by question, not by itself : after a while the zenka adds one
  `review` line to the next ack for the same agent :
  `review <id> : prio 3 since 21 d : keep \ lower \ close ?`
  one question per ack at most. an unanswered one is asked again later, at
  growing distances [ base.interval.next ]
- a `done` project entry leaves the index, the file stays

## session index

MEMORY.md becomes a rendered file, never edited by hand :

- budget in bytes [ 12 KB, config ], not lines : long lines defeated
  the line limit
- order : open with prio 3, then score [ the existing three passes ], then
  one line per kind with its number of entries and the search command
- each line is cut to a fixed width, the title carries the meaning
- the rendering replaces the file in one step and only when the content
  changed, so it does not cause a commit per entry
- private entries appear in the private index only. the public index shows
  nothing about them, not even a title

the category files [ MEMORY-active \ -feedback .. ] are rendered the same way
or dropped : search replaces them.

## mcp

`p7_memory_update` keeps its name and forwards `content` to `memory.write`. mode
`apply` stops writing files. when the zenka does not answer, the tool says so
and writes nothing : a second write path would bring the problem back.

## slices

1. classifier alone : `memory.classify` [ text -> public \ private + rule ] and
   a dry run over the committed tree. gives the audit list the owner decides on
2. `memory.write` for both trees, ack, near entries, the run user change
3. mcp tool forwards, the writers' instructions shrink to one line
4. states, review questions
5. rendered index, first next to the hand-written one for comparison
6. category files retired

slice 1 writes nothing and is useful by itself : it comes first.

## decided by the owner, 2026-12-16

- writer : A, the zenka runs as `system.AMOS-user`, with the gate above
- index budget : 12 KB
- the zenka may move an entry to private by itself, never to public
- one tree for all agents : an `agent` field, each session index filtered by it

#,,..,,,,,.,,,..,,,,,,,..,.,.,..,,,..,..,,,,,,..,,...,...,...,,..,,..,.,.,.,,,
#HAL3RUG2XVUQ6GLMJLO5YZ7F3A72QZRA7YMZG2DZ37V6ZWHHF3TGVCRPTOWXUFFRYCBYENVBYILTW
#\\\|C6J6J7L6JRP2SWKDEJOCXQAGLF4DDFBNJCWBRAABOXEW7GDTDDI \ / AMOS7 \ YOURUM ::
#\[7]USYTP5IJ2EGDIS2NTELBDRIM67SAXTJNRCGLWBADDNNHJTIU3WBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
