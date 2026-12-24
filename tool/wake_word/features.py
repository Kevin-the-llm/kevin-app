"""The sound features the wake word model reads: 40 numbers per 10 ms.

The app computes the same numbers in SoundFeatures.kt.
"""

import numpy as np
from pymicro_features import MicroFrontend

RATE = 16000
BANDS = 40
BYTES_PER_STEP = 320


def features_of(samples):
    """The features of 16-bit samples, one row per 10 ms."""
    frontend = MicroFrontend()
    sound = samples.astype("<i2").tobytes()
    # One big array: hours of sound as Python lists would fill the memory.
    rows = np.zeros((len(sound) // BYTES_PER_STEP, BANDS), dtype=np.float32)
    row_count = 0
    position = 0
    while position + BYTES_PER_STEP <= len(sound):
        result = frontend.process_samples(sound[position : position + BYTES_PER_STEP])
        position += result.samples_read * 2
        if result.features:
            rows[row_count] = result.features
            row_count += 1
    return rows[:row_count]
