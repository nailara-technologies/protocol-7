---
name: project-2026-10-30-deferred-history-purge
description: deferred history purge [ Taeki 2026-10-30 ] : do ONE work purge-paths run together with Taeki once there is more to purge -- dep-graph .txz [ untracked 8db4dfe6c ] + old data/gfx/backgrounds/ images when an improved set replaces them
metadata:
  type: project
---

- `./bin/Protocol-7 work purge-paths [execute] <paths>` [ dry run by default,
  git filter-repo, clean tree required ]
- queued : data/md/documentation/module-dependency-graph.txz [ 7 commits,
  ~666 KB, untracked since 8db4dfe6c, -txz makes it opt-in ]
- next candidate : data/gfx/backgrounds/ images, once replaced by a better set
- filter-repo only drops a remote named 'origin' -- this repo has none
  [ hub \ ext-bundle \ session-work ], nothing to re-add
- 2026-11-13 : also a CONTENT rewrite [ filter-repo --replace-text, not purge-paths ] :
  the per-service mail aliases + the mail name in data/ai-mem/claude/ [ removed from the
  tree 2026-11-13 ; list of the strings in /data/backup/mail/atom/MAIL-CHAIN-NOTES.md ] --
  they help guess external account addresses
- **Why:** a rewrite for 666 KB alone [ ~3665 new hashes ] was not worth it
- **How to apply:** do it WITH Taeki, never alone ; bundle every path

#,,,,,..,,,.,,...,.,,,.,.,,,.,.,,,...,,,.,.,.,..,,...,...,...,...,,,,,,,,,.,.,
#XT43UEMA5R35FJWBYXHUMMRTRNZJG5OA32MMHVD55EEXOJBULNAKWHFOCWMROUI3XN3J7SAQEWW5S
#\\\|OTUXRGHABJWJYSR54YB6GG6G5X6DID4ANSMBIIS2IOVVQYDWVEJ \ / AMOS7 \ YOURUM ::
#\[7]OD6AHKPXGD34STUC75RZBMLDUEQJCYIIXXH3Z5G5HY4ILZAGTKBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
