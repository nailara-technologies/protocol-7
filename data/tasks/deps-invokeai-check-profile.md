# deps : invokeai check profile [ step 1 of 2 ]

## step 1 [ this task ] : record and check the working install, install nothing

- the default invokeai runs from a conda env : `~<system.admin-user>/miniconda3/envs/invokeai` [ binary `bin/invokeai-web`, see src/invoke-web.init_code ]. on 2026-12-13 : invokeai 6.14.2, torch 2.7.1+cu126, cuda visible.
- add a profile `invokeai` to .deps/profiles.yaml that CHECKS this env only : the env's python imports invokeai and torch, versions match the pins, `torch.cuda.is_available()`. a mismatch or a missing env is reported, never repaired [ the conda env stays hand managed until step 2 ].
- if venv.pm has no form for "check an existing python, install nothing", add the smallest one [ e.g. a `check_only` flag or a `python:` path entry ] and keep it generic : the invoke variants [ invoke-web.variants.<name>.env ] can use it later.
- `bin/p7-deps check invokeai` on this host must report it satisfied.

## step 2 [ later session, not this task ]

a uv venv beside the conda env [ invokeai from pypi + the torch cuda index ], tested with real renders, then external.models.invokeai.binary switched ; the conda env kept until the new one ran for real ; variants one by one.

## rules

- comments lowercase, [ ] annotations. no json internally. touch only the deps files you need [ .deps/profiles.yaml, data/lib-path/pm/AMOS7/deps/*, bin/p7-deps ]. never touch the conda env or invokeai files. never restart invoke-web.
- do not commit, do not sign.

#,,,.,...,...,,,,,,,.,,,.,,..,,..,,.,,.,,,.,.,..,,...,...,...,...,..,,.,,,,,.,
#ZDD7X7LPP3NKI3YKSTTHIJLBHP4YDRTPPXF2DQ6Q3MRR5PMKNA3Z6LBJZPCRV6CCSPFUBEPORSTZQ
#\\\|OMGPMDB22MHNVTYECESUZIUPCIQA6GZPPPTU74AQBQXGXDEDWVN \ / AMOS7 \ YOURUM ::
#\[7]L3KMMHCBF4Y5TWHXRKBRZYKPNQTX6MIPPONVMGDY4TZJRZ5KOWAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
