# redundant base module loading on reload

seen 2026-12-03 : `invoke-web.reload source` logs `:[src]: m.,/base.*` loads
one by one [ base.gpu.query_memory, base.list.element.add, base.load_config_file
.. ] although the `base` namespace already covered them earlier in the same
load. not the only zenka.

to check :
- which list adds them a second time [ modules.load entries, deps/src-used,
  subroutines.load-early, the reload path ]
- whether the second load compiles again [ time \ memory ] or only logs
- one fix in the loader, not per zenka

#,,..,..,,..,,,,,,,,,,...,.,,,,,.,...,,.,,,,,,..,,...,...,.,,,,,.,,..,,,.,.,,,
#QHECW3RNI42V5KI56ATPSJVIA6EY7VSGYHZALDYHESAUL73AN2JO75TPRNIUSQYCGD6FC2KKBPXCI
#\\\|KB3XGYRSZPH6HKVOW37CZDFQ2IN6AMSRDBHCGGPYBEJMYQ2UKNM \ / AMOS7 \ YOURUM ::
#\[7]X4SK2Q37QFGNI5DCEGJFVXGWOJDOHB7JVK66FXPKFJ3CHOI2OQDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
