"""Downloads single words that real people said, for join_words.py.

    python get_words.py words/

They come from the Multilingual Spoken Words Corpus (CC BY 4.0): one word per
file, cut out of sentences that volunteers read for Common Voice.
"""

import csv
import hashlib
import io
import os
import sys
import tarfile
import urllib.request
from multiprocessing import Pool
from pathlib import Path

import numpy as np
import soundfile
from scipy.signal import resample_poly

from features import RATE

CORPUS = "https://huggingface.co/datasets/MLCommons/ml_spoken_words/resolve/main/data"

# The archives go by alphabet. These hold the words below.
ARCHIVES = {
    "train": [12, 19, 22, 23, 28, 32, 33, 38, 44, 50, 62, 66],
    "dev": [1, 2, 3, 4, 5, 6, 8],
    "test": [1, 2, 3, 4, 5, 6, 8],
}

# Every clip of these words is kept: the name, and words that sound like it.
WANTED_WORDS = {
    "hey", "kevin", "devin", "calvin", "gavin", "seven", "heaven", "evan",
    "karen", "melvin", "kelvin", "eleven", "steven", "okay", "hay",
}

# Of the other words, one clip in this many: a mix of all kinds of words.
OTHER_WORDS_ONE_IN = 25

# This part of the speakers is only for the test.
TEST_SPEAKERS_PERCENT = 40

STEP = 160
QUIETER_THAN_WORD_DB = 28


def stable_number(text):
    """The same number for the same text, on every computer."""
    return int(hashlib.sha256(text.encode()).hexdigest(), 16)


def is_wanted(word, file_name):
    if word in WANTED_WORDS:
        return True
    return stable_number(file_name) % OTHER_WORDS_ONE_IN == 0


def read_speakers(directory):
    """Who said each clip to keep: file name to speaker."""
    archive = directory / "splits.tar.gz"
    urllib.request.urlretrieve(f"{CORPUS}/splits/en/splits.tar.gz", archive)
    speakers = {}
    with tarfile.open(archive) as files:
        for member in files:
            if not member.name.endswith(".csv"):
                continue
            lines = io.TextIOWrapper(files.extractfile(member), "utf-8")
            for row in csv.DictReader(lines):
                file_name = row["LINK"].replace("/", "_")
                if is_wanted(row["WORD"], file_name):
                    speakers[file_name] = row["SPEAKER"]
    archive.unlink()
    return speakers


def without_padding(samples):
    """Only the word: the files have silence before and after it."""
    steps = samples[: len(samples) // STEP * STEP].reshape(-1, STEP)
    loudness_db = 10 * np.log10(np.mean(steps**2, axis=1) + 1e-10)
    smooth_db = np.convolve(loudness_db, np.ones(3) / 3, mode="same")
    loud = np.flatnonzero(smooth_db > smooth_db.max() - QUIETER_THAN_WORD_DB)
    return samples[max(0, loud[0] - 1) * STEP : (loud[-1] + 2) * STEP]


def read_word(sound_bytes):
    """One word at 16 kHz, or None when the recording is no good."""
    samples, rate = soundfile.read(io.BytesIO(sound_bytes), dtype="float32")
    samples = without_padding(resample_poly(samples, 1, rate // RATE))
    seconds = len(samples) / RATE
    if seconds < 0.12 or seconds > 0.9 or np.abs(samples).max() < 0.01:
        return None
    return (samples / np.abs(samples).max() * 20000).astype(np.int16)


def save_archive(job):
    """Downloads one archive and keeps the clips that are wanted."""
    split, number, speakers, directory = job
    archive = directory / f"{split}_{number}.tar.gz"
    url = f"{CORPUS}/opus/en/{split}/audio/{number}.tar.gz"
    urllib.request.urlretrieve(url, archive)
    clips, words, clip_speakers = [], [], []
    with tarfile.open(archive) as files:
        for member in files:
            file_name = os.path.basename(member.name)
            if file_name not in speakers:
                continue
            clip = read_word(files.extractfile(member).read())
            if clip is not None:
                clips.append(clip)
                words.append(file_name.split("_common_voice")[0])
                clip_speakers.append(speakers[file_name])
    archive.unlink()
    is_test = [stable_number(name) % 100 < TEST_SPEAKERS_PERCENT for name in clip_speakers]
    np.savez(
        directory / f"{split}_{number}.npz",
        samples=np.concatenate(clips),
        lengths=np.array([len(clip) for clip in clips]),
        words=np.array(words),
        speakers=np.array(clip_speakers),
        is_test=np.array(is_test),
    )


def main():
    directory = Path(sys.argv[1])
    directory.mkdir(parents=True, exist_ok=True)
    speakers = read_speakers(directory)
    jobs = []
    for split, numbers in ARCHIVES.items():
        for number in numbers:
            jobs.append((split, number, speakers, directory))
    with Pool(4) as pool:
        pool.map(save_archive, jobs, chunksize=1)


if __name__ == "__main__":
    main()
