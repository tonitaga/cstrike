"""Generate match announcer clips with Microsoft Edge TTS.

Every mode combination (mode + goal + final rule) is one self-contained clip:
sound/incom/announcer/<kind>_<goal>[_<rule>].mp3 — e.g. team_200_heads.mp3,
meat_250_explosive.mp3, arms_ffa_heads.mp3. Clips are loudness-normalized
(-14 LUFS) and paced to fit 7.5 seconds. Longer clips are re-synthesized at
+8% and +16% speech rate, with direct tempo adjustment for Retake.

Usage (from the repo root):
    python -X utf8 tools/build_announcer_voice.py              # all clips
    python -X utf8 tools/build_announcer_voice.py --only team_200_heads
    python -X utf8 tools/build_announcer_voice.py --force      # regenerate

Requirements: `pip install edge-tts` and ffmpeg (winget install Gyan.FFmpeg
or any ffmpeg on PATH).
"""

import argparse
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
OUT_DIR = REPO / "cstrike" / "sound" / "incom" / "announcer"

VOICE = "ru-RU-SvetlanaNeural"  # Russian female, friendly and positive
ATTEMPTS = 3
MAX_SECONDS = 7.5
RATES = [None, "+8%", "+16%"]
LOUDNESS = "loudnorm=I=-14:TP=-1.5:LRA=9"


def build_combos():
    """(file stem, text) for every announcer combination."""
    team_goals = [("100", "сто"), ("150", "сто пятьдесят"), ("200", "двести")]
    meat_goals = [("200", "двести"), ("250", "двести пятьдесят"), ("300", "триста")]
    flag_goals = [("10", "десять"), ("15", "пятнадцать"), ("20", "двадцать"), ("30", "тридцать")]
    point_goals = [("300", "триста"), ("400", "четыреста"), ("500", "пятьсот")]
    combos = []

    for goal, words in (("10", "десяти"), ("15", "пятнадцати"), ("20", "двадцати")):
        combos.append((
            f"retake_{goal}",
            f"Перехват! До {words} побед. Бомба на точке. Спецназ, обезвредьте её!",
        ))

    for goal, words in team_goals[1:] + [("250", "двести пятьдесят")]:
        combos.append((
            f"bombardment_{goal}",
            f"Бомбардировка! Общая цель — {words} убийств.",
        ))
        combos.append((
            f"last_bullet_{goal}",
            f"Последний патрон! Общая цель — {words} убийств.",
        ))

    for goal, words in team_goals:
        text = f"Командный бой! Цель матча — {words} убийств."
        combos += [
            (f"team_{goal}_heads", f"{text} Стрельба только по головам!"),
            (f"team_{goal}_none", f"{text} Стрельба без ограничений!"),
            (f"team_{goal}_explosive", f"{text} Патроны разрывные!"),
            (f"team_{goal}_regular", f"{text} Патроны обычные!"),
            (f"team_{goal}", text),
        ]

    for goal, words in meat_goals:
        text = f"Мясорубка! Общая норма — {words} убийств."
        combos += [
            (f"meat_{goal}_heads", f"{text} Стрельба только по головам!"),
            (f"meat_{goal}_none", f"{text} Стрельба без ограничений!"),
            (f"meat_{goal}_explosive", f"{text} Патроны разрывные!"),
            (f"meat_{goal}_regular", f"{text} Патроны обычные!"),
            (f"meat_{goal}", text),
        ]

    for goal, words in flag_goals:
        text = f"Захват флага! Для победы доставьте {words} флагов."
        combos += [
            (f"flag_{goal}_heads", f"{text} Стрельба только по головам!"),
            (f"flag_{goal}_none", f"{text} Стрельба без ограничений!"),
            (f"flag_{goal}_explosive", f"{text} Патроны разрывные!"),
            (f"flag_{goal}_regular", f"{text} Патроны обычные!"),
            (f"flag_{goal}", text),
        ]

    for goal, words in point_goals:
        text = f"Захват точек! Для победы наберите {words} очков."
        combos += [
            (f"points_{goal}_heads", f"{text} Стрельба только по головам!"),
            (f"points_{goal}_none", f"{text} Стрельба без ограничений!"),
            (f"points_{goal}_explosive", f"{text} Патроны разрывные!"),
            (f"points_{goal}_regular", f"{text} Патроны обычные!"),
            (f"points_{goal}", text),
        ]

    for fmt, line in (
        ("team", "Играем командами — продвигает убийство соперника."),
        ("ffa", "Каждый сам за себя — продвигает любое убийство."),
    ):
        combos += [
            (f"arms_{fmt}_heads", f"Гонка вооружений! {line} Стрельба только по головам!"),
            (f"arms_{fmt}_none", f"Гонка вооружений! {line} Стрельба без ограничений!"),
        ]

    return combos


def find_ffmpeg():
    found = shutil.which("ffmpeg")
    if found:
        return found
    winget_package = Path.home() / "AppData" / "Local" / "Microsoft" / "WinGet" / "Packages"
    if winget_package.exists():
        candidates = sorted(winget_package.glob("Gyan.FFmpeg*/**/bin/ffmpeg.exe"))
        if candidates:
            return str(candidates[0])
    raise SystemExit(
        "ffmpeg not found. Install it with: winget install -e --id Gyan.FFmpeg"
    )


def find_ffprobe():
    found = shutil.which("ffprobe")
    if found:
        return found
    winget_package = Path.home() / "AppData" / "Local" / "Microsoft" / "WinGet" / "Packages"
    if winget_package.exists():
        candidates = sorted(winget_package.glob("Gyan.FFmpeg*/**/bin/ffprobe.exe"))
        if candidates:
            return str(candidates[0])
    return None


def synthesize(text, rate, mp3_path):
    command = [
        sys.executable, "-m", "edge_tts",
        "--voice", VOICE,
        f"--text={text}",
        f"--write-media={mp3_path}",
    ]
    if rate:
        command.insert(-2, f"--rate={rate}")

    last_error = None
    for attempt in range(1, ATTEMPTS + 1):
        try:
            subprocess.run(command, check=True, capture_output=True, text=True)
            return
        except subprocess.CalledProcessError as error:
            last_error = error
            time.sleep(attempt * 2)
    raise SystemExit(f"edge-tts failed after {ATTEMPTS} attempts: {last_error}")


def normalize_to_mp3(mp3_path, out_path, ffmpeg, tempo=1.0):
    filters = LOUDNESS if tempo == 1.0 else f"atempo={tempo:.4f},{LOUDNESS}"
    subprocess.run([
        ffmpeg, "-y", "-loglevel", "error",
        "-i", str(mp3_path),
        # Same loudness everywhere, true peak capped so nothing clips.
        "-af", filters,
        "-ac", "1",
        "-ar", "22050",
        "-codec:a", "libmp3lame",
        "-b:a", "48k",
        str(out_path),
    ], check=True)


def mp3_seconds(ffprobe, path):
    if not ffprobe:
        return 0.0
    result = subprocess.run([
        ffprobe, "-v", "error", "-show_entries", "format=duration",
        "-of", "default=nw=1:nk=1", str(path),
    ], check=True, capture_output=True, text=True)
    try:
        return float(result.stdout.strip())
    except ValueError:
        return 0.0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", help="regenerate a single clip by stem")
    parser.add_argument("--force", action="store_true", help="regenerate existing files")
    args = parser.parse_args()

    combos = build_combos()
    names = [name for name, _ in combos]
    if len(names) != len(set(names)):
        raise SystemExit("Duplicate combo names in the generator")
    if args.only is not None and args.only not in names:
        raise SystemExit(f"Clip '{args.only}' is not present in the generator")

    ffmpeg = find_ffmpeg()
    ffprobe = find_ffprobe()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as temp:
        for name, text in combos:
            if args.only is not None and name != args.only:
                continue
            out_path = OUT_DIR / f"{name}.mp3"
            if out_path.exists() and not args.force:
                print(f"[skip] {name}.mp3 already exists")
                continue

            seconds = 0.0
            for rate in RATES:
                raw_mp3 = Path(temp) / f"{name}.mp3"
                synthesize(text, rate, raw_mp3)
                normalize_to_mp3(raw_mp3, out_path, ffmpeg)
                seconds = mp3_seconds(ffprobe, out_path)
                if name.startswith(("retake_", "bombardment_", "last_bullet_")) and seconds > MAX_SECONDS:
                    # Preserve the synthesized voice even when a timed re-synthesis fails.
                    normalize_to_mp3(raw_mp3, out_path, ffmpeg, seconds / (MAX_SECONDS - 0.25))
                    seconds = mp3_seconds(ffprobe, out_path)
                if seconds and seconds <= MAX_SECONDS:
                    break

            mark = "ok" if not seconds or seconds <= MAX_SECONDS else "LONG!"
            size_kb = out_path.stat().st_size / 1024
            print(f"[done] {name}.mp3  {size_kb:5.1f} KB  {seconds:4.1f}s {mark}")

    print(f"Announcer clips are ready in {OUT_DIR}")


if __name__ == "__main__":
    main()
