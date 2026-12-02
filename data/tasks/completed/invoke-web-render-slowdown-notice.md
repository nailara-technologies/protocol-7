# invoke-web : notice when renders slow down [ a degraded host ]

owner 2026-11-30. a slowly degrading host [ fixed only by a windows restart,
wsl --shutdown was not enough ] showed first as rising render times :
qwen-image-2.1 1536x1120 at 69.87 s per denoise pass degraded against 9.85
s healthy [ render-stats ]. nobody noticed for days, the symptoms looked
like model \ lora \ guidance problems.

## rule

- after invoke-web.handler.stats_record writes a row : take this render's
  seconds per denoise pass [ the same value render-stats shows as s/pass ]
- baseline : the median s/pass of the last 21 finished renders [ result
  done ] with the same install, model, width, height -- at least 7 of them,
  else no verdict
- slow : this render > 2.2 x baseline. three slow renders in a row -> ONE
  notification [ events.notify, the way other invoke-web notices go out ] :
  `renders slowed down : <model> <w>x<h> : <s/pass> s per pass, usual
  <baseline> s : 3 in a row` plus the stall hint when the row shows high
  psi memory \ io stall time
- recovered : a render back under 1.3 x baseline after a notice -> one line
  `renders back to normal : <model> : <s/pass> s per pass`
- slow renders must not drag the baseline up : only renders under 1.3 x
  the baseline at their time count as healthy samples [ or exclude rows
  flagged slow ]
- state across restarts : derive it from the stats db, keep only the
  notified flag per model+size in the zenka data

## status

- 2026-11-30 : dispatched to kimi
- 2026-11-30 : review ok [ reuses the render-stats s/pass, notify.warn \
  notify.info like invoke-web.recover.notify ], 12 tests. stall hint above 1 s
  of full memory \ io stall. limit : after more than 64 slow renders of one
  model + size the window holds no healthy samples and the check goes quiet
  -- the first notice comes within the first slow renders. live after an
  invoke-web reload

#,,..,..,,..,,..,,..,,,,,,,..,.,.,.,,,,,.,,.,,..,,...,...,,..,.,.,,,,,,.,,..,,
#WDOHFT2CPAUAT5WIMDZDYFA3LSXO5ARA7X363VTCZIGQLQSOWSYID2BYKEBMZIQG5OWBCBZVECYB6
#\\\|C6L6KIUAN2LT3W76SIJO53NKDR4SELRNO2AHFLSJIWDUMSY4KIQ \ / AMOS7 \ YOURUM ::
#\[7]7QOW5A3H6XEIAYDELDQE23LMP5OP2UEKNHJRMIU5KELSJMZDWYCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
