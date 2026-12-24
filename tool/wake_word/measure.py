"""Measures the model on voices and recordings it never heard.

    python measure.py features/ hey_kevin.tflite

Pick the threshold from the "val" recordings, then trust the "test" ones. It listens like the app: a look every 30 ms, and the average of 5 looks.
"""

import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from ai_edge_litert.interpreter import Interpreter

from windows import (
    ANSWERS,
    LOOK_EVERY,
    SURE_ENOUGH,
    WINDOW_ROWS,
    Clips,
    windows_ending_at,
)

THRESHOLDS = [0.5, 0.7, 0.8, 0.9, 0.95, 0.98]
LOOKS_PER_HOUR = 3600 * 100 / LOOK_EVERY


def answers_for(model_file, features):
    """The average answers while the app listens to these features."""
    model = Interpreter(str(model_file), num_threads=1)
    model.allocate_tensors()
    input_number = model.get_input_details()[0]["index"]
    output_number = model.get_output_details()[0]["index"]
    answers = []
    for end in range(WINDOW_ROWS, len(features) + 1, LOOK_EVERY):
        model.set_tensor(input_number, windows_ending_at(features, np.array([end])))
        model.invoke()
        answers.append(model.get_tensor(output_number)[0, 0])
    if len(answers) < ANSWERS:
        return np.zeros(1)
    return np.convolve(answers, np.ones(ANSWERS) / ANSWERS, mode="valid")


def count_false_alarms(averages, threshold):
    """How often the panel would open: one alarm empties the app's window, so
    the next one is at least a window later."""
    alarms = 0
    next_look = 0
    for look in np.flatnonzero(averages >= threshold):
        if look >= next_look:
            alarms += 1
            next_look = look + WINDOW_ROWS // LOOK_EVERY
    return alarms


def measure_recording(job):
    model_file, recording_file = job
    features = np.load(recording_file)
    averages = answers_for(model_file, features)
    alarms = [count_false_alarms(averages, threshold) for threshold in THRESHOLDS]
    return recording_file.stem, len(averages) / LOOKS_PER_HOUR, alarms


def measure_clips(job):
    """The part of the clips that opens the panel, for each threshold."""
    model_file, clip_file = job
    clips = Clips([clip_file])
    highest = []
    for start, end in zip(clips.starts, clips.clip_ends):
        highest.append(answers_for(model_file, clips.features[start:end]).max())
    heard = [np.sum(np.array(highest) >= threshold) for threshold in THRESHOLDS]
    return clip_file.stem.rsplit("_", 1)[0], len(highest), np.array(heard)


def main():
    feature_directory, model_file = Path(sys.argv[1]), Path(sys.argv[2])
    recordings = []
    for pattern in ("*_val_?.npy", "*_test_?.npy"):
        recordings.extend(sorted(feature_directory.glob(pattern)))
    clip_files = sorted(feature_directory.glob("*_test_*.npz"))

    print("threshold", *THRESHOLDS, sep="\t")
    print(f"(the app uses {SURE_ENOUGH})")
    with Pool(4) as pool:
        jobs = [(model_file, recording) for recording in recordings]
        for name, hours, alarms in pool.imap(measure_recording, jobs):
            print(f"false alarms, {name}, {hours:.1f} h", *alarms, sep="\t")
        totals = {}
        jobs = [(model_file, clip_file) for clip_file in clip_files]
        for name, count, heard in pool.imap(measure_clips, jobs):
            old_count, old_heard = totals.get(name, (0, 0))
            totals[name] = (old_count + count, old_heard + heard)
        for name, (count, heard) in totals.items():
            percentages = [f"{100 * part / count:.1f}%" for part in heard]
            print(f"heard, {name}, {count} clips", *percentages, sep="\t")


if __name__ == "__main__":
    main()
