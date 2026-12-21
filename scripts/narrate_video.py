# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Spoken narration for the demonstration video (scripts/demo_video.py).

  python3 scripts/narrate_video.py voices <out_dir>
      One wav per step with the Piper voice named by PIPER_VOICE (path to the .onnx file,
      its .onnx.json file next to it), and <out_dir>/durations.json ({key: seconds}).
      Needs the piper-tts package for the Python that runs this script.

  python3 scripts/narrate_video.py mux <video_dir> <voices_dir>
      Puts each clip at its time from <video_dir>/timeline.json, mixes one audio track and
      writes <video_dir>/demo.mp4 (H.264 and AAC) from <video_dir>/demo.webm.
      FFMPEG is the path to the ffmpeg program.

Nothing here opens a browser or runs the application.
"""
import array
import json
import os
import re
import subprocess
import sys
import wave
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from demo_video import NARRATION  # the recording runs only under __main__ there


def fail(message):
    sys.exit("narrate_video: " + message)


def need_file(path, hint):
    path = Path(path)
    if not path.is_file():
        fail(f"{path} is missing. {hint}")
    return path


def clip_length(path):
    with wave.open(str(path), "rb") as clip:
        return clip.getnframes() / clip.getframerate()


def voices(out_dir):
    voice = os.getenv("PIPER_VOICE")
    if not voice:
        fail("PIPER_VOICE is not set. Give the path to a Piper .onnx voice file.")
    need_file(voice, "PIPER_VOICE must be the path to a Piper .onnx voice file.")
    need_file(voice + ".json", "The voice's .onnx.json file must sit next to the .onnx file.")
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    durations = {}
    for key, _subtitle, spoken in NARRATION:
        target = out / (key + ".wav")
        done = subprocess.run(
            [sys.executable, "-m", "piper", "-m", voice, "-f", str(target)],
            input=spoken.encode(), capture_output=True,
        )
        if done.returncode != 0 or not target.is_file():
            fail(f"Piper failed for '{key}': {done.stderr.decode()[-400:]}")
        durations[key] = round(clip_length(target), 3)
        print(f"{key}: {durations[key]:.2f} s")
    (out / "durations.json").write_text(json.dumps(durations, indent=2) + "\n")
    print(out.resolve() / "durations.json")


def mix_track(timeline, voices_dir, target):
    """One mono 16-bit wav: every clip added at its start time."""
    rate = None
    placed = []
    for entry in timeline:
        clip = need_file(Path(voices_dir) / (entry["key"] + ".wav"), "Run the voices command first.")
        with wave.open(str(clip), "rb") as w:
            if w.getnchannels() != 1 or w.getsampwidth() != 2:
                fail(f"{clip} is not mono 16-bit")
            if rate is None:
                rate = w.getframerate()
            elif w.getframerate() != rate:
                fail(f"{clip} has another sample rate")
            samples = array.array("h")
            samples.frombytes(w.readframes(w.getnframes()))
        placed.append((int(entry["t"] * rate), samples))
    if not placed:
        fail("timeline.json is empty")
    total = max(start + len(samples) for start, samples in placed)
    mixed = [0] * total
    for start, samples in placed:
        for i, value in enumerate(samples):
            mixed[start + i] += value
    out = array.array("h", (max(-32768, min(32767, v)) for v in mixed))
    with wave.open(str(target), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(out.tobytes())


def mux(video_dir, voices_dir):
    ffmpeg = os.getenv("FFMPEG")
    if not ffmpeg:
        fail("FFMPEG is not set. Give the path to the ffmpeg program.")
    need_file(ffmpeg, "FFMPEG must be the path to the ffmpeg program.")
    video_dir = Path(video_dir)
    webm = need_file(video_dir / "demo.webm", "Record it first with NARRATION_DIR set (make video).")
    timeline = json.loads(need_file(video_dir / "timeline.json", "Record the video first (make video).").read_text())
    track = video_dir / "narration.wav"
    mix_track(timeline, voices_dir, track)
    target = video_dir / "demo.mp4"
    done = subprocess.run(
        [ffmpeg, "-y", "-i", str(webm), "-i", str(track),
         "-map", "0:v:0", "-map", "1:a:0",
         "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "23", "-movflags", "+faststart",
         "-c:a", "aac", "-b:a", "160k", str(target)],
        capture_output=True, text=True,
    )
    if done.returncode != 0:
        fail("ffmpeg failed: " + done.stderr[-600:])
    found = re.search(r"Duration: (\d+):(\d+):([\d.]+)", subprocess.run(
        [ffmpeg, "-i", str(target)], capture_output=True, text=True).stderr)
    if found:
        hours, minutes, seconds = found.groups()
        print(f"duration {int(hours) * 3600 + int(minutes) * 60 + float(seconds):.1f} s")
    print(target.resolve())


def main(argv):
    if len(argv) == 3 and argv[1] == "voices":
        voices(argv[2])
    elif len(argv) == 4 and argv[1] == "mux":
        mux(argv[2], argv[3])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv)
