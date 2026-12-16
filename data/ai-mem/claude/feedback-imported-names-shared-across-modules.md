---
name: imported-names-shared-across-modules
description: all src modules share one perl package - a later autoload \ use replaces same-named imports [ YAML::Tiny Load over YAML::XS Load ] - call such functions by full name
metadata:
  type: feedback
---

2026-12-16 : models read its registry with YAML::Tiny although yaml_load
said `use YAML::XS qw| Load |` : init_code autoloads YAML::Tiny later, which
exports the same names. 10 of 94 models were known, coding's start model was
'not found', its task waited for days while coding held the gpu lease.

**Why:** there is one package for all modules, the last import wins, and the
order changes between start and reload : it works on some starts only.

**How to apply:** Load \ Dump \ encode \ decode and other common names : write
`YAML::XS::Load( .. )`, never the short import. a loader that returns an empty
result on a parse error also needs a save guard, or the next save replaces
the good file. related : [[core-builtins-forked-children-https]]

#,,,,,.,,,...,...,.,.,,,,,.,,,,,,,,..,,,,,,,.,..,,...,..,,..,,,.,,,.,,,,.,..,,
#3IAYWZWCTMB3EJLDAMJWZCXFHSLWLNANS2FWNQGH3DL4Y6W5PVH4R44CGNGHINGXX7Z73CACHY5JA
#\\\|WNEP76YAU7PYB6YTSFT2W5ZQV5PYYJEMXVIRDAI6NBTOFX7OEN7 \ / AMOS7 \ YOURUM ::
#\[7]UET56B5SOVI7PORS374W2CTM4WACVXEJZE5AALO5CFO5UXY5QCCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
