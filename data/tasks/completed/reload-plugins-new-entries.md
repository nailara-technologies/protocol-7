# base : reload loads plugins added since the start

status : DONE 2026-11-29 [ 2d2ef4d4f8, reply line 4646075ff8 ] -- live test open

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


## done

already implemented in 2d2ef4d4f8 [ 2026-11-29 ], with the reply line
refined in 4646075ff8 -- a re-check on 2026-12-02 found nothing open :

- base.reload_plugins : re-reads plugins.load, loads new namespaces \
  modules [ incl. new modules of a known namespace, deferred stubs ],
  then reloads the known ones, logs 'reload_plugins : N new, M reloaded',
  logs plugins removed from plugins.load that stay loaded
- base.parser.config \ base.reload_values \ AMOS7::Config : the start's
  zenka.v7 command lines are kept, a reload compares them ;
  base.cmd.reload replies 'zenka.v7 start commands changed : restart
  needed [ .. ]'
- events.fire \ events.plugin.registry \ events.plugin.missing : an empty
  registry or a missing action type logs level 0 once and notifies once
  [ fresh notice after a recovery and a new loss ]
- tests : bin/test-scripts/test-reload-plugins.pl [ 16 pass ],
  test-events-missing-plugins.pl [ 7 pass ] -- re-run 2026-12-02, format-code -c clean

live test still open [ owner ] : on a running events zenka add a plugin to
plugins.load, `events.reload plugins` -> '[ 1 new ]' ; edit a start
command in zenka.v7, `events.reload config` -> the restart notice ; remove
an action plugin -> one log line + one notify.

#,,,,,,.,,,..,,,,,,,.,.,,,.,,,,,,,,,.,...,..,,..,,...,...,.,.,,,.,,..,,..,...,
#XSNDL5VCON6ARDYAZKTCRV33D2T2SEYYKUP5ADB4CPT567OGVCQ7K4HKVBTGXPZIHMF6UV2VUUK7O
#\\\|TTIIDMPSVSUGLTVCQYRNXHZQKAH23I6ZXSLGYMJYONMNEOSO42L \ / AMOS7 \ YOURUM ::
#\[7]2UBVJXEFNFIJR4F46A2RWHZYHCFIGAKP5RNNHFX3QRUAAVQH4QCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
