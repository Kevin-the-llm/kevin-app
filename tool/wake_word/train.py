"""Trains the "Hey Kevin" model and writes it for the app.

    python train.py features/ hey_kevin.tflite
"""

import sys
from pathlib import Path

import keras
import numpy as np
import tensorflow as tf
from keras import layers

from features import BANDS
from windows import WINDOW_ROWS, Clips, windows_ending_at

BATCH = 256
FIRST_STEPS = 8000
HARD_STEPS = 5000
HARD_ROUNDS = 2

# The app may look at any moment up to this long after the words.
MOST_ROWS_AFTER_WORDS = 25


def make_model():
    """A small network of about 160,000 numbers."""
    window = keras.Input((WINDOW_ROWS, BANDS))
    x = layers.Rescaling(1 / 26)(window)
    x = layers.Conv1D(128, 5, strides=2, use_bias=False)(x)
    x = layers.BatchNormalization()(x)
    x = layers.ReLU()(x)
    for stride in (1, 2, 1, 1):
        y = layers.SeparableConv1D(
            128, 9, strides=stride, padding="same", use_bias=False
        )(x)
        y = layers.BatchNormalization()(y)
        if stride == 1:
            y = layers.Add()([x, y])
        x = layers.ReLU()(y)
    x = layers.Conv1D(32, 1, activation="relu")(x)
    x = layers.Flatten()(x)
    x = layers.Dropout(0.3)(x)
    x = layers.Dense(16, activation="relu")(x)
    return keras.Model(window, layers.Dense(1, activation="sigmoid")(x))


class TrainingData:
    """Hands out batches: a quarter wake words, a quarter words that sound
    like it, and half real speech and music."""

    def __init__(self, directory):
        self.random = np.random.default_rng(0)
        self.wake = Clips(sorted(directory.glob("wake_train_*.npz")))
        self.near = Clips(sorted(directory.glob("near_train_*.npz")))
        recordings = []
        for pattern in ("ami_train_??.npy", "libri_train_????.npy", "fma_0?.npy"):
            for file in sorted(directory.glob(pattern)):
                recordings.append(np.load(file))
        self.recordings = np.concatenate(recordings)
        # Rows of the recordings that a first model took for the wake word.
        self.hard_ends = None

    def recording_windows(self, count):
        ends = self.random.integers(WINDOW_ROWS, len(self.recordings), count)
        if self.hard_ends is not None:
            hard_count = count // 2
            ends[:hard_count] = self.random.choice(self.hard_ends, hard_count)
        return windows_ending_at(self.recordings, ends)

    def clip_windows(self, clips, count, earliest):
        clip_numbers = self.random.integers(0, len(clips.starts), count)
        after = self.random.integers(earliest, MOST_ROWS_AFTER_WORDS, count)
        return clips.windows(clip_numbers, after)

    def batches(self):
        quarter = BATCH // 4
        answers = np.zeros((BATCH, 1), dtype=np.float32)
        answers[:quarter] = 1
        while True:
            wake = self.clip_windows(self.wake, quarter, earliest=0)
            near = self.clip_windows(self.near, quarter, earliest=-20)
            other = self.recording_windows(2 * quarter)
            yield np.concatenate([wake, near, other]), answers

    def find_hard_windows(self, model):
        """Remembers the recording windows the model is most wrong about."""
        ends = np.arange(WINDOW_ROWS, len(self.recordings), 10)
        answers = []
        for start in range(0, len(ends), 8192):
            windows = windows_ending_at(self.recordings, ends[start : start + 8192])
            answers.append(model.predict_on_batch(windows)[:, 0])
        most_wrong = np.argsort(np.concatenate(answers))[-20000:]
        self.hard_ends = ends[most_wrong]


def train(model, data, steps, learning_rate):
    schedule = keras.optimizers.schedules.CosineDecay(learning_rate, steps)
    model.compile(keras.optimizers.Adam(schedule), "binary_crossentropy")
    shapes = (
        tf.TensorSpec((BATCH, WINDOW_ROWS, BANDS), tf.float32),
        tf.TensorSpec((BATCH, 1), tf.float32),
    )
    batches = tf.data.Dataset.from_generator(data.batches, output_signature=shapes)
    model.fit(batches.prefetch(4), steps_per_epoch=1000, epochs=steps // 1000, verbose=2)


def main():
    feature_directory, model_file = Path(sys.argv[1]), Path(sys.argv[2])
    keras.utils.set_random_seed(0)
    data = TrainingData(feature_directory)
    model = make_model()
    model.summary()
    train(model, data, FIRST_STEPS, learning_rate=1e-3)
    for _ in range(HARD_ROUNDS):
        data.find_hard_windows(model)
        train(model, data, HARD_STEPS, learning_rate=5e-4)

    # One window at a time, like the app.
    one_window = keras.Input((WINDOW_ROWS, BANDS), batch_size=1)
    app_model = keras.Model(one_window, model(one_window))
    converter = tf.lite.TFLiteConverter.from_keras_model(app_model)
    model_file.write_bytes(converter.convert())
    model.save(model_file.with_suffix(".keras"))


if __name__ == "__main__":
    main()
