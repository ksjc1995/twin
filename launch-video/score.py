"""Makes the soft music and the quiet sound effects, in stereo, from cues.json. No samples. Writes work/score.wav."""
import json
from pathlib import Path

import numpy as np
from scipy.io.wavfile import write
from scipy.signal import butter, fftconvolve, sosfilt

here = Path(__file__).parent
cues = json.loads((here / "cues.json").read_text())
RATE, BEAT, PEAK = 48000, cues["beat"], 0.5
ECHO, ECHO_SECONDS = 0.28, 0.9  # how loud and how long the room is
SIZE = int(cues["seconds"] * RATE)
rng = np.random.default_rng(11)
dry, room = np.zeros((SIZE, 2)), np.zeros((SIZE, 2))


def clock(seconds): return np.arange(int(seconds * RATE)) / RATE
def pitch(note): return 440 * 2 ** ((note - 69) / 12)
def fall(x, seconds): return np.exp(-x * 5 / seconds)
def swell(x, seconds): return 0.5 - 0.5 * np.cos(np.pi * np.clip(x / seconds, 0, 1))
def band(x, kind, hz): return sosfilt(butter(2, hz, kind, fs=RATE, output="sos"), x)
def noise(x): return rng.standard_normal(len(x))


def place(sound, at, gain, pan=0.0, send=0.3):
    """`pan` goes from -1 (left) to 1 (right). `send` is the part that goes to the room."""
    first = int(round(at * RATE))
    last = min(first + len(sound), SIZE)
    if last <= first: return
    angle = (pan + 1) * np.pi / 4
    both = sound[: last - first, None] * gain * np.array([np.cos(angle), np.sin(angle)])
    dry[first:last] += both
    room[first:last] += send * both


# Instruments
def piano(at, note, gain=0.12, pan=0.0, seconds=1.9):
    """A piano with felt on the strings: few high tones, a soft start."""
    x, hz = clock(seconds), pitch(note)
    tone = sum(level * np.sin(2 * np.pi * hz * k * (1 + 0.0004 * k * k) * x + k) * fall(x, seconds / k ** 0.7)
               for k, level in [(1, 1), (2, 0.34), (3, 0.13), (4, 0.05), (5, 0.02)])
    felt = band(noise(x), "low", 700) * fall(x, 0.05) * 0.25
    place((tone + felt) * swell(x, 0.012) * swell(seconds - x, 0.3), at, gain, pan, 0.5)

def twin(at, note, gain=0.12, apart=0.14):
    """Twin's sound: one note on the left, then a higher one on the right as its answer."""
    piano(at, note, gain, -0.6, 2.2)
    piano(at + apart, note + 7, gain * 0.8, 0.6, 2.2)

def warm(start, end, notes, gain=0.03):
    """A slow chord that comes and goes; each chord flows into the next one."""
    lead, tail = 0.5, 0.7
    x = clock(end - start + tail)
    shape = swell(x, lead) * swell(end - start + tail - x, tail)
    for i, note in enumerate(notes):
        for side in (-1, 1):
            phase = 2 * np.pi * pitch(note) * (1 + side * 0.0022) * x + rng.uniform(0, 6)
            tone = np.sin(phase) + 0.22 * np.sin(2 * phase) + 0.1 * np.sin(3 * phase)
            place(tone * shape * (1 + 0.12 * np.sin(2 * np.pi * 0.23 * x + i + side)), start, gain, side * 0.7, 0.45)

def low(at, note, seconds, gain=0.07):
    """The low note of a chord. It gets weaker, so that it does not become a hum; its octave lets small speakers play it."""
    x, hz = clock(seconds), pitch(note)
    tone = np.sin(2 * np.pi * hz * x) + 0.4 * np.sin(4 * np.pi * hz * x)
    place(tone * swell(x, 0.05) * swell(seconds - x, 0.35) * (0.25 + 0.75 * fall(x, 3)), at, gain, 0, 0.05)

def heart(at, gain=0.1):
    """A low, round pulse in place of a drum."""
    x = clock(0.4)
    place(np.sin(2 * np.pi * (46 * x - 1.2 * np.exp(-x * 30))) * swell(x, 0.012) * fall(x, 0.36), at, gain, 0, 0.05)

def brush(at, gain=0.012, pan=0.3):
    x = clock(0.16)
    place(band(noise(x), "band", [3500, 8000]) * swell(x, 0.03) * fall(x, 0.15), at, gain, pan, 0.25)

def air(start, end, gain=0.05, pan=(0.0, 0.0)):
    """A breath that is loudest near its end. `pan` goes from the first to the second value."""
    p = np.linspace(0, 1, int((end - start) * RATE), endpoint=False)
    sound = band(noise(p), "band", [300, 1500]) * swell(p, 0.75) * swell(1 - p, 0.25)
    angle = (np.linspace(*pan, len(p)) + 1) * np.pi / 4
    first = int(start * RATE)
    both = sound[: SIZE - first, None] * gain * np.stack([np.cos(angle), np.sin(angle)], 1)[: SIZE - first]
    dry[first:first + len(both)] += both
    room[first:first + len(both)] += 0.5 * both

def tap(at, gain=0.05, pan=0.2, hz=620):
    """Mouse and keyboard: one round, short tap."""
    x = clock(0.07)
    place((np.sin(2 * np.pi * hz * x) * fall(x, 0.05) + band(noise(x), "low", 2200) * fall(x, 0.02) * 0.5) * swell(x, 0.002), at, gain, pan, 0.2)


# Harmony in F: the time each chord starts, its low note and its notes, as MIDI numbers
F, Dm, Bb, C, Am = (41, [57, 60, 64, 67]), (38, [57, 60, 64, 65]), (34, [57, 60, 62, 65]), (36, [55, 60, 62, 64]), (33, [55, 60, 64, 67])
chords = [(0, Dm), (5, Bb), (7, F), (10, Dm), (12, Bb), (14, C), (16, Dm), (18, Bb), (20, Am), (22, Dm), (24, Bb), (26, C), (28, F)]
ends = [start for start, _ in chords[1:]] + [31.2]
def chord(t): return [notes for start, notes in chords if start <= t + 1e-6][-1]

for (start, (bottom, notes)), end in zip(chords, ends):
    if start == 0: end = cues["split"]["start"]  # the music stops before the split
    warm(start, end, notes, 0.016 if start == 0 else 0.026)
    if start: low(start, bottom, end - start + 0.2)

def walk(start, end, gain=0.055, pulse=True):
    """The piano walks through the chord, a little uneven, as a player does."""
    for i in range(int(round((end - start) / (BEAT / 2)))):
        at, half = start + i * BEAT / 2, int(round((start + i * BEAT / 2) / (BEAT / 2)))
        note = chord(at)[1][[0, 2, 1, 3, 2, 1, 3, 2][half % 8]] + 12
        piano(at + rng.uniform(0, 0.012), note, gain * [1, 0.5, 0.7, 0.45][half % 4] * rng.uniform(0.85, 1.1), 0.35 * np.sin(half * 1.3), 1.2)
        if pulse and half % 4 == 0: heart(at)
        if pulse and half % 2 == 1: brush(at)

# 1. One note for one app; then two notes in turn, faster and faster
problem, split = cues["problem"], cues["split"]
piano(problem["app"], 62, 0.13); piano(problem["login"], 62, 0.13)
for i, at in enumerate(problem["swaps"]):
    tap(at, 0.045); piano(at, 60 if i % 2 == 0 else 65, 0.085, 0.4 * (-1) ** i, 1.2)
# 2. A breath, then the split
air(split["start"] + 0.2, split["hit"] + 0.05, 0.07, (-0.5, 0.5))
for note, pan in [(46, 0), (62, -0.5), (69, 0.5)]: piano(split["hit"], note, 0.12, pan, 3)
heart(split["hit"], 0.2)
walk(split["hit"] + BEAT, split["gather"], 0.045, False)
air(split["gather"], split["logo"] + 0.05, 0.045, (0.5, -0.3))
twin(split["logo"], 72, 0.13); heart(split["logo"], 0.14)
# 3. The menu bar
mb = cues["menuBar"]
air(mb["start"], mb["land"] + 0.1, 0.045, (-0.2, 0.6))
walk(mb["land"], cues["keys"]["start"])
for at in [mb["openList"], mb["plus"], mb["pick"], mb["makeCopy"], mb["listAgain"] + 0.08, mb["openCopy"]]: tap(at)
twin(mb["newRows"], 72, 0.11, 0.1)
for later, note, pan in [(0, 65, -0.6), (0.2, 72, 0.6)]: piano(mb["windows"] + later, note, 0.1, pan)
# 4. The keys: each one has its own note
air(cues["keys"]["start"] - 0.1, cues["keys"]["start"] + 0.5, 0.04, (0.6, -0.4))
walk(cues["keys"]["start"], cues["terminal"]["start"], 0.035)
for at, digit in cues["keys"]["presses"]:
    tap(at, 0.06, -0.3, 420); piano(at, {1: 69, 2: 72, 3: 74, 4: 77}[digit], 0.1, 0.4 if digit % 2 else -0.4, 1.8)
# 5. The terminal: only chords and taps at first
terminal = cues["terminal"]
for note, pan in [(45, 0), (60, -0.5), (67, 0.5)]: piano(terminal["start"], note, 0.12, pan, 3)
heart(terminal["start"], 0.14)
for i in range(6): tap(terminal["type"] + i * 0.085, 0.04, -0.4 + i * 0.12, 480)
twin(terminal["twin"], 64, 0.13); heart(terminal["twin"], 0.14)
for i, at in enumerate([time for time, _ in terminal["rolls"]] + [terminal["any"]]):
    tap(at, 0.04, 0.2, 480); twin(at, [64, 65, 67, 69][i], 0.09, 0.08)
air(23.3, 24.04, 0.05)
# 6. Two halves
apart, end = cues["apart"], cues["end"]
for note, pan in [(46, 0), (62, -0.6), (69, 0.6)]: piano(apart["start"], note, 0.12, pan, 3)
walk(apart["start"], apart["gather"], 0.05)
twin(apart["login"], 69, 0.09); twin(apart["data"], 71 - 7, 0.09)
for i in range(9): tap(apart["login"] + 0.15 + i * 0.05, 0.018, -0.5 if i % 2 else 0.5, 520)
tap(apart["data"] - 0.25)
air(apart["gather"] - 0.1, end["start"] + 0.04, 0.07, (-0.5, 0.5))
# 7. The icon
for note, pan in [(41, 0), (60, -0.4), (64, 0.4)]: piano(end["start"], note, 0.12, pan, 4)
heart(end["start"], 0.2)
twin(end["name"], 72, 0.12, 0.18); twin(end["line"], 69, 0.08, 0.25); piano(end["line"] + 1, 77, 0.06, 0.2, 3)

# The room: a short, quiet echo with other noise on each side
x, played = clock(ECHO_SECONDS), (dry ** 2).sum()
echoes = np.zeros_like(dry)
for side in range(2):
    answer = band(noise(x), "band", [180, 2600]) * fall(x, ECHO_SECONDS) * swell(x, 0.01)
    echoes[:, side] = ECHO * fftconvolve(room[:, side], answer / np.sqrt((answer ** 2).sum()))[:SIZE]
print(f"echo: {10 * np.log10((echoes ** 2).sum() / played):.0f} dB against the music")
dry += echoes
mixed = np.stack([band(band(dry[:, side], "high", 30), "low", 7000) for side in range(2)], 1)
mixed *= PEAK / np.abs(mixed).max()
fade = swell((SIZE - np.arange(SIZE)) / RATE, 1.8)[:, None]
(here / "work").mkdir(exist_ok=True)
write(here / "work" / "score.wav", RATE, (mixed * fade * 32767).astype(np.int16))
