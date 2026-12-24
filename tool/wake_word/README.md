# The "Hey Kevin" model

These scripts made `android/app/src/main/assets/hey_kevin.tflite`, the small
neural network that hears "Hey Kevin" on the phone. The app does not run them.
You need them only to train the model again.

Nobody was recorded for it. The voices are synthetic, and the background is
public speech and music that may be used in any app.

## Train it again

It takes about 90 minutes on four CPU cores, 20 GB of disk and 12 GB of memory.

```bash
python3 -m venv venv
venv/bin/pip install -r requirements.txt
venv/bin/python make_speech.py voices/ speech/
venv/bin/python make_features.py speech/ recordings/ features/
venv/bin/python train.py features/ hey_kevin.tflite
venv/bin/python measure.py features/ hey_kevin.tflite
```

Then copy `hey_kevin.tflite` to `android/app/src/main/assets/`. If the best
threshold changed, change `SURE_ENOUGH` in `WakeWordModel.kt` and in
`windows.py`.

## How good it is

`measure.py` on voices, recordings and songs that were not in the training,
with the threshold 0.95:

| Test | Result |
|---|---|
| "Hey Kevin" with echo and background noise, 1,500 clips | hears 96.5% |
| Words that sound like it ("Hey Devin", "Kevin"), 1,500 clips | 2.5% wake it |
| People in a meeting room, 8.7 hours | wakes 0 times |
| Audiobooks, 5.4 hours | wakes 3 times |
| Music, 6.1 hours | wakes 1 time |

The "Hey Kevin" clips are synthetic voices in made-up rooms. Real people in a
real room, and children above all, can do worse. Nobody measured that yet.

## Files to download first

All are on huggingface.co. Save them under the name on the right.

| From | Files | Save as | License |
|---|---|---|---|
| `rhasspy/piper-voices`, `en/en_US/libritts_r/medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC BY 4.0 |
| `rhasspy/piper-voices`, `en/en_GB/vctk/medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC BY 4.0 |
| `edinburghcstr/ami`, `sdm/` | `train-000NN` for 00, 03, 06, 09, 12, 15, 18, 21, 24, 26 | `recordings/ami_train_NN.parquet` | CC BY 4.0 |
| `edinburghcstr/ami`, `sdm/` | `validation-0000N` for 0 to 2 | `recordings/ami_val_N.parquet` | CC BY 4.0 |
| `edinburghcstr/ami`, `sdm/` | `test-0000N` for 0 to 3 | `recordings/ami_test_N.parquet` | CC BY 4.0 |
| `openslr/librispeech_asr`, `other/train.500/` | `0000`, `0005`, `0010`, `0020`, `0030`, `0035` | `recordings/libri_train_NNNN.parquet` | CC BY 4.0 |
| `openslr/librispeech_asr`, `clean/validation/` | `0000` | `recordings/libri_val_0.parquet` | CC BY 4.0 |
| `openslr/librispeech_asr`, `clean/test/` | `0000` | `recordings/libri_test_0.parquet` | CC BY 4.0 |
| `benjamin-paine/free-music-archive-commercial-16khz-full`, `data/` | `train-000NN` for 00, 01, 04, 06 | `recordings/fma_NN.parquet` | free licenses that allow commercial use |
| the same | `train-00008` | `recordings/fma_val_0.parquet` | the same |
| the same | `train-00009` | `recordings/fma_test_0.parquet` | the same |
