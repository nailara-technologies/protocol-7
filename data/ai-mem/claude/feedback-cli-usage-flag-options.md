---
name: cli-usage-flag-options
description: cli tools show their usage under -options ; -h \ -help are silent aliases only, never advertised
metadata:
  type: feedback
---

the usage \ option list of a cli tool is reached with `-options`. `-h` and `-help` work as silent aliases : accepted, never shown in the usage text or docs. `--help` is not the project form.

**Why:** Taeki preference 2026-12-22, after zenka-register took only `--help` and read `-help` as a command name.
**How to apply:** new or touched bin/ tools : parse -options first, alias -h \ -help to it silently, list only -options in the usage line and in briefs. see [[warn-dont-restrict-user-choices]].

reference implementation : bin/amos-chksum. without parameters it prints one short colored hint ending in `[ -options ]`. `-options` prints the table : a heading `.: <tool> command line options :.`, then one line per option `-x  .......  description` [ dots fill to a fixed column, groups separated by empty lines ], colored by list_options [ sub list_options, the heredoc $option_list ]. getopts with `o:` catches `-options` as `-o ptions` there. it exits 5 [ TRUE ] after the table. colors : list_options paints the non-word runs [ dots, brackets, dashes, backslashes ] in one tone and the words in another, on a background per line.

shared form [ Taeki 2026-12-22 ] : the color parsing moves into one AMOS7::TERM:: module [ beside Editor.pm \ Frame.pm ], so a tool only keeps its option heredoc and calls the module. list_options copies to replace : bin/amos-chksum, bin/ned, bin/todo, bin/chat.

#,,.,,.,.,,,,,.,,,,..,,,.,,..,,..,,..,.,.,.,,,..,,...,...,,,.,,.,,.,.,,..,.,,,
#RPUUG34S62HKBSUCDFT6ARGUVYXX3VQEC3HEZESDKXSFAH2SQTVCOKPMQS7BVILDHNXRZCT3Q23TO
#\\\|MWFGTLKK4AFJTE7ELDNIY6FLEW6J676F2GQDZX6U2GKKPJXXCLG \ / AMOS7 \ YOURUM ::
#\[7]ZIH6PUUN4K7S4WWDSGUU3QAGBVD76VWSY4YXKUTAFSEBPJXDWSDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
