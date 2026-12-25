"""Makes the spoken clips with synthetic voices: "Hey Kevin", and words that
sound like it. Nobody has to record anything.

    python make_speech.py voices/ speech/
"""

import json
import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
import onnxruntime
from piper_tts import PiperConfig, PiperVoice, SynthesisConfig
from scipy.signal import resample_poly

from features import RATE

VOICE_RATE = 22050
CLIPS_PER_PHRASE_SET = {"train": 16000, "test": 1500}

# For each voice file: how many speakers it has, and the first one that is
# kept for the test. The model never hears a test speaker in training.
VOICES = {
    "en_US-libritts_r-medium": (904, 800),
    "en_GB-vctk-medium": (109, 80),
    "en_GB-aru-medium": (12, 10),
    "en_GB-alba-medium": (1, 1),
    "en_GB-cori-medium": (1, 1),
    "en_US-bryce-medium": (1, 1),
    "en_US-joe-medium": (1, 1),
    "en_US-john-medium": (1, 1),
    "en_US-kristin-medium": (1, 1),
    "en_US-norman-medium": (1, 1),
    "en_US-sam-medium": (1, 1),
}

# The part of the clips from the files with many speakers. The other files
# share the rest.
MANY_SPEAKERS = {"en_US-libritts_r-medium": 0.4, "en_GB-vctk-medium": 0.25}

# The voices read "Kevin" as "Kev-in". Many people say "Kev-uhn", or hardly
# any vowel, so the sounds in [[ ]] ask for that.
WAKE_WORDS = [
    "Hey Kevin.", "Hey, Kevin!", "Hey Kevin?", "hey kevin",
    "Hey [[kˈɛvən.]]", "Hey, [[kˈɛvən!]]", "Hey [[kˈɛvən?]]",
    "[[heɪ kˈɛvən]]", "Hey [[kˈɛvn.]]", "[[heɪ kˈɛvn]]",
]

NEAR_MISSES = [
    "Kevin.", "Hey.", "Hey you.", "Hey Devin.", "Hey Calvin.", "Hey Karen.",
    "Hey Katie.", "Hey Gavin.", "Hey Evan.", "Hey Kelly.", "Hey Google.",
    "Okay Google.", "Alexa.", "Hey Siri.", "Heaven.", "Seven.", "Eleven.",
    "Hey, seven.", "Hey, can you help me?", "Hey, come in.", "A kitchen.",
    "Hey kitchen.", "Say it again.", "They gave in.", "Tell Kevin.",
    "Did Kevin call?", "Kevin is here.", "Okay, Kevin.", "Hi, honey.",
    "May seventh.", "The cave in the hill.", "Hey, give it back.",
    "[[kˈɛvən.]]", "Hey [[dˈɛvən.]]", "Okay, [[kˈɛvən.]]", "Tell [[kˈɛvən.]]",
]


def pick_voice(random, split):
    share = random.random()
    for voice_name, part in MANY_SPEAKERS.items():
        if share < part:
            return voice_name
        share -= part
    others = []
    for voice_name, (speaker_count, first_test_speaker) in VOICES.items():
        has_speaker = split == "train" or first_test_speaker < speaker_count
        if voice_name not in MANY_SPEAKERS and has_speaker:
            others.append(voice_name)
    return str(random.choice(others))


def pick_speaker(random, split):
    """A voice file and one of its speakers for this split."""
    voice_name = pick_voice(random, split)
    speaker_count, first_test_speaker = VOICES[voice_name]
    if split == "train":
        return voice_name, int(random.integers(0, first_test_speaker))
    return voice_name, int(random.integers(first_test_speaker, speaker_count))


def without_silence(samples):
    """Cuts the quiet start and end, so the clip ends when the words end."""
    loud = np.flatnonzero(np.abs(samples) > 0.02 * np.abs(samples).max())
    if len(loud) == 0:
        return samples
    return samples[loud[0] : loud[-1] + 1]


def speak(voice, speaker, phrase, random):
    """One clip at 16 kHz, at a random speed and with a random melody."""
    settings = SynthesisConfig(
        speaker_id=speaker if voice.config.num_speakers > 1 else None,
        length_scale=float(random.uniform(0.75, 1.45)),
        noise_scale=float(random.uniform(0.3, 0.9)),
        noise_w_scale=float(random.uniform(0.4, 1.0)),
    )
    parts = [part.audio_int16_array for part in voice.synthesize(phrase, settings)]
    samples = resample_poly(np.concatenate(parts).astype(np.float32), 320, 441)
    return without_silence(samples).astype(np.int16)


def load_voice(voice_file):
    """The voice on one thread: four workers with four threads each only wait
    for each other."""
    options = onnxruntime.SessionOptions()
    options.intra_op_num_threads = 1
    session = onnxruntime.InferenceSession(voice_file, options)
    settings = json.loads(Path(f"{voice_file}.json").read_text())
    return PiperVoice(session, PiperConfig.from_dict(settings))


def make_clips(job):
    """Speaks one share of the clips and saves them in one file."""
    phrases, split, clip_count, seed, voice_directory, output_file = job
    random = np.random.default_rng(seed)
    voices = {}
    for voice_name in VOICES:
        voices[voice_name] = load_voice(voice_directory / f"{voice_name}.onnx")
    clips = []
    for _ in range(clip_count):
        voice_name, speaker = pick_speaker(random, split)
        phrase = str(random.choice(phrases))
        clips.append(speak(voices[voice_name], speaker, phrase, random))
    lengths = np.array([len(clip) for clip in clips])
    np.savez(output_file, samples=np.concatenate(clips), lengths=lengths)


def main():
    voice_directory, output_directory = Path(sys.argv[1]), Path(sys.argv[2])
    output_directory.mkdir(parents=True, exist_ok=True)
    share_count = 10
    jobs = []
    for name, phrases in (("wake", WAKE_WORDS), ("near", NEAR_MISSES)):
        for split, clip_count in CLIPS_PER_PHRASE_SET.items():
            for share in range(share_count):
                output_file = output_directory / f"{name}_{split}_{share}.npz"
                share_size = clip_count // share_count
                jobs.append(
                    (phrases, split, share_size, len(jobs), voice_directory, output_file)
                )
    with Pool(4) as pool:
        pool.map(make_clips, jobs, chunksize=1)


if __name__ == "__main__":
    main()
