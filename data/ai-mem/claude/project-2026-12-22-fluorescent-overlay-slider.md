---
name: fluorescent-overlay-slider
description: one global slider in login-screen fading a fluorescent \ blacklight overlay into the dark blue base palette ; ties to the ui scale slider
metadata:
  type: project
---

Taeki idea 2026-12-22 : the color scheme is aligned to the darkest base state [ dark blue ]. a fluorescent contrast palette [ UV blue, electric cyan, neon green, hot pink on near-black : data/md/INITIATIVE-MAP.md "the fluorescent bridge" ] fades in as an overlay through ONE global slider, combined with the scale slider integration in the login-screen zenka.
search 2026-12-22 found no dedicated design file for the contrast feature or a login-screen scale slider [ LOGIN-SCREEN-ZENKA.md has neither ] : Taeki remembers design files -- ask where before writing a new one. related : CONCEPT-DYNAMIC-HARMONIC-COLOR-TEMPLATES.md, LITTER-FIELD-AND-COLOR-SEED.md, the blacklight intensity slider pattern in topic-network-as-computer.

**Why:** contrast on demand without leaving the dark base, one control for scale and glow.
**How to apply:** a design note first [ slider range = 0 dark base .. 1 full fluorescent, per-element overlay hue from the palette, persisted per user ], then login-screen + shared gtk \ web css. see [[no-dull-grey-in-fields]] [[psychedelic-visuals-anti-entropic-desired]] [[logo-geometry-vortex-intent]].

logged-in state [ Taeki 2026-12-22 ] : a color hue \ intensity slider in the protocol-7-menu zenka, delivered as a menu-provider. menu-providers are the next list item anyway ; examples : src/protocol-7-menu.example-provider, .provider-register, .add- \ update- \ remove-provider-items, cmd.provider-status \ test-provider, docs data/md/documentation/PROTOCOL-7-MENU-PUSH-ARCHITECTURE.md + -IMPLEMENTATION-CHECKLIST.md. login-screen slider before login, the menu slider after : one shared setting.

first consumer [ Taeki 2026-12-22 ] : the ticker zenka. it is a dark-night-only design today [ no daylight mode ] with a psychedelic hue rotation done with outline tricks. its colors come from src/ticker.calc_colors [ fg_col \ bg_col -> ticker.calc-col.RGB ] and ticker.cfg.font.calc_outline_col [ outline derived from the font color ]. the global intensity \ hue value feeds there : intensity raises contrast toward daylight readability, the hue offset shifts the rotation, the outline rotation stays.

slider curve [ proposed 2026-12-22, Taeki asked ] : the linear slider position s maps to intensity i = s ^ 2.2 [ fine steps near the dark base where the eye is most sensitive at night, faster toward daylight ], and the colors blend in OKLab \ OKLCH, not RGB [ even perceived steps, no muddy grey midpoints ]. one curve function shared by menu, login-screen and consumers, the stored value is s.

protocol-7-menu menus [ Taeki 2026-12-22 ] : the menus will need dynamic configuration rewrites for font sizes [ the scale slider ] anyway : when that rewrite happens, color [ intensity \ hue ] goes in at the same time -- one dynamic style pass for scale and color, not two.

intermediary [ Taeki 2026-12-22 ] : the future settings zenka writes the config files through plugins and syncs to hosts over a settings channel of the channels zenka. written into data/md/design/SETTINGS-STATISTICS-ZENKA.md, section "Settings as intermediary".
the settings zenka also closes the loop for lossless desktop recreatability [ Taeki 2026-12-22 ] : one native record per user, replayed by the writer plugins on any host or standby disk. see [[main-standby-disk-alternation]] [[vision-reproducible-visualization-state-capture]].

#,,..,..,,,,.,..,,,,.,...,,..,.,,,,.,,,..,.,,,..,,...,...,..,,.,.,..,,,..,.,.,
#LT65VLKF46RDB5KS7A5PON6NKSJCKGSZB4DYYMD2LFWRSG4R5AVLMYXJXKC354CU7UZC7TEA5RXD6
#\\\|JJLDFQQZN4KCUGNJV5X6O5AOOYGXDCBS6EXO4NLWOJH727ERKQ7 \ / AMOS7 \ YOURUM ::
#\[7]AOB6U5LOKZHITWYAMKKFJHHR36NRXNTEDLG2OTI2OBRVMOEQCQDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
