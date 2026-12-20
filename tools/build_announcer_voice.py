"""Generate the match announcer voice clips with Microsoft Edge TTS.

Reads the numbered lines from docs/announcer.md, speaks every line with a
Russian female neural voice and writes mp3 clips (mono, 22050 Hz, 48 kbps)
under cstrike/sound/incom/announcer/match_<N>.mp3. The announcer plays them
through the client mp3 channel, which gameplay sounds never interrupt.

Usage (from the repo root):
    python -X utf8 tools/build_announcer_voice.py            # all lines
    python -X utf8 tools/build_announcer_voice.py --only 8   # a single line
    python -X utf8 tools/build_announcer_voice.py --force    # ignore cache

Requirements: `pip install edge-tts` and ffmpeg (winget install Gyan.FFmpeg
or any ffmpeg on PATH).
"""

import argparse
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
ANNOUNCER_MD = REPO / "docs" / "announcer.md"
OUT_DIR = REPO / "cstrike" / "sound" / "incom" / "announcer"

VOICE = "ru-RU-SvetlanaNeural"  # Russian female, friendly and positive
RATE = "-5%"                    # slightly slower for clarity over gunfire
SAMPLE_RATE = "22050"           # GoldSrc-friendly voice sample rate
TAIL_PAD = "0.35"               # breathing room between chained clips
ATTEMPTS = 3


def read_announcer_lines():
    """Parse the numbered | № | context | text | rows of docs/announcer.md."""
    section = ANNOUNCER_MD.read_text(encoding="utf-8").split("## Строчки", 1)[1]
    section = section.split("## ", 1)[0]
    entries = []
    for line in section.splitlines():
        match = re.match(r"^\|\s*(\d+)\s*\|[^|]*\|\s*(.+?)\s*\|\s*$", line)
        if match:
            entries.append((int(match.group(1)), match.group(2)))
    return entries


def find_ffmpeg():
    found = shutil.which("ffmpeg")
    if found:
        return found
    winget_link = Path.home() / "AppData" / "Local" / "Microsoft" / "WinGet" / "Links" / "ffmpeg.exe"
    if winget_link.exists():
        return str(winget_link)
    winget_package = Path.home() / "AppData" / "Local" / "Microsoft" / "WinGet" / "Packages"
    for candidate in sorted(winget_package.glob("Gyan.FFmpeg*/**/bin/ffmpeg.exe")):
        return str(candidate)
    raise SystemExit(
        "ffmpeg not found. Install it with: winget install -e --id Gyan.FFmpeg"
    )


def synthesize(text, mp3_path):
    """Speak one line into mp3; edge-tts needs a couple of tries sometimes."""
    command = [
        sys.executable, "-m", "edge_tts",
        "--voice", VOICE,
        f"--rate={RATE}",
        f"--text={text}",
        f"--write-media={mp3_path}",
    ]
    last_error = None
    for attempt in range(1, ATTEMPTS + 1):
        try:
            subprocess.run(command, check=True, capture_output=True, text=True)
            return
        except subprocess.CalledProcessError as error:
            last_error = error
            time.sleep(attempt * 2)
    raise SystemExit(f"edge-tts failed after {ATTEMPTS} attempts: {last_error}")


def normalize_to_mp3(mp3_path, out_path, ffmpeg):
    subprocess.run([
        ffmpeg, "-y", "-loglevel", "error",
        "-i", str(mp3_path),
        # Same loudness as before, but mp3 output: the announcer plays through
        # the client mp3 channel, which gameplay sounds never interrupt.
        "-af", f"loudnorm=I=-14:TP=-1.5:LRA=9,apad=pad_dur={TAIL_PAD}",
        "-ac", "1",
        "-ar", SAMPLE_RATE,
        "-codec:a", "libmp3lame",
        "-b:a", "48k",
        str(out_path),
    ], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", type=int, help="regenerate a single line number")
    parser.add_argument("--force", action="store_true", help="regenerate existing files")
    args = parser.parse_args()

    entries = read_announcer_lines()
    if not entries:
        raise SystemExit(f"No numbered lines found in {ANNOUNCER_MD}")
    numbers = [number for number, _ in entries]
    if numbers != list(range(1, len(numbers) + 1)):
        raise SystemExit(f"Line numbering is broken in {ANNOUNCER_MD}: {numbers}")
    if args.only is not None and args.only not in numbers:
        raise SystemExit(f"Line {args.only} is not present in {ANNOUNCER_MD}")

    ffmpeg = find_ffmpeg()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as temp:
        for number, text in entries:
            if args.only is not None and number != args.only:
                continue
            out_path = OUT_DIR / f"match_{number}.mp3"
            if out_path.exists() and not args.force:
                print(f"[skip] match_{number}.mp3 already exists")
                continue
            mp3_path = Path(temp) / f"match_{number}.mp3"
            synthesize(text, mp3_path)
            normalize_to_mp3(mp3_path, out_path, ffmpeg)
            size_kb = out_path.stat().st_size / 1024
            print(f"[done] match_{number}.mp3  {size_kb:6.1f} KB  «{text}»")

    print(f"Announcer clips are ready in {OUT_DIR}")


if __name__ == "__main__":
    main()
