# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

"""Assemble demo-showcase.mp4 from the recordings, the cards and the narration.

  python3 scripts/showcase/compose.py \
      --rec artifacts/showcase/rec --cards artifacts/showcase/cards \
      --audio artifacts/showcase/voice --narration scripts/showcase/narration.json \
      --out artifacts/showcase/demo-showcase.mp4

Inputs
  --rec        stage.webm, app.webm, timeline.json (from record.py)
  --cards      <key>.png for every scene whose layout is "card" (from cards.py)
  --audio      <key>.wav for every scene, and optionally durations.json
               ({"key": seconds}); without it the lengths are read from the WAVs
  --narration  narration.json (from narrate.py)

Output: 1920x1080, 30 fps, H.264 yuv420p crf 20, AAC 192k, +faststart.

How it is built
  Each scene becomes one video segment (scene.mp4 in the work folder):
    stage  the stage recording full screen, scaled into 1642x924
    split  real app 40% on the left (768 px, scaled to fit its content), telemetry 60% on the right
    card   the card PNG
  A scene lasts lead + narration + tail seconds, so a sentence is never cut.
  Footage starts at the scene's phase timestamp (timeline.json) plus offset_s minus
  pre_s. If the narration is longer than the footage that is left, the picture is
  slowed by up to 15 percent, and beyond that the last frame is held.
  Subtitles are burned in with drawtext from the narration text, sentence by
  sentence, in the strip below the picture (y 924 to 1080).
  Segments are joined with 0.4 s crossfades next to cards and hard cuts between
  footage. Each narration clip is delayed to its scene start and mixed.
Runs ffmpeg at nice 19 with 4 threads. FFMPEG=/path/to/ffmpeg selects the binary.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import wave
from pathlib import Path

W, H, FPS = 1920, 1080, 30
BAND_Y = 924
FADE = 0.4
BG = "0x0b1118"
MAX_SLOW = 1.15
SUB_SIZE = 40
SUB_COLS = 66


def run(cmd, cwd=None):
    full = (["nice", "-n", "19"] if shutil.which("nice") else []) + cmd
    p = subprocess.run(full, cwd=cwd, capture_output=True, text=True)
    if p.returncode != 0:
        sys.stderr.write(p.stderr[-3000:])
        sys.exit("compose: command failed: %s" % " ".join(cmd[:6]))
    return p.stderr


def find_font():
    for pat in ("DejaVu Sans", "Noto Sans", "sans-serif"):
        try:
            f = subprocess.run(["fc-match", "-f", "%{file}", pat], capture_output=True, text=True).stdout.strip()
        except OSError:
            f = ""
        if f and Path(f).exists():
            return f
    sys.exit("compose: no system font found (install fontconfig and a sans font)")


def media_duration(ffmpeg, path):
    p = subprocess.run([ffmpeg, "-hide_banner", "-i", str(path)], capture_output=True, text=True)
    m = re.search(r"Duration:\s*(\d+):(\d+):([\d.]+)", p.stderr)
    if not m or m.group(1) == "N/A":
        return None
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))


def wav_seconds(path):
    with wave.open(str(path)) as w:
        return w.getnframes() / float(w.getframerate())


def wrap(text, cols):
    lines, cur = [], ""
    for word in text.split():
        if cur and len(cur) + 1 + len(word) > cols:
            lines.append(cur)
            cur = word
        else:
            cur = (cur + " " + word).strip()
    if cur:
        lines.append(cur)
    return lines


def split_chunks(text, limit=2 * SUB_COLS):
    """Sentences, and clauses when a sentence would need more than two lines."""
    out = []
    for s in re.split(r"(?<=[.?!])\s+", text.strip()):
        parts = [s]
        while any(len(p) > limit for p in parts):
            nxt = []
            for p in parts:
                if len(p) <= limit:
                    nxt.append(p)
                    continue
                mid = len(p) // 2
                cuts = [m.end() for m in re.finditer(r",\s+", p)] or [m.end() for m in re.finditer(r"\s+", p)]
                c = min(cuts, key=lambda x: abs(x - mid))
                nxt += [p[:c].strip(), p[c:].strip()]
            parts = nxt
        out += parts
    return [c for c in out if c]


def build_subs(text, start, length):
    """List of (lines, t0, t1) timed by character count, inside [start, start+length]."""
    chunks = split_chunks(text)
    total = sum(len(c) for c in chunks) or 1
    t = start
    res = []
    for c in chunks:
        d = length * len(c) / total
        res.append((wrap(c, SUB_COLS), t, t + d))
        t += d
    return res


def esc_path(p):
    return str(p).replace("\\", "/").replace(":", "\\:")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rec", required=True)
    ap.add_argument("--cards", required=True)
    ap.add_argument("--audio", required=True)
    ap.add_argument("--narration", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--work", help="work folder (default: next to --out)")
    ap.add_argument("--ffmpeg", default=os.getenv("FFMPEG") or shutil.which("ffmpeg"))
    ap.add_argument("--preset", default="medium")
    ap.add_argument("--crf", default="20")
    ap.add_argument("--app-crop-x", type=int, default=230, help="left edge of the 768 px crop of the app page scaled to 1229 px wide")
    a = ap.parse_args()
    if not a.ffmpeg:
        sys.exit("compose: ffmpeg not found; set FFMPEG or --ffmpeg")
    ff = a.ffmpeg
    rec, cards, audio = Path(a.rec), Path(a.cards), Path(a.audio)
    out = Path(a.out).resolve()
    work = Path(a.work).resolve() if a.work else out.parent / (out.stem + "-work")
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    font = find_font()

    scenes = json.loads(Path(a.narration).read_text())["scenes"]
    tl = json.loads((rec / "timeline.json").read_text())
    phases = {p["phase"]: p for p in tl["phases"]}
    dur_file = audio / "durations.json"
    durs = json.loads(dur_file.read_text()) if dur_file.exists() else {}
    vid = {n: (rec / (n + ".webm")).resolve() for n in ("stage", "app")}
    vlen = {}
    for n in vid:
        d = media_duration(ff, vid[n])
        vlen[n] = min(d, tl["end"][n + "_s"]) if d else tl["end"][n + "_s"]

    # Narration lengths.
    for sc in scenes:
        wavp = audio / (sc["key"] + ".wav")
        if not wavp.exists():
            sys.exit("compose: missing %s" % wavp)
        sc["_wav"] = wavp.resolve()
        sc["_len"] = float(durs.get(sc["key"]) or wav_seconds(wavp))
        if sc["layout"] == "card" and not (cards / (sc["card"] + ".png")).exists():
            sys.exit("compose: missing card %s.png" % sc["card"])
        if sc["layout"] != "card" and sc["phase"] not in phases:
            sys.exit("compose: phase %r not in timeline.json" % sc["phase"])

    # Timing: segment lengths and start times on the final timeline.
    n = len(scenes)
    fade_after = [i < n - 1 and (scenes[i]["layout"] == "card" or scenes[i + 1]["layout"] == "card") for i in range(n)]
    starts, lens, leads = [], [], []
    t = 0.0
    for i, sc in enumerate(scenes):
        lead = 0.55 if i > 0 and fade_after[i - 1] else 0.25
        tail = 0.65 if fade_after[i] else 0.5
        D = lead + sc["_len"] + tail
        starts.append(t)
        lens.append(D)
        leads.append(lead)
        t += D - (FADE if fade_after[i] else 0)
    total = t + (FADE if fade_after[-1] else 0) if n else 0
    total = starts[-1] + lens[-1]

    # Segments.
    for i, sc in enumerate(scenes):
        D = lens[i]
        seg = "seg_%02d_%s.mp4" % (i, sc["key"])
        subs = build_subs(sc["text"], leads[i], sc["_len"])
        # subtitle text files and drawtext chain
        dt = []
        for j, (lines, t0, t1) in enumerate(subs):
            block = len(lines) * (SUB_SIZE + 12)
            y0 = BAND_Y + (H - BAND_Y - block) // 2
            for k, line in enumerate(lines):
                fn = "sub_%02d_%02d_%d.txt" % (i, j, k)
                (work / fn).write_text(line)
                dt.append(
                    "drawtext=fontfile=%s:textfile=%s:expansion=none:fontsize=%d:fontcolor=white:borderw=2:bordercolor=black@0.6:"
                    "x=(w-text_w)/2:y=%d:enable='between(t,%.3f,%.3f)'"
                    % (esc_path(font), fn, SUB_SIZE, y0 + k * (SUB_SIZE + 12), t0, t1 + 0.05 if j == len(subs) - 1 else t1))
        band = "drawbox=x=0:y=%d:w=%d:h=%d:color=%s:t=fill,drawbox=x=0:y=%d:w=%d:h=2:color=0x2a3947:t=fill" % (BAND_Y, W, H - BAND_Y, BG, BAND_Y, W)
        cmd = [ff, "-y", "-hide_banner", "-loglevel", "error", "-threads", "4"]
        info = ""
        if sc["layout"] == "card":
            cmd += ["-loop", "1", "-framerate", str(FPS), "-t", "%.3f" % D, "-i", str((cards / (sc["card"] + ".png")).resolve())]
            graph = "[0:v]scale=%d:%d,setsar=1,format=yuv420p,%s[v]" % (W, H, ",".join([band] + dt))
        else:
            ph = phases[sc["phase"]]
            rel = float(sc.get("offset_s", 0)) - float(sc.get("pre_s", 0))
            srcs = {"stage": max(0.0, ph["stage_s"] + rel)}
            if sc["layout"] == "split":
                srcs["app"] = max(0.0, ph["app_s"] + rel)
            # How much footage is left, and whether to slow or hold.
            avail = min(vlen[k] - srcs[k] for k in srcs)
            avail = max(avail, 0.1)
            stretch = 1.0
            if D > avail:
                ratio = D / avail
                if ratio <= MAX_SLOW:
                    stretch = ratio
                    info = "slowed x%.2f" % ratio
                else:
                    info = "holds last frame for %.1f s" % (D - avail)
            take = min(D / stretch, avail)
            inputs = []
            for k in srcs:
                cmd += ["-ss", "%.3f" % srcs[k], "-t", "%.3f" % (take + 0.1), "-i", str(vid[k])]
                inputs.append(k)
            slow = "setpts=%.4f*PTS," % stretch if stretch != 1.0 else ""
            base = "color=c=%s:s=%dx%d:r=%d:d=%.3f[bg];" % (BG, W, H, FPS, D)
            if sc["layout"] == "stage":
                graph = base + "[0:v]%sfps=%d,scale=1642:924:flags=lanczos,setsar=1[st];[bg][st]overlay=139:0[o];[o]%s[v]" % (slow, FPS, ",".join(["format=yuv420p", band] + dt))
            else:
                lab = lambda x, txt: "drawtext=fontfile=%s:text='%s':expansion=none:fontsize=24:fontcolor=0x8fa2b3:x=%d:y=18" % (esc_path(font), txt, x)
                graph = (base +
                         "[1:v]%sfps=%d,scale=1229:691:flags=lanczos,crop=768:691:%d:0,setsar=1[ap];"
                         "[0:v]%sfps=%d,scale=1152:648:flags=lanczos,setsar=1[st];"
                         "[bg][ap]overlay=0:146[o1];[o1][st]overlay=768:168[o2];"
                         "[o2]%s[v]") % (slow, FPS, a.app_crop_x, slow, FPS,
                                         ",".join(["format=yuv420p", lab(16, "Real app page, same node"), lab(784, "Live measurements"), band] + dt))
        cmd += ["-filter_complex", graph, "-map", "[v]", "-t", "%.3f" % D, "-r", str(FPS),
                "-c:v", "libx264", "-preset", "veryfast", "-crf", "14", "-pix_fmt", "yuv420p", "-an", seg]
        run(cmd, cwd=work)
        print("compose: scene %-15s %-5s %6.2f s %s" % (sc["key"], sc["layout"], D, info), flush=True)

    # Join.
    cmd = [ff, "-y", "-hide_banner", "-loglevel", "error", "-threads", "4"]
    for i, sc in enumerate(scenes):
        cmd += ["-i", "seg_%02d_%s.mp4" % (i, sc["key"])]
    for sc in scenes:
        cmd += ["-i", str(sc["_wav"])]
    parts = ["[%d:v]fps=%d,settb=AVTB,setsar=1[n%d]" % (i, FPS, i) for i in range(n)]
    cur = "[n0]"
    for i in range(1, n):
        nxt = "[j%d]" % i
        if fade_after[i - 1]:
            parts.append("%s[n%d]xfade=transition=fade:duration=%.3f:offset=%.3f%s" % (cur, i, FADE, starts[i], nxt))
        else:
            parts.append("%s[n%d]concat=n=2:v=1:a=0%s" % (cur, i, nxt))
        cur = nxt
    parts.append("%sfade=t=in:st=0:d=0.5,fade=t=out:st=%.3f:d=0.8,format=yuv420p[vout]" % (cur, total - 0.8))
    labels = []
    for i in range(n):
        ms = int(round((starts[i] + leads[i]) * 1000))
        parts.append("[%d:a]aformat=sample_rates=48000:channel_layouts=stereo,adelay=%d|%d[a%d]" % (n + i, ms, ms, i))
        labels.append("[a%d]" % i)
    parts.append("%samix=inputs=%d:normalize=0:duration=longest,loudnorm=I=-16:TP=-1.5:LRA=11,aresample=48000,apad=whole_dur=%.3f,afade=t=in:st=0:d=0.3,afade=t=out:st=%.3f:d=0.8[aout]" % ("".join(labels), n, total, total - 0.8))
    cmd += ["-filter_complex", ";".join(parts), "-map", "[vout]", "-map", "[aout]", "-t", "%.3f" % total, "-r", str(FPS),
            "-c:v", "libx264", "-preset", a.preset, "-crf", a.crf, "-pix_fmt", "yuv420p",
            "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", str(out)]
    out.parent.mkdir(parents=True, exist_ok=True)
    run(cmd, cwd=work)
    # Scene start times, for checking frames.
    (work / "scenes.json").write_text(json.dumps([{"key": s["key"], "start": round(starts[i], 3), "narration_start": round(starts[i] + leads[i], 3), "length": round(lens[i], 3)} for i, s in enumerate(scenes)], indent=2) + "\n")
    print("compose: wrote %s (%.1f s)" % (out, total))


if __name__ == "__main__":
    main()
