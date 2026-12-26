"""Decodes the finished film and checks picture, sound and their timing. Writes proof/check.json and proof/frames.png."""
import json
import subprocess
import sys
from pathlib import Path

import av
import imageio_ffmpeg
import numpy as np

here = Path(__file__).parent
film, cues = here / "Twin-Launch.mp4", json.loads((here / "cues.json").read_text())
fps, seconds, total = cues["fps"], cues["seconds"], cues["fps"] * cues["seconds"]
samples = [0.7, 1.6, 2.4, 2.9, 4.7, 5.8, 6.6, 7.6, 8.25, 9.7, 10.6, 11.7, 12.95, 14.9, 17.3, 18.9, 20.6, 21.5, 22.6, 23.8, 24.7, 25.6, 26.8, 30]
results = []


def check(name, passed, value):
    results.append({"check": name, "passed": bool(passed), "value": value})
    print("PASS" if passed else "FAIL", name, value)


with av.open(str(film)) as source:
    video, audio = source.streams.video[0], source.streams.audio[0]
    codec = video.codec_context
    check("picture format", (codec.name, codec.width, codec.height, codec.pix_fmt, video.average_rate) == ("h264", 1920, 1080, "yuv420p", fps),
          f"{codec.name} {codec.width}x{codec.height} {codec.pix_fmt} {video.average_rate} fps")
    check("sound format", (audio.codec_context.name, audio.codec_context.rate, audio.codec_context.channels) == ("aac", 48000, 2), "stereo AAC 48 kHz")
    codec.thread_type = "AUTO"
    change, before, late = [0.0], None, 0.0
    for i, frame in enumerate(source.decode(video)):
        late = max(late, abs(float(frame.time) - i / fps))
        small = frame.reformat(width=192, height=108, format="rgb24").to_ndarray().astype(np.float32)
        if before is not None: change.append(float(np.abs(small - before).mean()))
        before = small
change = np.array(change)
check("frames", len(change) == total, len(change))
check("frame times", late < 0.002, f"largest error {late * 1000:.2f} ms")

still, longest, stop = 0, 0, 0
for i, value in enumerate(change[: int((cues["end"]["line"] + 0.8) * fps)]):
    still = still + 1 if value < 0.01 else 0
    if still > longest: longest, stop = still, i
check("no long stop in the picture", longest < fps * 1.1, f"longest {longest / fps:.2f} s, ends at {stop / fps:.2f} s")

with av.open(str(film)) as source:
    sound = np.concatenate([frame.to_ndarray() for frame in source.decode(audio=0)], axis=1)
check("sound length", abs(sound.shape[1] / 48000 - seconds) < 0.05, f"{sound.shape[1] / 48000:.2f} s")
check("sound does not clip", np.abs(sound).max() < 0.99, f"peak {np.abs(sound).max():.2f}")
check("sound is stereo", np.abs(sound[0] - sound[1]).mean() > 0.005, f"{np.abs(sound[0] - sound[1]).mean():.3f}")
level = lambda start, length: float(np.sqrt((sound[:, int(start * 48000): int((start + length) * 48000)] ** 2).mean()))
quiet = min(level(s / 2, 0.5) for s in range(int(cues["end"]["line"] * 2)))
check("no silent half second", quiet > 0.005, f"lowest {20 * np.log10(quiet):.0f} dB")


def first_new_tone(at):
    """When most new tones start near `at`. Loudness alone does not show the start of a soft note."""
    size, hop, back = 2048, 240, 6
    starts = np.arange(int((at - 0.2) * 48000), int((at + 0.2) * 48000), hop)
    tones = np.abs([np.fft.rfft(sound[:, i:i + size].mean(axis=0) * np.hanning(size))[:200] for i in starts])
    new = np.maximum(tones[back:] - tones[:-back], 0).sum(axis=1)
    middle = back + int(np.argmax(new)) - back / 2  # between the two windows that differ most
    return (starts[0] + middle * hop + size / 2) / 48000


# The film's hard hits: the picture changes most, and the sound starts, at the time in cues.json.
for name, at in [("split", cues["split"]["hit"]), ("terminal", cues["terminal"]["start"]), ("two halves", cues["apart"]["start"])]:
    first = int((at - 0.2) * fps)
    seen = (first + int(np.argmax(change[first: int((at + 0.2) * fps)] > 3 * change[first: int((at - 0.02) * fps)].mean() + 1))) / fps
    heard = first_new_tone(at)
    check(f"picture and sound together: {name}", abs(seen - at) <= 0.05 and abs(heard - at) <= 0.05, f"cue {at:.2f}, picture {seen:.3f}, sound {heard:.3f}")

ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()
(here / "proof").mkdir(exist_ok=True)
frames = "+".join(f"eq(n\\,{round(t * fps)})" for t in samples)
subprocess.run([ffmpeg, "-loglevel", "error", "-y", "-i", str(film), "-vf", f"select='{frames}',scale=480:-1,tile=6x4:padding=6", "-frames:v", "1", "-fps_mode", "passthrough", str(here / "proof/frames.png")], check=True)
(here / "proof/check.json").write_text(json.dumps(results, indent=2) + "\n")
sys.exit(0 if all(r["passed"] for r in results) else 1)
