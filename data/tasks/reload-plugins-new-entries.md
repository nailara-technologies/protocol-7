# base : reload loads plugins added since the start

status : TODO 2026-11-28 -- owner agreed ; for a kimi run.

## what happened

the events action \ source plugins came in 43e18c5d0a [ 2026-11-23 ]. the
events zenki on zulum, yourum, delta ran since 2026-11-18 ; the
2026-11-27 deploy did `reload all` : the new core [ events.fire reads
events.plugin.registry ] was loaded, the plugins were not. every event
then failed with "no action plugin 'send-command' loaded" and stayed
'passed' [ zulum : no jobsite scan for 28 h, no dist-upgrade, forensics,
letsencr-renewal overnight ]. fixed live by restarting events there.

## cause

a reload re-interprets the variables of zenka.v7, it does not run its
commands again. `[load_plugins:<plugins.load>]` is such a command : it runs
at the start only. base.reload_plugins reloads only <plugins.status>
[ what was loaded at the start ] -- a namespace or plugin new in
plugins.load is never loaded.

## change

- base.reload_plugins : read plugins.load as it now is [ the variable is
  re-interpreted ], load what is new in it [ namespaces expand to their
  modules, new modules of a known namespace too ], then reload the known
  ones ; report 'N new, M reloaded'
- the start-only commands of zenka.v7 [ load_modules, load_plugins,
  init_modules, root.drop_privs, .. ] : when a reload sees that one changed
  since the start [ keep the start's copy of the command lines ], say so
  in the reply and the log : 'zenka.v7 start commands changed : restart
  needed' -- never silent
- events : when the plugin registry is empty or an event's action type is
  missing at fire time, log level 0 once AND notify [ notify.map ], not
  only per fire

## rules for the implementer

no sha, no json internally ; lowercase comments with [ ] brackets ; perl
floor 5.32 ; tests stub %code like the existing test-*.pl, small sizes,
TMPDIR on a real disk ; no commit, no sign, no reload ; never touch files
you did not change.

#,,,,,,..,.,.,..,,,,,,.,.,.,,,,.,,,.,,..,,,.,,..,,...,...,..,,...,..,,,,.,,..,
#LARCPZCZZ5BQ3C4UIPVNDYW5RDBE5U3KKKEJKRPN3J4C7S56YN6S7J3UHNDM6PMQNLJVTTJ2TLW7I
#\\\|QG6ELL4YYPIRJBHDDGIXO3VM7ZWR5E2JYRZVHDJRSWF2TTNB4PX \ / AMOS7 \ YOURUM ::
#\[7]DEZCM5DC2S4666PDVQOOPX2ABG7YEOGQDQSDVP2R476IKD4AOQAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
