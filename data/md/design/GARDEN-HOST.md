# garden host : default template

status 2027-01-01 : idea and first defaults, nothing reads this yet. by Taeki
and claude, to be refined. all numbers are starting points, not measured.

a place where birds, cats and other visitors are looked after without a button
to press. they wake up, and the day begins.

## principles

- document first, interpret later. originals stay
- one sense wakes the next, no single sense decides
- food and water need no recognition. limits protect the guests
- when something fails, there is still water, and light and pumps go off
- quiet, dim, slow. the guests show whether it is right [ crest flat = fine ]
- listen only, never play calls outside
- private by default, people are not a subject
- cats and birds have separate places

## defaults

```
## senses, each one wakes the next ##
garden.wake.by                = chirp motion
garden.wake.stages            = microphone camera detection vision

## morning : first chirp near dawn ##
garden.morning.trigger        = first-chirp
garden.morning.before_dawn    = 77      ## minutes, earlier chirps are ignored
garden.morning.without_chirp  = sunrise ## the day starts anyway
garden.light.fade_minutes     = 13
garden.light.colour           = amber
garden.light.brightest        = 0.13    ## share of full, pointing down
garden.light.off              = daylight
garden.desk_lamp              = yes

## moving water : follows the birds ##
garden.pump.start             = morning
garden.pump.stop              = last-chirp
garden.pump.pause_after       = 42      ## minutes without a visitor
garden.pump.in_heat           = always

## water level : day and night ##
garden.water.sensors          = 2       ## different types, must agree
garden.water.refill_below     = 0.7
garden.water.refill_when      = nobody-there
garden.water.refill_speed     = slow
garden.water.refills_a_night  = 5       ## more : stop and tell, maybe a leak
garden.water.tank_warn_days   = 4
garden.water.frost            = pump-off

## food ##
garden.food.refill_by         = weight  ## never by request
garden.food.form              = shredded
garden.food.portion           = small
garden.food.entrance_mm       = 28      ## small birds, own place for larger ones

## moments ##
garden.moment.by              = chirp movement close
garden.moment.seconds         = 24      ## before and after
garden.frame.own_places       = 5       ## of 13, own garden first

## messages ##
garden.report.when            = morning
garden.report.at_once         = leak tank-low sensors-disagree
```

## the day

| when | what |
|---|---|
| first chirp | light fades in, water starts to move, camera looks, desk lamp |
| day | food by weight, moments are kept, pump rests without visitors |
| last chirp | light and pump fade out |
| night | still water, quiet refill, infrared only |
| morning | report : refills, first chirp, visitors, food left |

## open

- a cat near the feeder : warning light for the birds, which pattern
- how sensors and pumps are connected, which small computer
- frost : heated bowl or fresh water by hand
- cleaning : reminder by days and by visitors
- question sets per species

## as an appliance

one of several with the same core : best moments of a camera. a shelter with
kittens, a garden with birds. offered as a present that runs at their place,
with a settings file a person or an ai can adjust.

- recipe : `cfg/appliances/<Name>/role.cfg`, one description for image and
  running host [ `data/tasks/arm-awareness-p7-deps-install-x11.md` ]
- image : a `p7-host-build` that stopped early and finishes at first boot,
  keys and identity only there [ `FLOW-HOME-MEDIA-AND-MEETING-NETWORK.md` 4 ]
- first stage needs no graphics card : the day's best pictures and clips
- before it is offered : the selection puts faces first, weeks of trial

notes : `data/ai-mem/claude/project-2026-12-31-garden-birds-moments.md`

#,,.,,,.,,,,,,...,,,.,.,.,,..,,.,,,.,,,,,,...,..,,...,...,...,...,,,.,..,,...,
#UNQENYV6S2HYYIBUNQJDNVD76GOGKL6GJOPM32YTR2C5YAU4KNFYORHKVVN3L5BTSGWPIHRHTCXZS
#\\\|4ESGE4T5HNQI7422OZJGOSUQ6W4DM544YRCXGWCOPIHDMF3F2VA \ / AMOS7 \ YOURUM ::
#\[7]XKGQM35ZRTMT77SUOO72DMKUFEHGWC36W7ALKMBOEOC7FI2FUWCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
