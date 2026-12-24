"""Puts clean spoken clips into a room: echo, distance, volume and noise."""

import numpy as np
from scipy.signal import fftconvolve

from features import RATE

# Sound before the words, so the noise filter settles as it does in the app.
SECONDS_BEFORE = 1.5
SECONDS_AFTER = 0.5


def room_echo(random):
    """A made-up room: the direct sound, then echoes that fade away."""
    fade_seconds = random.uniform(0.1, 0.7)
    length = int(fade_seconds * RATE)
    seconds = np.arange(length) / RATE
    echo = random.normal(0, 1, length) * np.exp(-6.9 * seconds / fade_seconds)
    echo *= random.uniform(0.02, 0.25)
    echo[0] = 1.0
    return echo


def loudness(samples):
    return np.sqrt(np.mean(samples.astype(np.float64) ** 2)) + 1e-9


def background(noises, length, random):
    """A random piece of real room sound or music."""
    noise = noises[random.integers(len(noises))]
    start = random.integers(0, len(noise) - length)
    return noise[start : start + length].astype(np.float32)


def in_a_room(clip, noises, random, noise_range_db):
    """The clip with background sound around it.

    Returns the samples, and where the words end. noise_range_db is how much
    louder than the background the words are, lowest and highest.
    """
    before = int(SECONDS_BEFORE * RATE)
    after = int(SECONDS_AFTER * RATE)
    words = clip.astype(np.float32)
    if random.random() < 0.8:
        words = fftconvolve(words, room_echo(random))[: len(clip) + after]

    sound = np.zeros(before + len(clip) + after, dtype=np.float32)
    sound[before : before + len(words)] = words
    noise = background(noises, len(sound), random)
    louder_db = random.uniform(*noise_range_db)
    noise *= loudness(clip) / loudness(noise) / 10 ** (louder_db / 20)

    volume = 10 ** (random.uniform(-30, 0) / 20)
    mixed = (sound + noise) * volume
    return np.clip(mixed, -32768, 32767).astype(np.int16), before + len(clip)
