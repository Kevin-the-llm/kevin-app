"""Puts clean spoken clips into a room: echo, distance, volume and noise. For
the training it also changes the voice, the microphone and what is said around
the words."""

import numpy as np
from scipy.signal import fftconvolve, resample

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


def with_another_voice(clip, random):
    """The words faster and higher, like a child, or slower and lower."""
    speed = 2 ** random.uniform(-0.4, 0.45)
    return resample(clip.astype(np.float32), int(len(clip) / speed))


def with_another_microphone(samples, random):
    """Some pitches louder and some quieter, as each microphone and each
    distance does."""
    spectrum = np.fft.rfft(samples)
    hz = np.fft.rfftfreq(len(samples), 1 / RATE)
    known_hz = [0, 150, 400, 1000, 2500, 5000, 8000]
    louder_db = np.interp(hz, known_hz, random.normal(0, 5, len(known_hz)))
    changed = np.fft.irfft(spectrum * 10 ** (louder_db / 20), len(samples))
    return changed.astype(np.float32)


def loudness(samples):
    return np.sqrt(np.mean(samples.astype(np.float64) ** 2)) + 1e-9


def background(noises, length, random):
    """A random piece of real room sound or music."""
    noise = noises[random.integers(len(noises))]
    start = random.integers(0, len(noise) - length)
    return noise[start : start + length].astype(np.float32)


def add_talking(sound, words_start, words_end, talking, random):
    """Puts speech before and after the words, as in "Hey Kevin, what time is
    it?" or in the middle of a conversation."""
    pause = int(random.uniform(0.05, 0.4) * RATE)
    level = loudness(sound[words_start:words_end])
    if random.random() < 0.3 and words_start > pause:
        speech = background(talking, words_start - pause, random)
        speech *= level / loudness(speech)
        sound[: words_start - pause] += speech
    if random.random() < 0.5 and words_end + pause < len(sound):
        speech = background(talking, len(sound) - words_end - pause, random)
        speech *= level / loudness(speech)
        sound[words_end + pause :] += speech


def in_a_room(clip, noises, random, noise_range_db, talking=None):
    """The clip with background sound around it.

    Returns the samples, and where the words end. noise_range_db is how much
    louder than the background the words are, lowest and highest. talking is
    speech to put next to the words.
    """
    before = int(SECONDS_BEFORE * RATE)
    after = int(SECONDS_AFTER * RATE)
    words = clip.astype(np.float32)
    if random.random() < 0.8:
        words = fftconvolve(words, room_echo(random))[: len(clip) + after]

    sound = np.zeros(before + len(clip) + after, dtype=np.float32)
    sound[before : before + len(words)] = words
    if talking:
        add_talking(sound, before, before + len(clip), talking, random)
    noise = background(noises, len(sound), random)
    louder_db = random.uniform(*noise_range_db)
    noise *= loudness(clip) / loudness(noise) / 10 ** (louder_db / 20)

    volume = 10 ** (random.uniform(-30, 0) / 20)
    mixed = (sound + noise) * volume
    return np.clip(mixed, -32768, 32767).astype(np.int16), before + len(clip)
