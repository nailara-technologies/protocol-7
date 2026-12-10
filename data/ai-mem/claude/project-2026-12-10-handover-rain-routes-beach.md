---
name: session-handover-rain-routes-beach
description: 2026-12-10 : fast webgl page grid-v17 [ routes, dial, ship flight, lanes, skeleton routes, node address ] ; design note SPACE-FLIGHT-AND-LAYERED-SCENES ; next candidates
metadata:
  type: project
---

state at end of session, 2026-12-10 late :

- fast page = data/web-root/vhosts/visual.v7.ax/grid-v17-test.html [ webgl, 60 fps ]. committed there : route curves [ f10f4d9ca7 ], node letter lit and depth-correct [ d4fa1ad4d0 ], camera dial [ 542eaa1dd2 ], structure routes + spaceship flight [ 796a615e64 ]. owner : "a small fast shuttle that really flies".
- space.v7.ax/visualization.html is the OLD 2d canvas page : the first route pass went there by mistake [ c44c571dd2 ], kept as reference. its start-up brightening is older than the routes [ firefox ].
- depth lesson : the light target fbo had no depth buffer and the letter shader wrote z = 0 -> four fix rounds did nothing. any depth-tested geometry : z = d - 2, w = d, draw into target.fbo [ now with DEPTH_COMPONENT24 ]. check a mechanism is in effect before tuning it.
- keys : t travel, Shift+T five routes, [ ] dial, \ dial 0, wheel turns the dial in flight, dial kept across flights [ routeDialKept ]. config via url, e.g. ?ship.topSpeed=220 ?dial.eyeFirst=18.
- design note data/md/design/SPACE-FLIGHT-AND-LAYERED-SCENES.md holds all of today's design : dial, scale axis, landing via missing corner, interiors, instancing, terminal + visual consensus, spherical maps, entropy, the plus [ 7 + 5, stator \ rotor, display and control ], inverse grid \ lane light, dry dock + gallery + profiles, perspective resolution, formations \ services \ routes as cache, space memory tiers, references to recombine [ data/asc/what-AI-thinks/html-form/visualizations/ ].
- later the same day [ bff9d0cacd, 347917d9a2 ] : letter one layer up [ glyph pixel = node group, far tile \ close 504 subcubes, groupGain, no depth writes for additive light ], address x y z side by side centred [ underscore under the first = start marker, no time-sequence : phase ambiguity ], scale waypoints + approach strip [ scale.lens 0.3 ], lanes 1 subcube wide owned by the cube they touch [ ccw, A->B \ B->A disjoint ], routes as quantized skeleton + interpolated curve [ route.fillet 0.45 ], camera turn limits [ turnRate 135, turnAccel 450 ]. owner : flight much smoother, end-of-flight scale transition feels integrated.
- corridors were never a decision : they already ran in the gaps between cubes [ my handover wording was wrong ].
- design note grew [ 8f5fa0690e ] : lanes + stateless direction check, skeleton \ @INDEXCUBE \ SHM bridge, node characters [ references, statistical root ], home rings [ own, shared, gap, transit ring by handshake ], display spheres with mask layers, hue as phase \ category offsets \ trends in motion, audio \ sensor fields applied locally.
- next candidates : [ 1 ] ship profiles in a dry dock, [ 2 ] lane light [ inverse grid, traveller takes the lane's light ], [ 3 ] hue field on the page [ rotating, category offsets ], [ 4 ] node character modes [ references, statistical root ], [ 5 ] html signature prefix [ task html-signature-visible-after-html-end, low priority ].
- kimi session for this page : session_56e9e307-1433-40d5-8d6a-4b5235c32556.
- rain : forest-lib 312 drops in /data/audio/rain/, profile \ gusts fields await listening. beach povray in the scratchpad [ may be gone ], v2 timed out : fewer blur samples.
- tasks written today : idle-render-throttling, tuning-dials-channel.

#,,.,,,,.,.,,,,,,,.,,,.,.,,.,,,..,...,,,,,...,..,,...,...,...,,,,,...,.,,,.,.,
#C3Z3S3PPQOH7YRD7G7XVADWZHVESKFUUFHXNJG447KIBPSSUIEUF6WVDYRQ7JLVSEGGFC7Q7J4HLE
#\\\|XDEM3YQ3SJB2LRR6R5X5Q74FX6SHVDH5UPYXGZN3GAGMT4GLP6N \ / AMOS7 \ YOURUM ::
#\[7]JKIIYH352NJTHLHQUDZHE77VEXYIOWY22Z6VBG5AUB2VCUYZH6DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
