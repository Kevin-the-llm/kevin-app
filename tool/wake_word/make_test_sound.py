"""Writes the sound and the expected features that SoundFeaturesTest.kt reads.

    python make_test_sound.py ../../android/app/src/test/resources
"""

import sys
from pathlib import Path

import numpy as np

from features import RATE, features_of


def make_test_sound():
    """One second of a rising tone that goes on and off, over quiet noise."""
    random = np.random.default_rng(0)
    seconds = np.arange(RATE) / RATE
    tone = 8000 * np.sin(2 * np.pi * (300 + 1500 * seconds) * seconds)
    is_on = np.sin(2 * np.pi * 4 * seconds) > 0
    noise = random.normal(0, 300, RATE)
    return (tone * is_on + noise).astype("<i2")


def main():
    resources = Path(sys.argv[1])
    sound = make_test_sound()
    sound.tofile(resources / "test_sound.pcm")
    features_of(sound).astype("<f4").tofile(resources / "test_sound_features.f32")


if __name__ == "__main__":
    main()
