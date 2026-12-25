"""Speaks "Hey Kevin" with a voice generator the training never uses.

    python make_check_speech.py kokoro/ speech/

The words run together as in real speech, unlike those of join_words.py, and
the voices are not the ones the model learned from.
"""

import json
import sys
from pathlib import Path

import numpy as np
import onnxruntime
from scipy.signal import resample_poly

from make_speech import without_silence

STYLE_SIZE = 256
SPEEDS = [0.85, 1.1, 1.35]

# How the words sound, in the letters the voices read.
WAKE_SOUNDS = ["hˈA kˈɛvən!", "hˈA, kˈɛvən.", "hˈA kˈɛvɪn?"]
NEAR_SOUNDS = [
    "hˈA dˈɛvən!", "hˈA sˈɛvən.", "hˈA kˈɛɹən!", "hˈA kˈælvən.",
    "hˈA kˈɪʧən.", "hˈA ɡˈuɡᵊl.", "kˈɛvən.", "ˌOkˈA kˈɛvən.",
]


def speak(session, letters, style, sounds, speed):
    """One clip at 16 kHz."""
    numbers = [0] + [letters[letter] for letter in sounds] + [0]
    # The voice file has one style for each text length.
    inputs = {
        "input_ids": np.array([numbers], dtype=np.int64),
        "style": style[len(numbers) - 2],
        "speed": np.array([speed], dtype=np.float32),
    }
    samples = resample_poly(session.run(None, inputs)[0].reshape(-1), 2, 3)
    samples = without_silence(samples)
    return (samples / np.abs(samples).max() * 20000).astype(np.int16)


def main():
    voice_directory, output_directory = Path(sys.argv[1]), Path(sys.argv[2])
    session = onnxruntime.InferenceSession(voice_directory / "model.onnx")
    tokenizer = json.loads((voice_directory / "tokenizer.json").read_text())
    letters = tokenizer["model"]["vocab"]
    for name, phrases in (("wake", WAKE_SOUNDS), ("near", NEAR_SOUNDS)):
        clips = []
        for voice_file in sorted(voice_directory.glob("*.bin")):
            style = np.fromfile(voice_file, dtype=np.float32)
            style = style.reshape(-1, 1, STYLE_SIZE)
            for sounds in phrases:
                for speed in SPEEDS:
                    clips.append(speak(session, letters, style, sounds, speed))
        np.savez(
            output_directory / f"{name}_test_check_0.npz",
            samples=np.concatenate(clips),
            lengths=np.array([len(clip) for clip in clips]),
        )


if __name__ == "__main__":
    main()
