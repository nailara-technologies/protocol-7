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

notes : `data/ai-mem/claude/project-2026-12-31-garden-birds-moments.md`

#,,.,,.,.,.,,,,,.,.,,,.,.,,,,,.,,,,.,,...,..,,..,,...,.,.,...,,.,,,,,,...,...,
#KZ5SAOGAZ2CTBUM46Y52GAKDYKJFFIWX4XWWS6ZX4OA33LCG24LN62TDGZFNWEKJBII2KSJY34C26
#\\\|LWLYO2O5DCF5ANBKL223JJB7PBT4UN7C4DFLSN6TNMMZHUJVSIF \ / AMOS7 \ YOURUM ::
#\[7]UIT5J2GU4DZZP7TUL72OXKUBCII2TRI3K6TM2JGIVST6RYC3E4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
