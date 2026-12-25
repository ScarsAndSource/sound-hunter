"""Every sound in Sound Hunter, made from arithmetic.

    python tools/audio/synth.py            write all of assets/audio/*.ogg
    python tools/audio/synth.py clap bell  write only these
    python tools/audio/synth.py --check    measure what is on disk

Needs numpy, and ffmpeg on the PATH for encoding. Same seed, same files.
"""
import re
import subprocess
import sys
from pathlib import Path

import numpy as np

SR = 44100
OUT = Path(__file__).resolve().parents[2] / "assets" / "audio"
TAU = 2 * np.pi
SLOT = 1.25  # seconds per take, for sounds that hold several. Audio.luau counts on it
rng = np.random.default_rng(1)
loose = 0.0  # how far a repeated take may stray from the first one


# Building blocks -----------------------------------------------------------------------------------------------------

def blank(seconds):
    return np.zeros(int(seconds * SR))


def clock(seconds):
    return np.arange(int(seconds * SR)) / SR


def put(target, sound, at, gain=1.0):
    if loose:
        at, gain = at * (1 + loose * rng.uniform(-1.5, 1.5)), gain * (1 + loose * rng.uniform(-3, 3))
    i = int(at * SR)
    n = min(len(sound), len(target) - i)
    if n > 0:
        target[i:i + n] += sound[:n] * gain
    return target


def ad(seconds, attack, decay):
    """Attack in seconds, then an exponential fall to -60 dB over `decay` seconds."""
    t = clock(seconds)
    return np.minimum(1, t / max(attack, 1e-5)) * np.exp(-6.9 * np.maximum(0, t - attack) / decay)


def shape(x, curve):
    """Filter by multiplying the spectrum with curve(frequency). No phase shift, no ringing filter code to get wrong."""
    n = len(x)
    size = 2 ** int(np.ceil(np.log2(n * 2)))
    f = np.fft.rfftfreq(size, 1 / SR)
    return np.fft.irfft(np.fft.rfft(x, size) * curve(np.maximum(f, 1e-3)), size)[:n]


def band(low, high, order=4):
    return lambda f: 1 / np.sqrt((1 + (low / f) ** (2 * order)) * (1 + (f / high) ** (2 * order)))


def peaks(*items):
    """Resonances as (frequency, width, gain)."""
    return lambda f: sum(g / np.sqrt(1 + ((f - c) / (w / 2)) ** 2) for c, w, g in items)


def noise(seconds, low, high, order=4):
    x = shape(rng.standard_normal(int(seconds * SR)), band(low, high, order))
    return x / (np.std(x) + 1e-12)


def modes(seconds, partials, attack=0.0004):
    """A struck object: decaying sines given as (frequency, decay to -60 dB, gain)."""
    t = clock(seconds)
    out = np.zeros(len(t))
    for f, d, g in partials:
        if loose:  # another spot on the same floor: slightly different notes, differently damped
            f, d, g = f * (1 + loose * rng.uniform(-1, 1)), d * (1 + loose * rng.uniform(-2, 2)), g * (1 + loose * rng.uniform(-5, 5))
        if f < SR * 0.46:
            out += g * np.exp(-6.9 * t / d) * np.sin(TAU * f * t + rng.uniform(0, 0.6))
    return out * np.minimum(1, t / attack)


def sweep(seconds, f0, f1, rate):
    """A sine whose pitch falls from f0 to f1, the way a slack skin does after the blow."""
    t = clock(seconds)
    f = f1 + (f0 - f1) * np.exp(-t * rate)
    return np.sin(TAU * np.cumsum(f) / SR)


def room(x, size=0.35, wet=0.12, bright=3500, tail=None):
    """A few hard early slaps and a short dull tail. Close, not grand."""
    n = int((tail or size * 1.6) * SR)
    t = np.arange(n) / SR
    ir = rng.standard_normal(n) * np.exp(-6.9 * t / size)
    ir = shape(ir, band(160, bright, 1)) * 0.06
    for k, d in enumerate((0.0067, 0.0113, 0.0179, 0.0263, 0.0371)):
        if int(d * SR) < n:
            ir[int(d * SR)] += 0.7 / (k + 1) * (-1) ** k
    size_fft = 2 ** int(np.ceil(np.log2(len(x) + n)))
    y = np.fft.irfft(np.fft.rfft(x, size_fft) * np.fft.rfft(ir, size_fft), size_fft)[:len(x) + n]
    out = np.zeros(len(x) + n)
    out[:len(x)] = x
    return out + y * wet


def drive(x, amount):
    return np.tanh(x * amount) / np.tanh(amount)


def unit(x):
    return x / (np.max(np.abs(x)) + 1e-12)


def wander(n, speed, depth):
    """Slow random movement around 1."""
    k = max(4, int(n / SR * speed) + 3)
    return 1 + depth * np.interp(np.linspace(0, k - 1, n), np.arange(k), rng.uniform(-1, 1, k))


# Seamless loops are written as spectra: every partial and every bin of noise fits the loop a whole number of times.
def loop_noise(seconds, curve):
    n = int(seconds * SR)
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 1e-3)
    x = np.fft.irfft(curve(f) * np.exp(1j * rng.uniform(0, TAU, len(f))), n)
    return x / np.std(x)


def loop_sine(seconds, f, phase=0.0):
    return np.sin(TAU * np.round(f * seconds) / seconds * clock(seconds) + phase)


# Sounds --------------------------------------------------------------------------------------------------------------

def drone():
    """A building with nobody in it: mains, air in a duct, something large settling. Loops at 20 s."""
    s = 20
    x = np.zeros(s * SR)
    for f, g in ((38.9, 1), (39.15, 0.8), (58.3, 0.45), (77.7, 0.3), (82.45, 0.24), (116.7, 0.12), (123.5, 0.1)):
        swell = 0.65 + 0.35 * loop_sine(s, rng.integers(1, 4) / s, rng.uniform(0, TAU))
        x += g * swell * loop_sine(s, f, rng.uniform(0, TAU))
    air = loop_noise(s, lambda f: band(70, 420, 2)(f) * (1 + 5 * peaks((147, 9, 1), (233, 12, 0.7), (311, 14, 0.5))(f)))
    x += air * 0.34 * (0.7 + 0.3 * loop_sine(s, 2 / s, 1.0))
    hiss = loop_noise(s, band(1500, 5200, 1)) * 0.022
    x += hiss * (0.6 + 0.4 * loop_sine(s, 3 / s, 2.0))
    groan = np.zeros(s * SR)
    for at, f, g in ((5.2, 92, 0.6), (13.7, 71, 0.8)):
        t = clock(3.4)
        phase = TAU * np.cumsum(f * (1 + 0.13 * np.sin(TAU * 0.31 * t) + 0.02 * np.sin(TAU * 5.3 * t))) / SR
        body = (np.sin(phase) + 0.5 * np.sin(2.01 * phase) + 0.35 * np.sin(3.02 * phase)) * np.sin(np.pi * t / 3.4) ** 2
        put(groan, body, at, g)
    return x + groan * 0.5


def heartbeat():
    x = blank(0.62)
    put(x, sweep(0.28, 92, 41, 34) * ad(0.28, 0.006, 0.24), 0.004, 1.0)
    put(x, sweep(0.26, 78, 36, 30) * ad(0.26, 0.007, 0.2), 0.205, 0.72)
    put(x, noise(0.12, 60, 240) * ad(0.12, 0.004, 0.07), 0.0, 0.1)
    put(x, noise(0.1, 60, 260) * ad(0.1, 0.004, 0.06), 0.2, 0.08)
    # Blood in the ears, so a phone speaker has something to play
    put(x, noise(0.5, 180, 520, 2) * ad(0.5, 0.05, 0.4), 0.02, 0.05)
    return drive(x, 2.2)


def clap():
    x = blank(0.3)
    for at, g in ((0.0, 0.55), (0.0061, 0.7), (0.0127, 1.0), (0.0172, 0.6)):
        slap = shape(rng.standard_normal(int(0.09 * SR)), peaks((1180, 520, 1), (2150, 900, 0.7), (640, 260, 0.5), (4800, 3200, 0.22)))
        put(x, unit(slap) * ad(0.09, 0.0004, 0.055), at, g)
    put(x, modes(0.12, ((870, 0.045, 0.4), (1330, 0.035, 0.3))), 0.0125)
    return room(x, 0.42, 0.5, 5200)


def foot(weight=1.0, f=95):
    """The body behind the shoe. Every step has the same person in it."""
    return sweep(0.16, f * 1.5, f * 0.62, 45) * ad(0.16, 0.003, 0.11) * weight


def step_tile():
    x = blank(0.26)
    put(x, foot(0.75, 105), 0.0)
    put(x, modes(0.1, ((1240, 0.03, 0.55), (2310, 0.022, 0.5), (3870, 0.014, 0.35), (640, 0.04, 0.35))), 0.001)
    put(x, noise(0.05, 900, 7000, 2) * ad(0.05, 0.0005, 0.02), 0.0, 0.16)
    put(x, modes(0.07, ((1530, 0.02, 0.3), (2890, 0.014, 0.25))), 0.074, 0.7)
    put(x, noise(0.09, 1800, 6500, 2) * ad(0.09, 0.01, 0.06), 0.07, 0.06)
    return room(x, 0.3, 0.3, 4500)


def step_carpet():
    x = blank(0.3)
    put(x, foot(0.9, 82), 0.004)
    put(x, noise(0.13, 120, 900, 2) * ad(0.13, 0.012, 0.09), 0.0, 0.22)
    put(x, noise(0.12, 500, 2600, 1) * ad(0.12, 0.03, 0.08), 0.085, 0.07)
    return x


def step_metal():
    x = blank(1.0)
    put(x, foot(0.6, 88), 0.0)
    plate = [(f * rng.uniform(0.985, 1.015), d, g) for f, d, g in
             ((171, 0.75, 0.6), (263, 0.62, 0.5), (412, 0.55, 0.55), (598, 0.48, 0.42), (733, 0.42, 0.4), (1021, 0.36, 0.34),
              (1388, 0.3, 0.3), (1790, 0.24, 0.25), (2417, 0.19, 0.2), (3260, 0.14, 0.16), (4510, 0.09, 0.12), (6120, 0.05, 0.08))]
    put(x, modes(0.95, plate), 0.001, 0.62)
    put(x, modes(0.6, [(f * 1.035, d * 0.5, g) for f, d, g in plate]), 0.082, 0.24)
    # The grating is loose
    for i in range(7):
        put(x, modes(0.05, ((2950 + 180 * i, 0.02, 1), (5100, 0.012, 0.6))), 0.03 + 0.027 * i + rng.uniform(0, 0.012), 0.13 * 0.72 ** i)
    return room(x, 0.5, 0.25, 5000)


def shard(size):
    f = rng.uniform(1900, 5200) / size
    d = 0.022 + 0.09 * size * rng.uniform(0.4, 1)
    return modes(d * 1.4, ((f, d, 1), (f * rng.uniform(1.42, 1.6), d * 0.7, 0.6), (f * rng.uniform(2.2, 2.6), d * 0.45, 0.35)), 0.0001)


def step_glass():
    x = blank(0.62)
    put(x, foot(0.5, 98), 0.0)
    for _ in range(95):
        at = min(0.42, rng.gamma(1.6, 0.05))
        put(x, shard(rng.uniform(0.45, 1.3)), at, rng.uniform(0.05, 0.4) * np.exp(-at * 4))
    put(x, noise(0.3, 3200, 12000, 2) * ad(0.3, 0.002, 0.2) * np.abs(noise(0.3, 20, 120)), 0.0, 0.11)
    put(x, noise(0.04, 900, 4000) * ad(0.04, 0.0005, 0.02), 0.0, 0.25)
    return x


def bubble(f, seconds):
    t = clock(seconds)
    return np.sin(TAU * np.cumsum(f * (1 + 0.9 * (t / seconds) ** 2)) / SR) * np.sin(np.pi * np.minimum(1, t / seconds * 1.02)) * np.exp(-3 * t / seconds)


def step_water():
    x = blank(0.72)
    put(x, foot(0.5, 80), 0.0)
    put(x, noise(0.2, 300, 2400, 2) * ad(0.2, 0.006, 0.13), 0.0, 0.26)
    put(x, noise(0.42, 1700, 9000, 1) * ad(0.42, 0.035, 0.32) * (0.4 + np.abs(noise(0.42, 15, 80))), 0.02, 0.085)
    for _ in range(26):
        at = 0.03 + rng.gamma(2, 0.075)
        put(x, bubble(rng.uniform(380, 1700), rng.uniform(0.012, 0.045)), at, rng.uniform(0.08, 0.34) * np.exp(-at * 3))
    for at in (0.41, 0.5, 0.63):
        put(x, bubble(rng.uniform(900, 1500), 0.03), at, 0.13)
    return room(x, 0.4, 0.2, 5000)


def step_wood():
    x = blank(0.62)
    put(x, foot(0.7, 90), 0.0)
    put(x, modes(0.3, ((118, 0.2, 0.7), (203, 0.15, 0.6), (331, 0.11, 0.5), (547, 0.07, 0.4), (912, 0.045, 0.3), (1480, 0.025, 0.2))), 0.001, 0.7)
    put(x, modes(0.2, ((226, 0.1, 0.4), (610, 0.05, 0.3))), 0.088, 0.35)
    # The board sticks and slips against a nail
    t, at, slips = 0.0, 0.14, blank(0.4)
    while t < 0.3:
        put(slips, modes(0.03, ((760, 0.016, 1), (1240, 0.012, 0.8), (2100, 0.008, 0.4))), t, np.sin(np.pi * t / 0.3) * rng.uniform(0.6, 1))
        t += 1 / (88 + 95 * t / 0.3 + rng.uniform(-9, 9))
    put(x, slips, at, 0.16)
    return room(x, 0.32, 0.2, 3200)


def bottle():
    x = blank(1.7)
    put(x, noise(0.05, 900, 11000, 2) * ad(0.05, 0.0003, 0.025), 0.0, 0.5)
    put(x, modes(0.3, ((1130, 0.09, 0.7), (2470, 0.12, 0.8), (3910, 0.09, 0.6), (5620, 0.07, 0.45), (7800, 0.04, 0.3))), 0.0, 0.7)
    put(x, foot(0.5, 130), 0.0)
    put(x, noise(0.5, 2600, 13000, 2) * ad(0.5, 0.001, 0.26), 0.004, 0.16)
    for _ in range(120):
        at = 0.008 + rng.gamma(1.15, 0.12)
        put(x, shard(rng.uniform(0.5, 1.9)), at, rng.uniform(0.08, 0.5) * np.exp(-at * 2.6))
    for _ in range(5):  # The pieces that keep bouncing
        at, gap, g, s = rng.uniform(0.18, 0.5), rng.uniform(0.09, 0.15), rng.uniform(0.12, 0.26), rng.uniform(1.0, 1.8)
        while gap > 0.012 and at < 1.55:
            put(x, shard(s), at, g)
            at, gap, g = at + gap, gap * 0.68, g * 0.74
    return room(x, 0.7, 0.35, 7000)


def scream():
    """The Listener. A horn built to receive, used the other way round."""
    s = 2.3
    t = clock(s)
    n = len(t)
    rise = 0.55 + 0.75 * np.minimum(1, t / 0.19) ** 0.6 - 0.16 * np.maximum(0, t - 0.5) ** 1.3
    rough = 1 + 0.045 * noise(s, 18, 75) * np.minimum(1, t * 3) + 0.02 * np.sin(TAU * 6.1 * t)
    voice = np.zeros(n)
    for f, g in ((233, 1), (247, 0.9), (349, 0.75), (494, 0.6), (523, 0.4)):
        phase = np.cumsum(f * rise * rough * wander(n, 5, 0.03)) / SR
        voice += g * (2 * (phase % 1) - 1)
    # Two throats that cannot agree: their difference is what makes it hurt
    voice *= 0.62 + 0.38 * np.sin(TAU * np.cumsum(47 + 30 * t) / SR)
    voice += noise(s, 700, 6500, 1) * (0.55 + 0.4 * np.abs(noise(s, 9, 45)))
    early = shape(voice, peaks((640, 190, 1), (1170, 260, 1), (2320, 420, 0.9), (3350, 600, 0.6), (180, 200, 0.4)))
    late = shape(voice, peaks((430, 150, 1), (860, 210, 0.9), (1720, 360, 0.7), (2900, 520, 0.4), (120, 160, 0.6)))
    k = np.clip((t - 0.25) / 1.4, 0, 1)
    x = unit(early * (1 - k) + late * k) * np.minimum(1, t / 0.035) * np.exp(-np.maximum(0, t - 0.95) * 2.6)
    x = drive(x, 3.2)
    x = shape(x, lambda f: 1 / np.sqrt(1 + (f / 7600) ** 4))
    put(x, sweep(0.5, 120, 34, 9) * ad(0.5, 0.01, 0.45), 0, 0.5)
    return room(x, 0.9, 0.28, 3800, 1.1)


def bell():
    """An electric school bell with a tired motor."""
    x = blank(3.9)
    partials = ((1046, 1.1, 0.7), (2093, 0.9, 0.9), (2830, 0.75, 0.8), (3610, 0.6, 0.55), (5230, 0.4, 0.4), (6970, 0.28, 0.28), (8810, 0.18, 0.16), (524, 1.3, 0.22))
    at = 0.0
    while at < 2.35:
        hit = modes(0.8, [(f * rng.uniform(0.9992, 1.0008), d, g * rng.uniform(0.75, 1.1)) for f, d, g in partials], 0.0002)
        put(x, hit, at, 0.42 * rng.uniform(0.8, 1.05))
        put(x, noise(0.012, 1500, 7000, 2) * ad(0.012, 0.0003, 0.007), at, 0.16)
        at += (1 / 15.5) * (1 + 0.55 * max(0, at - 1.75)) * rng.uniform(0.95, 1.05)
    put(x, modes(1.4, partials), min(at, 2.45), 0.36)
    return room(x, 0.8, 0.2, 6000)


def piano():
    """Somebody has put an elbow on it."""
    x = blank(4.6)
    for i, f0 in enumerate((55.0, 58.27, 65.41, 73.42, 77.78, 155.56, 174.61, 185.0)):
        at = 0.008 * i + rng.uniform(0, 0.012)
        partials = []
        B = 0.00042 if f0 < 100 else 0.0007
        for k in range(1, 26):
            f = k * f0 * np.sqrt(1 + B * k * k)
            g = 0.9 / k ** 0.95 * abs(np.sin(np.pi * k * 0.121)) * 1.6
            d = 6.5 / (1 + 0.16 * k) * (75 / f0) ** 0.35
            for cents, share in ((-1.6, 0.5), (1.9, 0.5)):  # each note has strings that have drifted apart
                partials += [(f * 2 ** (cents / 1200), d, g * share * 0.45), (f * 2 ** (cents / 1200), d * 0.2, g * share)]
        put(x, modes(4.5, partials, 0.0022), at, 0.3 if f0 < 100 else 0.22)
    put(x, modes(0.35, ((74, 0.2, 1), (121, 0.17, 0.8), (188, 0.12, 0.6), (296, 0.09, 0.4))), 0.0, 0.55)
    put(x, noise(0.06, 400, 3200, 2) * ad(0.06, 0.001, 0.035), 0.0, 0.13)
    x *= np.minimum(1, (len(x) / SR - clock(4.6)) / 0.9)
    return room(x, 0.8, 0.18, 3500)


def cymbal():
    s = 3.6
    t = clock(s)
    x = np.zeros(len(t))
    # A bent disc has hundreds of modes. The energy climbs into the high ones a moment after the blow.
    for f in 290 * (13500 / 290) ** (np.sort(rng.uniform(0, 1, 300)) ** 0.78):
        late = 0.028 * (f / 3000) ** 0.6
        d = 3.4 / (1 + (f / 3300) ** 0.95) * rng.uniform(0.6, 1.25)
        x += np.sin(TAU * f * t + rng.uniform(0, TAU)) * np.exp(-6.9 * t / d) * (1 - np.exp(-t / late)) * rng.uniform(0.3, 1) * (f / 1000) ** -0.12
    x = unit(x)
    put(x, noise(0.03, 1500, 9000, 2) * ad(0.03, 0.0003, 0.015), 0, 0.12)
    # The stand goes over after it
    for at, g in ((0.44, 0.3), (0.58, 0.18), (0.655, 0.1)):
        put(x, modes(0.35, ((412, 0.2, 1), (977, 0.16, 0.8), (1710, 0.12, 0.6), (3090, 0.07, 0.4))), at, g * 0.6)
    x *= np.minimum(1, (s - t) / 0.5)
    return room(x, 0.6, 0.12, 7000)


def drum():
    x = blank(1.5)
    t = clock(1.4)
    for ratio, d, g in ((1, 1.0, 1), (1.593, 0.62, 0.6), (2.135, 0.45, 0.42), (2.295, 0.4, 0.34), (2.653, 0.3, 0.26), (2.917, 0.25, 0.22), (3.5, 0.18, 0.16), (4.06, 0.13, 0.12)):
        f = 63 * ratio * (1 + 0.22 * np.exp(-t * 26))
        put(x, np.sin(TAU * np.cumsum(f) / SR) * np.exp(-6.9 * t / d) * np.minimum(1, t / 0.0012), 0, g)
    put(x, noise(0.05, 700, 4200, 2) * ad(0.05, 0.0005, 0.025), 0, 0.2)
    put(x, modes(0.35, ((188, 0.16, 0.5), (377, 0.12, 0.35), (641, 0.08, 0.2))), 0.004, 0.5)
    # Snare wires on the drum next to it answer
    put(x, noise(0.9, 1600, 8000, 1) * ad(0.9, 0.03, 0.75) * (0.5 + 0.5 * np.abs(np.sin(TAU * 63 * clock(0.9)))), 0.012, 0.045)
    return room(drive(x, 1.6), 0.6, 0.22, 3000)


def hum():
    """A pickup, waiting. Loops at 4 s."""
    s = 4
    x = np.zeros(s * SR)
    for f, g in ((196, 1), (196.5, 0.8), (392.25, 0.35), (393, 0.3), (541, 0.24), (541.75, 0.2), (1061, 0.07), (1062.5, 0.06)):
        x += g * loop_sine(s, f, rng.uniform(0, TAU))
    x *= 0.75 + 0.25 * loop_sine(s, 0.5, -1.2)
    return x + loop_noise(s, peaks((196, 14, 1), (541, 18, 0.7), (1061, 24, 0.4))) * 0.16


def strike():
    x = blank(0.62)
    t = clock(0.17)
    air = noise(0.17, 500, 1500, 1) * (1 - t / 0.17) + noise(0.17, 1400, 5200, 1) * (t / 0.17)
    put(x, air * np.sin(np.pi * np.minimum(1, t / 0.165)) ** 2.4, 0.0, 0.2)
    put(x, sweep(0.3, 210, 46, 40) * ad(0.3, 0.0015, 0.24), 0.135, 1.1)
    put(x, noise(0.08, 250, 1500, 2) * ad(0.08, 0.0008, 0.05), 0.135, 0.5)
    put(x, noise(0.03, 1800, 8000, 2) * ad(0.03, 0.0003, 0.012), 0.135, 0.3)
    put(x, modes(0.2, ((330, 0.08, 0.6), (505, 0.06, 0.5), (880, 0.04, 0.3))), 0.136, 0.4)
    return room(drive(x, 1.9), 0.3, 0.2, 3800)


def elim():
    """Out. The blow, the floor, then your ears ringing in a room you are no longer in."""
    x = blank(2.4)
    put(x, sweep(0.7, 165, 30, 14) * ad(0.7, 0.002, 0.62), 0.0, 1.2)
    put(x, noise(0.12, 200, 1800, 2) * ad(0.12, 0.0008, 0.07), 0.0, 0.42)
    for at, g in ((0.006, 0.6), (0.021, 0.8), (0.033, 0.5)):
        put(x, modes(0.05, ((1450, 0.012, 1), (2700, 0.009, 0.8), (740, 0.016, 0.7))), at, g)
    put(x, foot(0.9, 74), 0.36)
    put(x, noise(0.16, 100, 800, 2) * ad(0.16, 0.01, 0.12), 0.36, 0.12)
    put(x, foot(0.5, 92), 0.49)
    t = clock(2.2)
    ring = (np.sin(TAU * 3140 * t) + 0.7 * np.sin(TAU * 3153 * t) + 0.3 * np.sin(TAU * 6290 * t)) * np.minimum(1, t / 0.25) * np.exp(-t * 2.3) * np.minimum(1, (2.2 - t) / 0.3)
    put(x, ring, 0.05, 0.11)
    return room(drive(x, 1.5), 0.7, 0.25, 2600)


def plate(n, m, seconds, gain=1.0, brightness=1.0):
    """The lobby's steel plate, tuned the way the website tunes it: pitch goes with n squared plus m squared."""
    f = 62 + 13.5 * (n * n + m * m)
    return modes(seconds * 1.1, [(f, seconds, 1), (f * 2.76, seconds * 0.5, 0.35 * brightness), (f * 5.4, seconds * 0.26, 0.2 * brightness), (f * 8.93, seconds * 0.13, 0.12 * brightness)]) * gain


def ui_tick():
    x = blank(0.05)
    put(x, modes(0.045, ((2150, 0.018, 1), (3870, 0.011, 0.6), (930, 0.02, 0.4))), 0.0)
    put(x, noise(0.006, 2500, 9000, 2) * ad(0.006, 0.0002, 0.004), 0.0, 0.12)
    return x


def ui_confirm():
    x = blank(0.55)
    put(x, plate(4, 5, 0.22, 0.8), 0.0)
    put(x, plate(5, 7, 0.4, 0.9), 0.075)
    return x


def bowed(f, seconds, attack, bright=1.0):
    t = clock(seconds)
    vib = f * (1 + 0.0035 * np.sin(TAU * 4.7 * t + rng.uniform(0, 6)) * np.minimum(1, t))
    phase = TAU * np.cumsum(vib) / SR
    x = sum(np.sin(k * phase * (1 + 0.0004 * k) + rng.uniform(0, 6)) * bright ** (k - 1) / k ** 1.15 for k in range(1, 9))
    x += noise(seconds, f * 0.98, f * 1.02, 6) * 0.12 + noise(seconds, 1800, 5200, 1) * 0.02
    return x * np.minimum(1, t / attack) ** 1.5


def sting_win():
    """You are the only one still making a sound."""
    x = blank(3.9)
    for at, f, g in ((0.0, 146.83, 0.8), (0.22, 220.0, 0.7), (0.44, 293.66, 0.62), (0.66, 440.0, 0.4), (0.66, 329.63, 0.34)):
        n = 3.5 - at
        put(x, bowed(f, n, 0.3, 0.75) * np.minimum(1, (n - clock(n)) / 1.6) ** 1.6, at, g * 0.4)
    for at, f in ((0.0, 293.66), (0.22, 440.0), (0.44, 587.33), (0.66, 880.0)):
        put(x, modes(2.4, ((f, 2.0, 1), (f * 2.76, 1.0, 0.3), (f * 5.4, 0.45, 0.14))), at, 0.34)
    put(x, foot(0.9, 60), 0.0)
    return room(x, 1.1, 0.3, 5000, 1.0)


def sting_lose():
    x = blank(3.3)
    s = 2.7
    t = clock(s)
    fall = 1 - 0.13 * (t / s) ** 1.7
    for f, g in ((110, 0.8), (116.54, 0.7), (164.81, 0.45), (233.08, 0.3)):
        phase = TAU * np.cumsum(f * fall * wander(len(t), 3, 0.006)) / SR
        x[:len(t)] += g * 0.35 * sum(np.sin(k * phase) / k ** 1.2 for k in range(1, 8)) * np.minimum(1, t / 0.05) * (1 - t / s) ** 1.2
    put(x, sweep(1.2, 95, 30, 5) * ad(1.2, 0.004, 1.0), 0.0, 0.9)
    put(x, modes(1.8, ((77.8, 1.6, 0.8), (155.0, 1.2, 0.5), (311, 0.8, 0.3), (330, 0.8, 0.25))), 0.0, 0.5)
    return room(drive(x, 1.2), 0.9, 0.25, 2600, 0.9)


def breath():
    """In through a horn, then out of it."""
    s = 2.9
    t = clock(s)
    grain = 0.75 + 0.25 * np.clip(noise(s, 14, 40), -2, 2)
    raw = rng.standard_normal(len(t))
    into = shape(raw, peaks((520, 170, 1), (1380, 260, 0.9), (2480, 420, 0.5), (3900, 900, 0.25)))
    out = shape(raw, peaks((310, 130, 1.2), (760, 210, 0.9), (1650, 380, 0.35), (2900, 700, 0.12)))
    into *= np.where(t < 1.15, np.sin(np.pi * np.clip(t / 1.15, 0, 1)) ** 1.3 * (0.5 + 0.5 * t / 1.15), 0)
    u = np.clip((t - 1.33) / 1.5, 0, 1)
    out *= np.sin(np.pi * u ** 0.6) ** 1.4
    rattle = np.zeros(len(t))
    at = 1.45
    while at < 2.45:
        put(rattle, modes(0.05, ((340, 0.03, 1), (810, 0.02, 0.6))), at, np.sin(np.pi * (at - 1.4) / 1.1) * rng.uniform(0.3, 1))
        at += rng.uniform(0.026, 0.05)
    x = (into / np.std(into) * 0.8 + out / np.std(out)) * grain
    return room(x * 0.25 + rattle * 0.1, 0.35, 0.25, 2600)


def snore():
    """Something with a very long throat, asleep in the boiler room."""
    s = 3.0
    x = blank(s)
    pulses = blank(s)
    at = 0.12
    while at < 1.35:
        p = (at - 0.12) / 1.23
        put(pulses, noise(0.035, 90, 1500, 1) * ad(0.035, 0.0015, 0.026), at, np.sin(np.pi * p) ** 0.8 * rng.uniform(0.55, 1.1))
        at += 1 / (24 + 17 * p + rng.uniform(-3, 3))
    x += shape(pulses, peaks((118, 70, 1.6), (265, 90, 1), (610, 160, 0.6), (1250, 300, 0.25)))
    t = clock(1.3)
    whistle = shape(rng.standard_normal(len(t)), peaks((180, 60, 1), (420, 90, 0.7), (905, 60, 0.35)))
    x = unit(x)
    put(x, whistle / np.std(whistle) * np.sin(np.pi * t / 1.3) ** 1.5, 1.62, 0.13)
    put(x, sweep(1.2, 64, 48, 1.5) * np.sin(np.pi * clock(1.2) / 1.2) ** 2, 0.14, 0.3)
    return room(drive(x, 1.7), 0.8, 0.35, 1800, 0.9)


def flare():
    """A can of compressed air and a trumpet. Subtle as a brick."""
    s = 2.1
    t = clock(s)
    pressure = np.minimum(1, t / 0.022) * (1 - 0.05 * t) * np.where(t > 1.75, np.exp(-(t - 1.75) * 22), 1)
    x = np.zeros(len(t))
    for f, g in ((415.3, 1), (523.25, 0.9), (622.25, 0.55)):
        pitch = f * (0.93 + 0.07 * np.minimum(1, t / 0.05)) * wander(len(t), 14, 0.004) * np.where(t > 1.75, 1 - (t - 1.75) * 0.5, 1)
        phase = np.cumsum(pitch) / SR
        x += g * np.tanh(5 * (np.sin(TAU * phase) + 0.35 * np.sin(2 * TAU * phase) - 0.25))
    x = shape(x, lambda f: peaks((980, 700, 1), (2300, 1300, 0.85), (3900, 2000, 0.45), (420, 300, 0.4))(f) / np.sqrt(1 + (f / 9000) ** 6))
    x = unit(x) * pressure + noise(s, 2500, 10000, 1) * 0.03 * pressure
    return room(x, 0.9, 0.35, 4500, 0.9)


def click():
    """The Listener, searching: a run of wet clicks thrown at the dark, and a throat for them to ring in."""
    x = blank(0.95)
    at, gap = 0.0, rng.uniform(0.088, 0.105)
    count = int(rng.integers(5, 8))
    for i in range(count):
        g = 0.55 + 0.45 * np.sin(np.pi * (i + 0.6) / count)
        put(x, noise(0.012, 1400, 7500, 2) * ad(0.012, 0.0002, 0.006), at, 0.34 * g)
        put(x, modes(0.09, ((1180 - 34 * i, 0.03, 0.8), (2060 - 50 * i, 0.02, 0.7), (430, 0.055, 0.7), (3300, 0.01, 0.35))), at, g)
        put(x, bubble(rng.uniform(520, 760), 0.02), at + 0.008, 0.26 * g)
        at += gap
        gap *= rng.uniform(0.76, 0.86)
    return room(x, 0.25, 0.3, 4200)


def listener_step():
    """Nine feet of something that weighs too little for how hard it lands."""
    x = blank(0.95)
    put(x, sweep(0.42, 88, 29, 20) * ad(0.42, 0.003, 0.36), 0.0, 1.0)
    put(x, noise(0.09, 90, 700, 2) * ad(0.09, 0.002, 0.06), 0.0, 0.3)
    for i in range(3):  # toes, one after another
        put(x, modes(0.05, ((720 + 160 * i, 0.02, 1), (1650 + 210 * i, 0.012, 0.6))), 0.012 + 0.017 * i, 0.2)
    drag = noise(0.34, 500, 2600, 1) * np.sin(np.pi * clock(0.34) / 0.34) ** 1.6 * (0.55 + 0.45 * np.abs(noise(0.34, 25, 70)))
    put(x, drag, 0.2, 0.05)
    return room(drive(x, 1.6), 0.45, 0.25, 2600)


def drag():
    """Long nails along a row of lockers. Every door has an edge."""
    s = 1.75
    t = clock(s)
    x = blank(s)
    scrape = shape(rng.standard_normal(len(t)), peaks((2350, 260, 1), (3480, 420, 0.8), (5200, 900, 0.35), (980, 160, 0.4)))
    scrape /= np.std(scrape)
    grip = 0.45 + 0.55 * np.abs(noise(s, 30, 110)) / 2
    put(x, scrape * grip * np.sin(np.pi * np.clip(t / s, 0, 1)) ** 0.8, 0, 0.09)
    at = rng.uniform(0.08, 0.16)
    while at < s - 0.35:
        for finger in range(4):
            put(x, modes(0.3, ((236, 0.2, 0.7), (415, 0.16, 0.6), (873, 0.1, 0.45), (1490, 0.06, 0.4), (2950, 0.02, 0.4))), at + finger * rng.uniform(0.014, 0.024), 0.3 * rng.uniform(0.5, 1))
        at += rng.uniform(0.33, 0.4)
    return room(x, 0.7, 0.3, 4200)


def turn():
    """It tilts its head. Dry leather, and something under it that is not quite bone."""
    x = blank(0.85)
    at, i = 0.0, 0
    while at < 0.6:
        p = at / 0.6
        put(x, modes(0.03, ((410 + 260 * p, 0.018, 1), (1130 + 300 * p, 0.01, 0.6), (2400, 0.005, 0.3))), at, (0.3 + 0.7 * np.sin(np.pi * p)) * rng.uniform(0.4, 1))
        at += 1 / (34 + 60 * np.sin(np.pi * p) + rng.uniform(-8, 8))
    for at in (0.21, 0.52):
        put(x, modes(0.06, ((640, 0.03, 1), (1720, 0.016, 0.8), (3300, 0.008, 0.5))), at, 1.3)
    return room(x, 0.25, 0.2, 3800)


def pipe():
    """Water hammer, a few rooms away."""
    x = blank(2.6)
    at = 0.0
    for i in range(int(rng.integers(3, 6))):
        g = 0.8 ** i * rng.uniform(0.7, 1)
        put(x, modes(1.1, ((143, 0.9, 0.8), (287, 0.75, 0.7), (431, 0.5, 0.6), (862, 0.32, 0.4), (1297, 0.2, 0.25), (2110, 0.1, 0.15))), at, g)
        put(x, foot(0.6, 70), at, g)
        at += rng.uniform(0.2, 0.42)
    return room(x, 1.4, 0.45, 1900)


def settle():
    """Four hundred tonnes of brick getting comfortable."""
    s = 2.9
    x = blank(s)
    t = clock(2.4)
    f = 61 * (1 + 0.16 * np.sin(TAU * 0.37 * t + 0.6)) * wander(len(t), 6, 0.05)
    phase = TAU * np.cumsum(f) / SR
    groan = sum(np.sin(k * phase + rng.uniform(0, 6)) / k ** 0.8 for k in range(1, 9))
    groan = shape(groan * (0.6 + 0.4 * np.abs(noise(2.4, 9, 30))), peaks((122, 60, 1), (305, 90, 0.8), (610, 150, 0.4)))
    put(x, unit(groan) * np.sin(np.pi * t / 2.4) ** 2, 0.12, 0.6)
    for at, g in ((0.05, 0.5), (0.9, 0.3), (1.02, 0.45), (2.1, 0.25)):
        put(x, modes(0.18, ((196, 0.12, 1), (447, 0.07, 0.7), (1020, 0.03, 0.4))), at, g)
    # Dust and a little plaster
    for _ in range(16):
        put(x, noise(0.012, 1500, 6000, 1) * ad(0.012, 0.0005, 0.007), rng.uniform(0.9, 2.5), rng.uniform(0.01, 0.05))
    return room(x, 1.6, 0.5, 1700)


def far_door():
    """A door closes. Nobody you know did that."""
    x = blank(2.3)
    t = clock(0.8)
    creak = np.zeros(len(t))
    at = 0.0
    while at < 0.72:
        p = at / 0.72
        put(creak, modes(0.03, ((520 + 240 * p, 0.02, 1), (1090 + 420 * p, 0.012, 0.6))), at, np.sin(np.pi * p) * rng.uniform(0.5, 1))
        at += 1 / (52 + 70 * p + rng.uniform(-6, 6))
    put(x, creak, 0, 0.22)
    put(x, sweep(0.5, 118, 44, 22) * ad(0.5, 0.002, 0.42), 0.98, 1.0)
    put(x, modes(0.4, ((97, 0.3, 0.8), (181, 0.2, 0.6), (342, 0.12, 0.4), (690, 0.06, 0.25))), 0.98, 0.7)
    put(x, modes(0.09, ((1420, 0.03, 0.7), (2780, 0.02, 0.5))), 1.06, 0.2)
    return room(x, 1.5, 0.5, 2100)


def locker():
    """A thin steel door finds its frame, and then finds it again."""
    x = blank(1.5)
    partials = ((128, 0.5, 0.7), (214, 0.42, 0.7), (391, 0.34, 0.6), (655, 0.26, 0.5), (1040, 0.18, 0.4), (1730, 0.12, 0.3), (2900, 0.07, 0.2), (4700, 0.04, 0.12))
    for at, g in ((0.0, 1.0), (0.085, 0.42), (0.15, 0.24), (0.2, 0.12)):
        put(x, modes(0.8, [(f * rng.uniform(0.99, 1.01), d, a) for f, d, a in partials]), at, g)
        put(x, noise(0.02, 800, 6000, 2) * ad(0.02, 0.0003, 0.01), at, 0.2 * g)
    put(x, foot(0.8, 96), 0.0)
    return room(drive(x, 1.4), 0.7, 0.3, 4800)


def drip():
    x = blank(0.7)
    put(x, bubble(rng.uniform(980, 1240), 0.034), 0.0, 1.0)
    put(x, bubble(rng.uniform(1500, 2100), 0.018), 0.05, 0.4)
    put(x, noise(0.01, 2500, 9000, 1) * ad(0.01, 0.0003, 0.005), 0.0, 0.05)
    return room(x, 0.9, 0.5, 5200, 0.6)


def cloth():
    """Your own sleeve. You never noticed it before tonight."""
    s = 0.34
    t = clock(s)
    x = noise(s, 1100, 6800, 1) * (np.sin(np.pi * t / s) ** 1.5) * (0.35 + 0.65 * np.abs(noise(s, 12, 55)))
    return x * 0.3 + noise(s, 260, 900, 1) * np.sin(np.pi * t / s) ** 2 * 0.1


def scuff():
    """A shoe that had not planned on stopping."""
    x = blank(0.6)
    t = clock(0.2)
    f = rng.uniform(1050, 1250) * (1 + 0.24 * t / 0.2) * wander(len(t), 40, 0.02)
    phase = TAU * np.cumsum(f) / SR
    put(x, (np.sin(phase) + 0.5 * np.sin(2 * phase) + 0.25 * np.sin(3 * phase)) * np.sin(np.pi * t / 0.2) ** 0.7 * (0.6 + 0.4 * np.abs(noise(0.2, 50, 160))), 0.02, 0.16)
    put(x, noise(0.24, 600, 5200, 1) * ad(0.24, 0.02, 0.2), 0.0, 0.2)
    put(x, foot(0.7, 92), 0.17)
    return room(x, 0.3, 0.2, 4200)


def pant():
    """You, after running. In fast, out slow, mouth open and trying not to."""
    s = 1.15
    t = clock(s)
    raw = rng.standard_normal(len(t))
    cut = rng.uniform(0.36, 0.42)
    into = shape(raw, peaks((760, 300, 0.7), (1750, 420, 1), (3100, 800, 0.7), (5600, 1800, 0.25)))
    out = shape(raw, peaks((480, 260, 1), (1220, 380, 0.9), (2450, 600, 0.45)))
    a = np.where(t < cut, np.sin(np.pi * np.clip(t / cut, 0, 1)) ** 1.2, 0)
    u = np.clip((t - cut - 0.07) / (s - cut - 0.09), 0, 1)
    b = np.sin(np.pi * u ** 0.55) ** 1.5
    shake = 1 + 0.16 * np.sin(TAU * rng.uniform(8, 10) * t)
    return (into / np.std(into) * a * 0.7 + out / np.std(out) * b) * shake * 0.3


def loom():
    """It has found you, and bends down. In through the horn, a long way, and something settles in its chest."""
    s = 3.1
    t = clock(s)
    raw = rng.standard_normal(len(t))
    k = np.clip(t / 1.9, 0, 1)
    low, high = shape(raw, peaks((330, 90, 1), (760, 130, 0.8), (1480, 260, 0.5))), shape(raw, peaks((620, 120, 1), (1420, 200, 0.9), (2700, 420, 0.5)))
    into = (low / np.std(low) * (1 - k) + high / np.std(high) * k) * np.where(t < 1.95, np.sin(np.pi * np.clip(t / 1.95, 0, 1) ** 1.7) ** 0.8, 0)
    f = 47 * wander(len(t), 5, 0.05)
    phase = TAU * np.cumsum(f) / SR
    growl = sum(np.sin(n * phase + rng.uniform(0, 6)) / n ** 0.7 for n in range(1, 14)) * (0.6 + 0.4 * np.abs(noise(s, 14, 40)))
    growl = shape(growl, peaks((96, 60, 1.2), (240, 90, 1), (560, 160, 0.6))) * np.sin(np.pi * np.clip(t / s, 0, 1)) ** 1.2
    x = into * 0.2 + unit(growl) * 0.75
    for at in (2.05, 2.2, 2.31):
        put(x, modes(0.12, ((410, 0.05, 1), (1130, 0.03, 0.7), (2300, 0.015, 0.4))), at, 0.4)
    return room(drive(x, 1.5), 0.4, 0.25, 3000)


def tune():
    """One note, hummed by somebody with a horn where his mouth was. The game plays seven of these at different speeds."""
    s = 0.95
    t = clock(s)
    f = 146.8 * wander(len(t), 5, 0.006) * (1 + 0.007 * np.sin(TAU * 5.1 * t) * np.clip((t - 0.2) / 0.3, 0, 1)) * (1 - 0.03 * np.exp(-t * 26))
    phase = TAU * np.cumsum(f) / SR
    x = sum(np.sin(k * phase + rng.uniform(0, 6)) / k ** 1.25 for k in range(1, 12))
    x = shape(x, peaks((150, 90, 1), (455, 110, 0.9), (930, 160, 0.5), (1650, 240, 0.25)))
    air = shape(rng.standard_normal(len(t)), peaks((455, 90, 1), (930, 140, 0.8), (2300, 500, 0.3)))
    swell = np.sin(np.pi * np.clip(t / s, 0, 1) ** 0.7) ** 0.8
    return room((unit(x) + air / np.std(air) * 0.07) * swell, 1.1, 0.4, 2200, 0.7)


def answer():
    """You clapped. So does it. The hands are too large, and they are not quite together."""
    x = blank(1.6)
    for at, g in ((0.0, 1.0), (0.021, 0.6)):
        put(x, noise(0.16, 180, 1700, 2) * ad(0.16, 0.0008, 0.12), at, g)
        put(x, modes(0.3, ((168, 0.16, 1), (322, 0.1, 0.8), (610, 0.05, 0.5), (1240, 0.02, 0.3))), at, 0.8 * g)
    put(x, sweep(0.35, 120, 52, 20) * ad(0.35, 0.001, 0.28), 0.0, 0.7)
    return room(drive(x, 1.5), 1.7, 0.5, 2300)


def stand():
    """Lightning, and it was there. Low strings with nobody playing them, there at once and a long time leaving."""
    s = 3.2
    t = clock(s)
    x = blank(s)
    for f, g in ((41.2, 1.0), (43.6, 0.8), (82.9, 0.5), (87.3, 0.4), (174.0, 0.16), (184.5, 0.14)):
        phase = TAU * np.cumsum(f * wander(len(t), 3, 0.004)) / SR
        x += g * sum(np.sin(k * phase + rng.uniform(0, 6)) / k ** 1.1 for k in range(1, 7))
    x *= np.minimum(1, t / 0.03) * np.exp(-t * 1.5) * (0.8 + 0.2 * np.sin(TAU * 6.3 * t))
    put(x, sweep(0.6, 74, 31, 9) * ad(0.6, 0.002, 0.55), 0.0, 4.0)
    return room(shape(x, band(28, 1500, 1)), 1.4, 0.3, 1500)


def above():
    """Nails shift their grip on plaster. Then it breathes out, and you feel it on the top of your head."""
    s = 2.7
    x = blank(s)
    for at in np.sort(rng.uniform(0.0, 0.5, 9)):
        put(x, noise(0.05, 900, 5200, 1) * ad(0.05, 0.002, 0.04), at, rng.uniform(0.1, 0.35))
        put(x, modes(0.05, ((520, 0.03, 1), (1380, 0.015, 0.6))), at, rng.uniform(0.1, 0.4))
    t = clock(1.9)
    raw = rng.standard_normal(len(t))
    out = shape(raw, peaks((280, 80, 1), (690, 130, 0.8), (1350, 240, 0.5)))
    rattle = 0.7 + 0.3 * np.sign(np.sin(TAU * np.cumsum(23 * wander(len(t), 6, 0.2)) / SR))
    put(x, out / np.std(out) * np.sin(np.pi * (t / 1.9) ** 0.5) ** 1.4 * shape(rattle, lambda f: 1 / np.sqrt(1 + (f / 140) ** 4)), 0.6, 0.34)
    return room(x, 0.9, 0.35, 3200)


def rain():
    """Six seconds of it, all at once, on a roof the size of a school."""
    s = 7.5
    t = clock(s)
    swell = np.minimum(1, t / 0.9) ** 1.5 * np.minimum(1, (s - t) / 2.6) ** 1.4
    x = noise(s, 700, 9000, 1) * 0.2 * (0.8 + 0.2 * wander(len(t), 2, 1)) + noise(s, 180, 700, 1) * 0.13
    for _ in range(900):
        at = rng.uniform(0, s - 0.1)
        put(x, modes(0.04, ((rng.uniform(500, 2600), 0.02, 1), (rng.uniform(2600, 6000), 0.01, 0.4))), at, rng.uniform(0.05, 0.4))
    return x * swell


def thunder():
    s = 5.5
    t = clock(s)
    x = noise(s, 28, 220, 1) * (np.exp(-t * 0.95) * (0.55 + 0.45 * np.abs(noise(s, 2, 9))))
    put(x, noise(0.7, 90, 2600, 1) * ad(0.7, 0.02, 0.6) * (0.4 + np.abs(noise(0.7, 18, 60))), 0.05, 0.7)
    return room(drive(x * 0.6, 1.6) * np.minimum(1, (s - t) / 1.5), 1.6, 0.35, 1400)


def hinge():
    """A door, pushed by somebody who would rather it did not do this."""
    s = 1.0
    x = blank(s)
    at = 0.0
    while at < 0.85:
        p = at / 0.85
        put(x, modes(0.035, ((430 + 330 * p, 0.022, 1), (980 + 520 * p, 0.014, 0.7), (2150 + 400 * p, 0.007, 0.4))), at, np.sin(np.pi * p) ** 0.7 * rng.uniform(0.45, 1))
        at += 1 / (38 + 86 * np.sin(np.pi * p) + rng.uniform(-7, 7))
    return room(x, 0.4, 0.25, 4200)


def chain():
    """A lamp on its flex, moving when nothing else is."""
    x = blank(1.1)
    for at, g in ((0.0, 1), (0.34, 0.6), (0.66, 0.35)):
        for i in range(3):
            f = rng.uniform(1700, 2600)
            put(x, modes(0.14, ((f, 0.08, 1), (f * 1.71, 0.05, 0.6), (f * 2.6, 0.03, 0.3), (240, 0.06, 0.4))), at + 0.03 * i, g * rng.uniform(0.3, 0.8))
    return room(x, 0.5, 0.3, 5200)


SOUNDS = {f.__name__: f for f in (drone, heartbeat, clap, step_tile, step_carpet, step_metal, step_glass, step_water, step_wood, bottle, scream,
                                  bell, piano, cymbal, drum, hum, strike, elim, ui_tick, ui_confirm, sting_win, sting_lose, breath, snore, flare,
                                  click, listener_step, drag, turn, pipe, settle, far_door, locker, drip, cloth, scuff, pant, loom, rain, thunder, hinge, chain,
                                  tune, answer, stand, above)}
LOOPS = {"drone", "hum"}
# Nothing gives a recording away like hearing it twice. These files hold several takes, one every SLOT seconds.
TAKES = {"step_tile": 4, "step_carpet": 4, "step_metal": 4, "step_glass": 4, "step_water": 4, "step_wood": 4,
         "listener_step": 4, "click": 4, "hinge": 3, "drip": 3, "cloth": 4, "scuff": 3, "pant": 4}
# Loudness target per sound, where -14 would be wrong: interface ticks should not compete with a scream.
TARGET = {"ui_tick": -20.0, "ui_confirm": -17.0, "step_carpet": -17.0, "hum": -17.0, "drone": -16.0, "breath": -16.0,
          "cloth": -24.0, "pant": -19.0, "turn": -17.0, "drip": -17.0, "scuff": -16.0, "settle": -16.0, "pipe": -16.0, "far_door": -16.0,
          "rain": -18.0, "hinge": -20.0, "chain": -22.0, "tune": -17.0, "above": -15.0}
CEILING = 10 ** (-1.8 / 20)  # headroom for what the encoder adds


# Levels --------------------------------------------------------------------------------------------------------------

def k_weight(f):
    """BS.1770 weighting as a magnitude curve: low cut at 38 Hz and a 4 dB shelf above 1.7 kHz."""
    s = 1j * f
    shelf = np.abs((s * s * 1.58489 + s * 1681.97 * 1.2587 / 0.7072 + 1681.97 ** 2) / (s * s + s * 1681.97 / 0.7072 + 1681.97 ** 2))
    cut = np.abs(s * s / (s * s + s * 38.135 / 0.5003 + 38.135 ** 2))
    return shelf * cut


def loudness(x):
    """Loudest 400 ms, or the whole thing if shorter. Short sounds have no meaningful integrated value."""
    y = shape(np.concatenate([x, np.zeros(400)]), k_weight) ** 2
    n = min(len(y), int(0.4 * SR))
    c = np.concatenate([[0], np.cumsum(y)])
    return -0.691 + 10 * np.log10(np.max(c[n:] - c[:-n]) / n + 1e-12)


def true_peak(x):
    n = len(x)
    return np.max(np.abs(np.fft.irfft(np.fft.rfft(x), n * 4) * 4))


def limit(x, ceiling, loop=False):
    """Look-ahead limiter: 3 ms to duck, 60 ms to recover."""
    over = np.maximum(1, np.abs(x) / ceiling)
    n = int(0.003 * SR)
    pad = np.pad(over, n, mode="wrap" if loop else "edge")
    hold = np.max(np.lib.stride_tricks.sliding_window_view(pad, 2 * n + 1), axis=1)
    kernel = np.hanning(2 * n + 1)
    soft = np.convolve(np.pad(hold, n, mode="wrap" if loop else "edge"), kernel / kernel.sum(), "valid")
    return x / np.maximum(soft, 1)


def master(name, x):
    loop = name in LOOPS
    if not loop:
        x = shape(x, lambda f: 1 / np.sqrt(1 + (24 / f) ** 4))
        loud = np.nonzero(np.abs(x) > np.max(np.abs(x)) * 0.0012)[0]
        x = x[:min(len(x), loud[-1] + int(0.02 * SR))]
        rise, fall = int(0.0007 * SR), min(int(0.03 * SR), len(x) // 4)
        x[:rise] *= np.linspace(0, 1, rise)
        x[-fall:] *= np.cos(np.linspace(0, np.pi / 2, fall)) ** 2
    goal = TARGET.get(name, -14.0)
    x = x * 10 ** ((goal - loudness(x)) / 20)
    # At most 7 dB of limiting. A clap that is all transient stays a clap and lands a little quieter instead.
    most = CEILING * 10 ** (7 / 20)
    x = x * min(1, most / np.max(np.abs(x)))
    x = limit(x, CEILING, loop)
    return x * min(1, CEILING / true_peak(x))


def encode(name, x):
    OUT.mkdir(parents=True, exist_ok=True)
    data = (np.clip(x, -1, 1) * 32767 + rng.uniform(-0.5, 0.5, len(x))).round().astype("<i2").tobytes()
    if name not in LOOPS and name not in TAKES:  # takes bring their own
        # Vorbis smears a hard attack backwards. Give it 5 ms of silence to smear into, so the file still starts at zero.
        data = bytes(2 * int(0.005 * SR)) + data[:-4] + bytes(4)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(SR), "-ac", "1", "-i", "-", "-map_metadata", "-1", "-c:a", "libvorbis", "-q:a", "6",
                    "-serial_offset", "1", "-fflags", "+bitexact", "-flags:a", "+bitexact", str(OUT / f"{name}.ogg")], input=data, check=True)


def takes(name):
    """Every take of one sound, end to end, each starting 5 ms into its slot."""
    global rng, loose
    seed, slot, lead = sum(ord(c) * (i + 7) for i, c in enumerate(name)), int(SLOT * SR), int(0.005 * SR)
    out = np.zeros(slot * TAKES[name])
    for k in range(TAKES[name]):
        rng, loose = np.random.default_rng(seed + 1000 * k), 0.05 if k else 0.0
        x = master(name, SOUNDS[name]())
        assert len(x) + lead < slot - int(0.02 * SR), f"{name}, take {k + 1}, is {len(x) / SR:.2f} s and does not fit its slot"
        out[k * slot + lead:k * slot + lead + len(x)] = x
    loose = 0.0
    return out


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "1", "-ar", str(SR), "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").astype(float)


def check(names):
    bad = 0
    print(f"{'sound':<13}{'s':>6}{'loud':>8}{'LUFS-I':>8}{'dBTP':>7}{'start':>9}{'end':>9}  notes")
    for name in names:
        path = OUT / f"{name}.ogg"
        x = decode(path)
        report = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af", "ebur128=peak=true", "-f", "null", "-"], capture_output=True, text=True).stderr
        lufs = re.findall(r"I:\s+(-?[\d.]+|-inf|nan) LUFS", report)[-1]
        peak = float(re.findall(r"Peak:\s+(-?[\d.]+) dBFS", report)[-1])
        notes = []
        if peak > -1:
            notes.append("PEAK")
        if name in LOOPS:
            step = abs(x[0] - x[-1])
            usual = np.percentile(np.abs(np.diff(x)), 99.5)
            notes.append(f"seam {step:.4f} against {usual:.4f} usual" + (" CLICK" if step > usual * 1.5 else ""))
        elif max(abs(x[0]), abs(x[-1])) > 0.004:
            notes.append("ENDS")
        if len(x) / SR > 8 and name != "drone":
            notes.append("LONG")
        bad += any(n.isupper() or "CLICK" in n for n in notes)
        print(f"{name:<13}{len(x) / SR:6.2f}{loudness(x):8.1f}{lufs:>8}{peak:7.1f}{x[0]:9.4f}{x[-1]:9.4f}  {', '.join(notes)}")
    return bad


def main():
    names = [a for a in sys.argv[1:] if not a.startswith("-")] or list(SOUNDS)
    unknown = [n for n in names if n not in SOUNDS]
    if unknown:
        sys.exit("unknown: " + ", ".join(unknown))
    if "--check" not in sys.argv:
        for name in names:
            global rng
            rng = np.random.default_rng(sum(ord(c) * (i + 7) for i, c in enumerate(name)))
            encode(name, takes(name) if name in TAKES else master(name, SOUNDS[name]()))
    sys.exit(1 if check(names) else 0)


if __name__ == "__main__":
    main()
