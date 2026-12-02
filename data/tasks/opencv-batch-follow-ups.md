# opencv : batch follow-ups after the 2026-12-02 review

status : open [ 2026-12-02 ] -- review of fe7a276d11, items 1-3 fixed in the working tree, unsigned

## verify first [ after the 7d reset ]

- `opencv.reload plugins`, then `opencv.batch-detect <dir> faces limit=3` twice :
  the second run detects the cut image again [ no `.p7` record for a truncated list ]
- a `yolo_model=<own.onnx>` cats run passes [ the pin covers the bundled yolox only ]
- batch scan reaches subfolders again, sorted before `sample=` -- confirm
  recursion was wanted [ the commit had switched to a flat readdir ]

## open

- model reuse : `_faces` builds yunet + sface, `_nsfw` an onnxruntime
  InferenceSession for EVERY image. cache per [ model_dir, kind ] in the
  python globals [ yunet : setInputSize per image ] -- most of a batch's time
- set-up re-fetch : a file >= 1 KB not starting with `<` counts valid, a pin
  mismatch fails set-up but never re-downloads. on mismatch : move it to
  `<name>.rejected`, fetch again, verify again, one retry only
- [ done 2026-12-02 ] faces-compare zero-norm guard
- nsfw onnxruntime pip pin `1.32.0` : check it exists for the host python,
  else the deb `python3-onnxruntime` [ already in the profile ] is the path

## notes

- record skip test = `<sum>.<kind>.p7` exists : any partial record blocks
  future runs, keep that in mind for new settings that shape the result

#,,,,,.,.,,..,...,.,,,.,,,,..,.,,,.,,,...,..,,..,,...,..,,.,.,...,..,,,,,,..,,
#7244ZPC2RO4JPOCIT4QY4XOX4J26JG4TALYFR2TZ6YWOMWHR47ROMTY6SVSWJJWU2C5SJD5GF3HGU
#\\\|VBY32NHNRAYG5ZECT27FVRWLJLYM4YMMWQNASUHFZVUYIBA6EB5 \ / AMOS7 \ YOURUM ::
#\[7]CIVFATQWCGT4EW7ZDMCTWFRQZR26P4RL7H6PPIZZSPKTPDZZPUDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
