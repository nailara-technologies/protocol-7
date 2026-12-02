# opencv : batch follow-ups after the 2026-12-02 review

status : open [ 2026-12-02 ] -- review of fe7a276d11, items 1-3 fixed in the working tree, unsigned

## verify first [ after the 7d reset ]

- `opencv.reload plugins`, then `opencv.batch-detect <dir> faces limit=3` twice :
  the second run detects the cut image again [ no `.p7` record for a truncated list ]
- a `yolo_model=<own.onnx>` cats run passes [ the pin covers the bundled yolox only ]
- batch scan reaches subfolders again, sorted before `sample=` -- confirm
  recursion was wanted [ the commit had switched to a flat readdir ]

## open

- [ done 2026-12-02 ] model reuse : _cached per [ kind, path ], reloads on a new mtime -- verify a batch run is faster and yunet still sizes per image
- [ done 2026-12-02 ] set-up re-fetch : a pin mismatch moves the file to .rejected, fetches once more, verifies again
- [ done 2026-12-02 ] faces-compare zero-norm guard
- nsfw onnxruntime pip pin `1.32.0` : check it exists for the host python,
  else the deb `python3-onnxruntime` [ already in the profile ] is the path

## notes

- record skip test = `<sum>.<kind>.p7` exists : any partial record blocks
  future runs, keep that in mind for new settings that shape the result

#,,..,.,.,..,,.,,,,.,,...,..,,.,,,.,.,.,.,..,,..,,...,...,,..,,,.,,,.,,,,,,,,,
#RPFFOCALJC5TWXODTGC66JBJGC5JPFGEJ4G5JPXNEZWVF5RVOSDXTTGLGXT7JVXG6HL7TWFP3DRVI
#\\\|EBYK3KNEELGQQ72C6CO37QZOOGSCDHFSWZFMYWFKAHCLTT5ZLAS \ / AMOS7 \ YOURUM ::
#\[7]NVHIXRNUVCI4YAL43CF3AISPBGCM4WETMEZMZLUWSZXGS7QZNYBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## live 2026-12-02 [ after the reset ]

- verified : limit cut leaves no record and the next run detects again [ /data/test-images
  elves-twice.png, two faces, limit=1 ] ; skip \ sorted scan \ pins \ onnxruntime 1.32.0 [ py 3.14 ]
- FIXED : batch children never exited -- exit() ran onnxruntime's atexit handler, which
  std::thread::join()s pool threads created in the parent before the fork [ gdb ] : orphans
  of 190-430 MB each. now base.exit skips atexit when <system.exit.skip_atexit> [ opt-in, set
  in the opencv batch child ] and the parent reports the child to v7-zenki [ report_child_pid ]
- FIXED : the first batch child after an on-demand start lost its log lines -- it inherited the
  parent's log send-buffer mid-request [ waiting \ n.o.-asking answered to the parent ].
  base.log.send-buffer.after-fork resets it [ usable by every fork child ]
- open : YuNet \ NudeNet see one of the two stylized elves [ elves.png ] -- realistic, not a bug
- DONE : python loads on the first detection [ opencv.python.ensure ] : a batch-only parent
  stays 1 thread, 94 MB. a child of a parent that did load python rebinds MODEL_CACHE and
  keeps the inherited one referenced [ destroying it joins missing threads too ]
- seen live : v7-zenki KILLed a hung registered child at opencv idle shutdown [ safeguard works ]
- later : weather \ vision-batch \ image2html \ pdf \ letsencr \ mpv fork children could call
  base.log.send-buffer.after-fork too [ same inherited state, not seen failing yet ]

#,,..,...,,.,,,,.,,,,,...,.,,,,,.,.,,,,,.,,..,..,,...,...,,,.,,..,..,,,,.,..,,
#OR2VV6NSAH3EJCRNOOFQWL54ACMAXA7HHU3ZKZ3RTZIM26JCYZOAECYTLQYWBG5JOJD7RF7A7NMDS
#\\\|22HV7CXYJPUWQ3WQIWWOHTVKCIAZJIRLASNZ3BR2T5ODSB46WVU \ / AMOS7 \ YOURUM ::
#\[7]FXJ5ZEIW2FHGXESKXHZOF5FDKQOEDJZB7RCIT2ST4V5AS3TM6MCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
