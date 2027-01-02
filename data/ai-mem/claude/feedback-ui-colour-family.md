---
name: ui-colour-family
description: colours Taeki settled on for terminals and views : one blue to violet family, no cyan, no signal yellow, no orange, no grey
metadata:
  type: feedback
---

2027-01-02, tried live on the claude code window, Taeki : "that calmed the ui down a lot".

- text : blue to violet, OKLCH hue 258 to 293, as light as the grey it replaces
- ground of an area : very dark blue `15113D`, text on it `B5BCEB` [ contrast 9.6 ]
- activity : deep purple `8D52DB` in place of orange
- states : blue `2D8FC5`, light blue `6DA0D4`. a cyan near hue 200 [ `04A3A9`, `00D7D7` ] is to be avoided
- errors : a calm rose `C26594` in place of the loud pink red, still the warmest colour. mode `4679DB`
- a dark yellow turns grey : change the hue instead of darkening it
- glow : deep blue `1714FF`, darker to the eye than the text beside it
- average lightness of a view stays near its ground [ L* 9 over 3 ], the brightest spot below the text

**Why:** several full strength colours compete with the text and with each other. in one family only what should stand out does.
**How to apply:** start new views, themes and terminals from these values, show a change live, then put it into the config. colours that carry a state take no part in modulation. values live in `cfg/zenki/mix-view/zenka.v7`. see [[no-dull-grey-in-fields]], [[console-highlight-confined]].

#,,.,,...,,,,,...,,,,,,,,,.,,,...,,.,,..,,,,.,..,,...,...,,..,..,,,.,,...,...,
#SQJKY4D3D3UBW3ITUEVVKQD4BD4K2ZBRNZOKD7OZ375A7NZ7LEKMGOFC6RIWZ2UJX2NSCL3OFVJVY
#\\\|UEI5JMNAUJJKSJDTMUDXZ2AV5OQPS74Y2RZNIMQ5KWIU5XS244X \ / AMOS7 \ YOURUM ::
#\[7]WMOGKS56AJW6DS5K46TUF2T2XWJRBGVK72Y3LN2V3IJBEIFHHYAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
