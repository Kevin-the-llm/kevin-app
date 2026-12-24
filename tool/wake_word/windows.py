"""The model looks at one window of features at a time. The numbers here must
match WakeWordModel.kt, which looks at the microphone the same way."""

import numpy as np

# 1.3 seconds: a slow "Hey Kevin" fits.
WINDOW_ROWS = 130

# The app looks every 30 ms, and wants this average over 5 looks in a row.
LOOK_EVERY = 3
ANSWERS = 5
SURE_ENOUGH = 0.95


def windows_ending_at(features, end_rows):
    """The windows of a long recording that end at these rows."""
    row_numbers = end_rows[:, None] + np.arange(-WINDOW_ROWS, 0)
    return features[row_numbers].astype(np.float32)


class Clips:
    """The features of many spoken clips, from make_features.py."""

    def __init__(self, files):
        features, row_counts, end_rows = [], [], []
        for file in files:
            data = np.load(file)
            features.append(data["features"])
            row_counts.append(data["row_counts"])
            end_rows.append(data["end_rows"])
        self.features = np.concatenate(features)
        self.row_counts = np.concatenate(row_counts)
        self.starts = np.cumsum(self.row_counts) - self.row_counts
        # Where the words end, counted in the joined features.
        self.word_ends = self.starts + np.concatenate(end_rows)
        self.clip_ends = self.starts + self.row_counts

    def windows(self, clip_numbers, rows_after_words):
        ends = self.word_ends[clip_numbers] + rows_after_words
        ends = np.minimum(ends, self.clip_ends[clip_numbers])
        return windows_ending_at(self.features, ends)
