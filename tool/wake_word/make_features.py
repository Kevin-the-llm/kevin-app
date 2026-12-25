"""Turns all sound into features, ready for train.py and measure.py.

    python make_features.py speech/ recordings/ features/

recordings/ holds the Parquet files that README.md lists.
"""

import io
import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
import pyarrow.parquet as parquet
import soundfile

from features import RATE, features_of
from mix import in_a_room, with_another_microphone, with_another_voice

SAMPLES_PER_ROW = 160

# How many rooms each spoken clip is put in.
ROOMS_PER_CLIP = {"train": 2, "test": 1}

# Words are this much louder than the background, in dB.
NOISE_RANGE_DB = {"train": (-3, 30), "test": (5, 25)}

# Songs are long: a minute of each gives more different music.
MOST_SECONDS_PER_RECORDING = 60

# Enough from one file, and it keeps the memory in check.
MOST_SAMPLES_PER_FILE = 6 * 3600 * RATE


def read_recordings(parquet_file):
    """All recordings of one Parquet file, one after the other."""
    pieces = []
    sample_count = 0
    for batch in parquet.ParquetFile(parquet_file).iter_batches(8, columns=["audio"]):
        for audio in batch.column(0).to_pylist():
            with soundfile.SoundFile(io.BytesIO(audio["bytes"])) as recording:
                if recording.samplerate != RATE:
                    raise ValueError(f"{parquet_file} is not at {RATE} Hz")
                samples = recording.read(
                    MOST_SECONDS_PER_RECORDING * RATE, dtype="int16", always_2d=True
                )
            pieces.append(samples[:, 0].copy())
            sample_count += len(samples)
        if sample_count >= MOST_SAMPLES_PER_FILE:
            break
    return np.concatenate(pieces)


def save_recording_features(job):
    """Features of one Parquet file, and a part of its sound for mixing."""
    parquet_file, output_directory = job
    samples = read_recordings(parquet_file)
    rows = features_of(samples).astype(np.float16)
    np.save(output_directory / f"{parquet_file.stem}.npy", rows)
    twenty_minutes = 20 * 60 * RATE
    np.save(output_directory / f"{parquet_file.stem}_sound.npy", samples[:twenty_minutes])


def load_noises(output_directory, split):
    """Sound to mix behind the words. The test uses other recordings."""
    names = {
        "train": ["ami_train_*", "libri_train_*", "fma_0*"],
        "test": ["ami_test_*", "fma_test_*"],
        "talking": ["libri_train_*"],
    }
    noises = []
    for name in names[split]:
        for sound_file in sorted(output_directory.glob(f"{name}_sound.npy")):
            noises.append(np.load(sound_file, mmap_mode="r"))
    return noises


def training_sound(clip, noises, talking, random):
    """The clip as another person might say it, in another room."""
    if random.random() < 0.7:
        clip = with_another_voice(clip, random)
    clip = with_another_microphone(clip, random)
    return in_a_room(clip, noises, random, NOISE_RANGE_DB["train"], talking)


def save_speech_features(job):
    """Features of one file of spoken clips, and the row where words end."""
    speech_file, output_directory = job
    split = "train" if "_train_" in speech_file.name else "test"
    noises = load_noises(output_directory, split)
    talking = load_noises(output_directory, "talking")
    random = np.random.default_rng(list(speech_file.stem.encode()))
    speech = np.load(speech_file)
    clips = np.split(speech["samples"], np.cumsum(speech["lengths"])[:-1])
    features, row_counts, end_rows = [], [], []
    for clip in clips:
        for _ in range(ROOMS_PER_CLIP[split]):
            if split == "train":
                sound, end = training_sound(clip, noises, talking, random)
            else:
                sound, end = in_a_room(clip, noises, random, NOISE_RANGE_DB[split])
            rows = features_of(sound).astype(np.float16)
            features.append(rows)
            row_counts.append(len(rows))
            end_rows.append(min(end // SAMPLES_PER_ROW, len(rows)))
    np.savez(
        output_directory / f"{speech_file.stem}.npz",
        features=np.concatenate(features),
        row_counts=np.array(row_counts),
        end_rows=np.array(end_rows),
    )


def main():
    speech_directory, recording_directory = Path(sys.argv[1]), Path(sys.argv[2])
    output_directory = Path(sys.argv[3])
    output_directory.mkdir(parents=True, exist_ok=True)
    # Two at a time: each needs up to 4 GB of memory.
    with Pool(2) as pool:
        recordings = sorted(recording_directory.glob("*.parquet"))
        jobs = [(recording, output_directory) for recording in recordings]
        pool.map(save_recording_features, jobs, chunksize=1)
    with Pool(4) as pool:
        speech_files = sorted(speech_directory.glob("*.npz"))
        jobs = [(speech_file, output_directory) for speech_file in speech_files]
        pool.map(save_speech_features, jobs, chunksize=1)


if __name__ == "__main__":
    main()
