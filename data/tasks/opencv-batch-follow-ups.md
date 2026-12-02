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
