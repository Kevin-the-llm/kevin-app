"""Joins the words of real people into "Hey Kevin", and into words that sound
like it.

    python join_words.py words/ speech/

Nobody has published recordings of "Hey Kevin", but hundreds of people said
"hey" and "Kevin". A model that only heard synthetic voices misses most people.
"""

import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

from features import RATE

CLIP_COUNT = {"train": 12000, "test": 1500}
SHARE_COUNT = 10

SOUND_ALIKES = [
    "devin", "calvin", "gavin", "seven", "heaven", "evan", "karen", "melvin",
    "kelvin", "eleven", "steven",
]


class Words:
    """The words of one split: "train", or speakers kept for the "test"."""

    def __init__(self, directory, split):
        self.clips_by_word = defaultdict(list)
        for file in sorted(directory.glob("*.npz")):
            data = np.load(file)
            clips = np.split(data["samples"], np.cumsum(data["lengths"])[:-1])
            for clip, word, is_test in zip(clips, data["words"], data["is_test"]):
                if is_test == (split == "test"):
                    self.clips_by_word[str(word)].append(clip.astype(np.float32))
        self.all_words = sorted(self.clips_by_word)

    def pick(self, word, random):
        clips = self.clips_by_word[word]
        return clips[random.integers(len(clips))]

    def pick_any(self, random):
        """Any word but the name."""
        word = "kevin"
        while word == "kevin":
            word = self.all_words[random.integers(len(self.all_words))]
        return self.pick(word, random)

    def pick_sound_alike(self, random):
        known = [word for word in SOUND_ALIKES if word in self.clips_by_word]
        return self.pick(known[random.integers(len(known))], random)


def join(first, second, random):
    """Two words, one right after the other, about as loud as each other."""
    first_loudness = np.sqrt(np.mean(first**2))
    second_loudness = np.sqrt(np.mean(second**2))
    louder_db = random.uniform(-3, 3)
    second = second * first_loudness / second_loudness * 10 ** (louder_db / 20)
    # Below zero the words overlap a little, as in fast speech.
    gap = int(random.uniform(-0.03, 0.08) * RATE)
    joined = np.zeros(len(first) + gap + len(second), dtype=np.float32)
    joined[: len(first)] += first
    joined[len(first) + gap :] += second
    return (joined / np.abs(joined).max() * 20000).astype(np.int16)


def wake_clip(words, random):
    return join(words.pick("hey", random), words.pick("kevin", random), random)


def near_clip(words, random):
    """Joined in the same way, so the model cannot learn the joint."""
    kind = random.choice(["sound-alike", "hey any", "any kevin", "any any", "kevin"])
    if kind == "sound-alike":
        return join(words.pick("hey", random), words.pick_sound_alike(random), random)
    if kind == "hey any":
        return join(words.pick("hey", random), words.pick_any(random), random)
    if kind == "any kevin":
        first = "hey"
        while first == "hey":
            first = words.all_words[random.integers(len(words.all_words))]
        return join(words.pick(first, random), words.pick("kevin", random), random)
    if kind == "any any":
        return join(words.pick_any(random), words.pick_any(random), random)
    return words.pick("kevin", random).astype(np.int16)


def main():
    word_directory, output_directory = Path(sys.argv[1]), Path(sys.argv[2])
    output_directory.mkdir(parents=True, exist_ok=True)
    for split, clip_count in CLIP_COUNT.items():
        words = Words(word_directory, split)
        for name, make_clip in (("wake", wake_clip), ("near", near_clip)):
            for share in range(SHARE_COUNT):
                file_name = f"{name}_{split}_real_{share}"
                random = np.random.default_rng(list(file_name.encode()))
                clips = []
                for _ in range(clip_count // SHARE_COUNT):
                    clips.append(make_clip(words, random))
                np.savez(
                    output_directory / f"{file_name}.npz",
                    samples=np.concatenate(clips),
                    lengths=np.array([len(clip) for clip in clips]),
                )


if __name__ == "__main__":
    main()
