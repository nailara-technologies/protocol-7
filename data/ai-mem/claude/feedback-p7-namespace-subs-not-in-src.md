---
name: p7-namespace-subs-not-in-src
description: a $code{'base.x.y'} with no src file may be bin/Protocol-7's sub p7_x__y -- search that form before calling a module missing
metadata:
  type: feedback
---

2026-11-18 : I declared base.assert.harmony missing [ no src file, no `$code{..} =` ] and swapped it for a direct AMOS7 call ; the owner pointed at bin/Protocol-7 using it. it is `sub p7_assert__harmony` [ bin/Protocol-7:3461 ], registered from the p7_ namespace -- it adds -vh \ -vz \ -vd visualization and a no-AMOS7 fallback the direct call lost. reverted in 2c590c1d0.

**Why:** the loader's p7_ subs never appear under their $code name in a text search.

**How to apply:** before calling a `base.*` sub missing, run `bin/Protocol-7 -nc -core-subs <pattern>` [ lists and extracts every p7_ core sub under its $code name ; it missed 16 of 78 until 2026-11-18 -- trailing comments after '{', one-line subs ] ; fallback grep `sub p7_<middle>__<last>`. prefer the registered sub over calling what it wraps.

#,,..,,.,,...,...,.,.,.,.,...,...,...,...,,,.,..,,...,...,.,.,.,,,,.,,,,.,...,
#DUWWJ4FTDAG6MLUSZSBK7TX3KMYFVQCQIE4NAE6KGJMYQ7A6OWHCLRZBJG45TZZO436ZB76PCIFW6
#\\\|DBZARSRKG6SF3B4PJSVVRNFRVIUZWONT7Q663HXNPWV67ANKQZG \ / AMOS7 \ YOURUM ::
#\[7]YMDUR2IVO3HVFJOUUFDC4XCKZD757IDNGXEY5JFWRFUJ5LDK5SBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

2026-12-03 : the `base.` prefix is implicit only in `.v7` start files
[ `[zenka.loop]` ] -- inside a src module write it out : `<[base.zenka.loop]>`.
the short form in a forked child resolved to `v7-zenki.zenka.loop` [ NOT FOUND ].
also : base.interval cap_jitter is absolute SECONDS [ cap + rand(jitter),
default 4 ], not a fraction.

#,,,,,,,,,..,,.,,,..,,.,,,,..,,.,,..,,.,.,,,,,..,,...,...,...,..,,,.,,,,.,..,,
#XMET7ATKVCDCJD6PUKLYI5WLJB4AHJYWTF6SPMVCWWV4CCUNDMN6OBMDR2GIKSPOEM5JJG5UMOR5M
#\\\|ULY2OQN4U5JYWPBLVIDQOMQQPMO2D73XXXXSGITWZQDVDHCFA4V \ / AMOS7 \ YOURUM ::
#\[7]XGOBSFUKLVLJC2C4KY5WEH4FEPSJIW47WXFW5FPOG4VBZXU2USBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
