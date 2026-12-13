# acquire : list results and start playback [ step 1 : commands, before a ui ]

## why

acquire now has transcripts, window embeddings and sections, but nothing shows them or starts playback. two commands make it usable through p7c \ nshell until a view exists.

## the episode list : the generic base.cmd.list, not an own list command

- owner 2026-12-13 : lists go through base.cmd.list like every zenka [ see the <list.scan-paths> \ <list.models> blocks in src/models.init_code and the coding init_code for the form : var, key, mask, align, descr ]. if its filter is not good enough, improve base.cmd.list itself for everyone, never a private filter.
- add an episode registry <acquire.episodes> [ id -> { date, channel, title [ shortened ], length, transcript, embed, sections } ] and register <list.episodes> in acquire's init_code pointing at it.
- fill it at start from the record headers [ cheap : no full decode per episode, a time budget per call like acquire.embed.pick, spread over timer calls if needed ] and update the one entry when a transcript, embeddings or sections record is saved [ find the save points : media.transcript.save, media.transcript.embeddings.save, media.transcript.sections.save ].
- `acquire.list episodes [ filter ]` then works through the generic code.

## acquire.play <id> [ <position> ]

- <id> : the episode id as `acquire.list episodes` shows it [ a short unique prefix accepted ].
- resolves the page url from the record and hands it to the mpv zenka : read src/mpv.cmd.play for its arguments ; a <position> [ seconds or mm:ss or hh:mm:ss ] starts there.
- later [ not now ] : the leveled copy instead of the page url, and `acquire.play <id> section <n>`.

## rules

- read CLAUDE.md first ; a new command needs its zenka.v7 list entry and bin/dev/gen-sub-whitelist.
- bin/format-code -c per file [ floor perl 5.32 ]. comments lowercase, [ ] annotations. no json \ sha internally. qw| | single words only.
- test with a script against the real transcript dir [ /var/protocol-7/acquire/transcripts is group readable ] : the registry built from it, and base.cmd.list output for all and one filter. play : show the mpv call it would make, do NOT start playback and do NOT reload \ restart a live zenka.
- touch only acquire files [ init_code, the registry + its update hooks, acquire.cmd.play ], acquire's zenka.v7 \ whitelist, and base.cmd.list only if its filter needs a generic improvement [ say so in the report ]. never git restore \ checkout \ delete other files. do not commit, do not sign.

#,,,.,...,.,.,.,,,,,.,,..,.,,,..,,,,.,,..,.,,,..,,...,...,..,,.,.,,.,,,,.,,.,,
#6ZGS4PPNT46AJ3MMC6FJBRPC6XRDXRGUQEFIZU2IQDAJQPMVJRIVP2CE6XVJF3GRWH2J4RJKLXGXQ
#\\\|VO6YU6KNTQNGAELAVKXKWS3QZO4KWZEHQLBN3M2NCXGEWZECZAU \ / AMOS7 \ YOURUM ::
#\[7]TTMFQKV5B4UR2QQOXPKMRVND3QT3ZG43E22OPQTH7UF27QSYLGBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
