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
    rows = []
    position = 0
    while position + BYTES_PER_STEP <= len(sound):
        result = frontend.process_samples(sound[position : position + BYTES_PER_STEP])
        position += result.samples_read * 2
        if result.features:
            rows.append(result.features)
    return np.array(rows, dtype=np.float32).reshape(-1, BANDS)
