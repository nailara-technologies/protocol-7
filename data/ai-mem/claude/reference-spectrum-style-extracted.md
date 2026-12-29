---
name: spectrum-style-extracted
description: the blacklight "spectrum" page style is already extracted : components css + skin chrome -- reuse it for dashboards and pages, never re-extract
metadata:
  type: reference
---

The blacklight page style Taeki likes [ origin : a private interview cheatsheet kept outside the repo because of PII ] is already extracted into the repo :

- `data/web-root/shared/templates/components/spectrum.css` : palette `:root` [ --bg-void, --spectrum-near..far, --glow-*, --ok-green, --warn-amber ] + content components [ sections, tags, flags, glossary table, cue lists, tooltips ]
- `var/httpd/skins/spectrum.tmpl` : page chrome [ sticky glass header that compacts on scroll, pill quick-nav, faint 40 px grid background ]

**Why:** Taeki 2026-12-29 raised re-extracting it from the cheatsheet and had forgotten it was done -- the cheatsheet itself must stay outside the repo [ PII ].
Taeki : close to a BASE style, not only dashboards -- installer forms and settings pages too [ form controls are the missing part : inputs, selects, toggles, sliders, row focus -- the blacklight sphere as the row focus element, the kitten kicking it back to a missing field ].

**How to apply:** new dashboards \ html pages [ e.g. the render vram \ speed graph, the token graph mockup at data/asc/what-AI-thinks/html-form/interactive-dashboards/token_usage_analytics_dashboard.html ] start from spectrum.css + the spectrum skin ; charts drawn locally in the palette, no CDN script loads.

#,,,.,,.,,,,.,,.,,,,,,,.,,,,.,...,,.,,,,,,.,,,..,,...,.,.,.,.,,,,,,,,,,.,,.,.,
#LVJ6CEAXEJKW2ARNKV4WTID27MG3RPGMHOQYVF6S6EITYSYJXATCFMQ767OHUOZ32IS7VUGP6ZMJW
#\\\|QC4NHYXZZTJJATLHUK5O2JNW3MNOC4TCSXPOUDUWAGW2VW3APT6 \ / AMOS7 \ YOURUM ::
#\[7]3BPCE2IEDQ4XS7R4K36PGPY5H57EODZ7KRPKPKHXQ24LUQPORQBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
