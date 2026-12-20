"""Generate the New Year wave intro clips with Microsoft Edge TTS.

Speaks ten short DJ-style intros that introduce the New Year wave
(incom_music.ini section [wave]) with the same friendly Russian female voice
as the match announcer, normalized to the same loudness. Output lands next to
the other wave assets: cstrike/sound/incom/newyear_wave_intro_<NN>.mp3 —
edge-tts produces mp3 natively, which is exactly what `mp3 play` expects.

Usage (from the repo root):
    python -X utf8 tools/build_wave_intros.py            # all intros
    python -X utf8 tools/build_wave_intros.py --only 3   # a single intro
    python -X utf8 tools/build_wave_intros.py --force    # ignore cache

The wave announcement window is 8 seconds (announcement_seconds), so every
text is kept short on purpose. Requirements: `pip install edge-tts` and
ffmpeg (winget install Gyan.FFmpeg or any ffmpeg on PATH).
"""

import argparse
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
OUT_DIR = REPO / "cstrike" / "sound" / "incom"

VOICE = "ru-RU-SvetlanaNeural"  # Same voice as the match announcer
ATTEMPTS = 3
MAX_SECONDS = 8.0               # announcement_seconds window in incom_music.ini
LOUDNESS = "loudnorm=I=-14:TP=-1.5:LRA=9"  # same loudness as the announcer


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

INTROS = {
    1: "В Инкомсистем стартует Новогодняя волна! Ловите праздничное настроение — треки уже в эфире!",
    2: "Внимание! На сервер надвигается Новогодняя волна — праздничные треки, прямо в ваши наушники!",
    3: "Бой курантов, снег и мандарины! Стартует Новогодняя волна — прибавьте громкость!",
    4: "В эфире праздничная подборка Инкомсистем! Новогодняя волна — настройте настроение на максимум!",
    5: "Ёлка зажглась, праздники близко! Новогодняя волна стартует — ловите праздничные треки!",
    6: "Новогодняя волна в эфире! От Инкомсистем — с любовью и метелицей хитов!",
    7: "Наушники надеть! Новогодняя волна взлетает — праздничные треки, прямо в самое сердце!",
    8: "На сервер налетела Новогодняя волна! За окном снег — в наушниках хиты!",
    9: "Дед Мороз передаёт привет! Стартует Новогодняя волна — погреемся под праздничные треки!",
    10: "Стартует Новогодняя волна! Куранты и самые горячие праздничные хиты — поехали!",
}


def find_ffprobe():
    found = None
    winget_package = Path.home() / "AppData" / "Local" / "Microsoft" / "WinGet" / "Packages"
    if winget_package.exists():
        candidates = sorted(winget_package.glob("Gyan.FFmpeg*/**/bin/ffprobe.exe"))
        found = str(candidates[0]) if candidates else None
    return found or shutil.which("ffprobe")


def mp3_seconds(ffprobe, path):
    """Duration in seconds via ffprobe; 0.0 when ffprobe is unavailable."""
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


def synthesize(text, mp3_path):
    command = [
        sys.executable, "-m", "edge_tts",
        "--voice", VOICE,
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", type=int, help="regenerate a single intro number")
    parser.add_argument("--force", action="store_true", help="regenerate existing files")
    args = parser.parse_args()

    ffprobe = find_ffprobe()
    ffmpeg = find_ffmpeg()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as temp:
        for number, text in sorted(INTROS.items()):
            if args.only is not None and number != args.only:
                continue
            mp3_path = OUT_DIR / f"newyear_wave_intro_{number:02d}.mp3"
            if mp3_path.exists() and not args.force:
                print(f"[skip] {mp3_path.name} already exists")
                continue
            temp_mp3 = Path(temp) / f"wave_intro_{number}.mp3"
            synthesize(text, temp_mp3)
            # Normalize to the announcer loudness and cap the true peak.
            subprocess.run([
                ffmpeg, "-y", "-loglevel", "error",
                "-i", str(temp_mp3),
                "-af", LOUDNESS,
                "-codec:a", "libmp3lame", "-b:a", "48k",
                str(mp3_path),
            ], check=True)
            seconds = mp3_seconds(ffprobe, mp3_path)
            mark = "ok" if not seconds or seconds <= MAX_SECONDS else "LONG!"
            size_kb = mp3_path.stat().st_size / 1024
            print(f"[done] {mp3_path.name}  {size_kb:5.1f} KB  {seconds:4.1f}s {mark}  «{text}»")

    print(f"Wave intros are ready in {OUT_DIR}")


if __name__ == "__main__":
    main()
