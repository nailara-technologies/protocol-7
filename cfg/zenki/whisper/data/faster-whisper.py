#!/usr/bin/env python3
import sys
from pathlib import Path

try:
    from faster_whisper import WhisperModel
except ImportError:
    print("error: faster-whisper is not installed", file=sys.stderr, flush=True)
    sys.exit(42)


def stamp(seconds):
    milliseconds = max(0, round(seconds * 1000))
    hours, milliseconds = divmod(milliseconds, 3600000)
    minutes, milliseconds = divmod(milliseconds, 60000)
    secs, milliseconds = divmod(milliseconds, 1000)
    return f"{hours:02d}:{minutes:02d}:{secs:02d}.{milliseconds:03d}"


model_name, audio, output_dir = sys.argv[1:4]
model = WhisperModel(model_name, device="cuda", compute_type="float16")
# a music intro alone decided the language [ one 30 s window ] : several
# windows vote, and the voice activity filter keeps music and silence out
segments, info = model.transcribe(
    audio, vad_filter=True, language_detection_segments=4
)
name = Path(audio).with_suffix(".vtt").name
output = Path(output_dir) / name
with output.open("w", encoding="utf-8") as vtt:
    vtt.write("WEBVTT\n\n")
    vtt.flush()
    for segment in segments:
        text = segment.text.strip()
        if text:
            vtt.write(f"{stamp(segment.start)} --> {stamp(segment.end)}\n{text}\n\n")
            vtt.flush()
        if info.duration:
            percent = min(99, int(segment.end * 100 / info.duration))
            print(f"progress = {percent}%", file=sys.stderr, flush=True)
print("progress = 100%", file=sys.stderr, flush=True)

#,,,,,...,.,,,...,.,,,,,,,...,..,,,.,,.,,,,..,..,,...,...,..,,.,.,.,,,...,...,
#EI5GV5SRHP2KB2MSRJXEM7PYY53PFKJXTTQEG44KJKT5B3GZAIXWOADUSGPIHYW4IYSTPBU27RGL2
#\\\|RFHLED5GGCOXKBCQ4CYWJYOQ3HB4TWOEOCPD47VD3P5BLKAZ52I \ / AMOS7 \ YOURUM ::
#\[7]LVAY5JST4NO2SOB2TGLIEP7VFUCCKZZPNIMRCIPSX6QCU7SN32CY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
