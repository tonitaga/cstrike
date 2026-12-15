import asyncio
import sys

import edge_tts


async def synthesize(text, voice):
    audio = bytearray()
    async for event in edge_tts.Communicate(text, voice).stream():
        if event["type"] == "audio":
            audio.extend(event["data"])
            if len(audio) > 1024 * 1024:
                raise ValueError("Edge audio is too large")
    return audio


if __name__ == "__main__":
    try:
        text = sys.stdin.buffer.read().decode("utf-8")
        audio = asyncio.run(asyncio.wait_for(synthesize(text, sys.argv[1]), timeout=10))
        sys.stdout.buffer.write(audio)
    except Exception as error:
        print(type(error).__name__, file=sys.stderr)
        sys.exit(1)
