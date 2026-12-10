---
name: session-handover-rain-routes-beach
description: 2026-12-10 : fast webgl page grid-v17 with routes, dial, ship flight ; design note SPACE-FLIGHT-AND-LAYERED-SCENES ; next candidates
metadata:
  type: project
---

state at end of session, 2026-12-10 late :

- fast page = data/web-root/vhosts/visual.v7.ax/grid-v17-test.html [ webgl, 60 fps ]. committed there : route curves [ f10f4d9ca7 ], node letter lit and depth-correct [ d4fa1ad4d0 ], camera dial [ 542eaa1dd2 ], structure routes + spaceship flight [ 796a615e64 ]. owner : "a small fast shuttle that really flies".
- space.v7.ax/visualization.html is the OLD 2d canvas page : the first route pass went there by mistake [ c44c571dd2 ], kept as reference. its start-up brightening is older than the routes [ firefox ].
- depth lesson : the light target fbo had no depth buffer and the letter shader wrote z = 0 -> four fix rounds did nothing. any depth-tested geometry : z = d - 2, w = d, draw into target.fbo [ now with DEPTH_COMPONENT24 ]. check a mechanism is in effect before tuning it.
- keys : t travel, Shift+T five routes, [ ] dial, \ dial 0, wheel turns the dial in flight, dial kept across flights [ routeDialKept ]. config via url, e.g. ?ship.topSpeed=220 ?dial.eyeFirst=18.
- design note data/md/design/SPACE-FLIGHT-AND-LAYERED-SCENES.md holds all of today's design : dial, scale axis, landing via missing corner, interiors, instancing, terminal + visual consensus, spherical maps, entropy, the plus [ 7 + 5, stator \ rotor, display and control ], inverse grid \ lane light, dry dock + gallery + profiles, perspective resolution, formations \ services \ routes as cache, space memory tiers, references to recombine [ data/asc/what-AI-thinks/html-form/visualizations/ ].
- next candidates : [ 1 ] node groups as pixels of the layer above for text [ voxel letter at the right scale ], [ 2 ] scale waypoints with approach curves, [ 3 ] character blink on \ off [ 1274 \ 769 ms from bin/terminal ] with the cursor breathing, [ 4 ] corridors in the gaps instead of through group centres [ owner to decide ], [ 5 ] ship profiles in a dry dock.
- kimi session for this page : session_56e9e307-1433-40d5-8d6a-4b5235c32556.
- rain : forest-lib 312 drops in /data/audio/rain/, profile \ gusts fields await listening. beach povray in the scratchpad [ may be gone ], v2 timed out : fewer blur samples.
- tasks written today : idle-render-throttling, tuning-dials-channel.

#,,,.,..,,,..,..,,.,,,,.,,,,,,.,.,,.,,.,,,.,,,..,,...,...,..,,.,.,,..,,,,,,..,
#3MNL5B5BGVRIOCHG6MMW63UWRLLO5H33KITGORVI5U35LNHVCOWWCQAGAC5NAH6AF5I764MW3HZCG
#\\\|WXD4WM5N4AL6ZRFENG2NJNGSCWNNVCMGNHEMOQJPGGFB5IJ2P3L \ / AMOS7 \ YOURUM ::
#\[7]FTBBMTYQYK45LD7OMPMKUJTWQLKATSO7G35DYDFMT2MW5ZH574CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
