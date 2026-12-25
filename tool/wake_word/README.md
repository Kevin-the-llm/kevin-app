# The "Hey Kevin" model

These scripts made `android/app/src/main/assets/hey_kevin.tflite`, the small
neural network that hears "Hey Kevin" on the phone. The app does not run them.
You need them only to train the model again.

Nobody was recorded for it. It learns from two kinds of "Hey Kevin":

- Synthetic voices that say the whole phrase, both "Kev-in" and "Kev-uhn".
- Real people: "hey" and "Kevin" from thousands of public recordings, joined.

The first version had only synthetic voices that said "Kev-in". It missed two
of three real people, so keep both kinds. The background is public speech and
music that may be used in any app.

## Train it again

It takes about 2 hours on four CPU cores, 25 GB of disk and 12 GB of memory.

```bash
python3 -m venv venv
venv/bin/pip install -r requirements.txt
venv/bin/python make_speech.py voices/ speech/
venv/bin/python get_words.py words/
venv/bin/python join_words.py words/ speech/
venv/bin/python make_check_speech.py kokoro/ speech/
venv/bin/python make_features.py speech/ recordings/ features/
venv/bin/python train.py features/ hey_kevin.tflite
venv/bin/python measure.py features/ hey_kevin.tflite
```

Then copy `hey_kevin.tflite` to `android/app/src/main/assets/`. If the best
threshold changed, change `SURE_ENOUGH` in `WakeWordModel.kt` and in
`windows.py`.

## How good it is

`measure.py` on voices, recordings and songs that were not in the training,
with the threshold 0.9:

| Test | Result |
|---|---|
| Synthetic voices, 1,500 clips | hears 96.9% |
| Synthetic voices from another generator, 162 clips | hears 70.4% |
| Real people, "hey" and "Kevin" joined, 1,500 clips | hears 72.8% |
| Words that sound like it, synthetic, 1,500 clips | 3.7% wake it |
| Words that sound like it, real people, 1,500 clips | 4.3% wake it |
| People in a meeting room, 14.2 hours | wakes 0 times |
| Audiobooks, 10.8 hours | wakes 10 times |
| Music, 12.2 hours | wakes 6 times |

About half of the joined real clips are unclear: a word cut short, or a bad
microphone. Of the clips where Whisper `base.en` understands "Hey Kevin", the
model hears 86%. Nobody has measured it with real people in a real room yet.

## Files to download first

All are on huggingface.co. Save them under the name on the right.

| From | Files | Save as | License |
|---|---|---|---|
| `rhasspy/piper-voices`, `en/en_US/libritts_r/medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC BY 4.0 |
| `rhasspy/piper-voices`, `en/en_GB/vctk/medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC BY 4.0 |
| `rhasspy/piper-voices`, `en/en_GB/aru/medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC BY 4.0 |
| `rhasspy/piper-voices`, `en/en_GB/`: `alba`, `cori`, each `medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC BY 4.0 |
| `rhasspy/piper-voices`, `en/en_US/`: `bryce`, `john`, `kristin`, `norman`, each `medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data in the public domain |
| `rhasspy/piper-voices`, `en/en_US/`: `joe`, `sam`, each `medium` | `.onnx`, `.onnx.json` | `voices/`, same name | data CC0 and Apache-2.0 |
| `onnx-community/Kokoro-82M-v1.0-ONNX` | `onnx/model.onnx`, `tokenizer.json`, and in `voices/` the 18 `.bin` files listed below | `kokoro/`, same name | Apache-2.0 |
| `edinburghcstr/ami`, `sdm/` | `train-000NN` for 00, 03, 06, 09, 12, 15, 18, 21, 24, 26 | `recordings/ami_train_NN.parquet` | CC BY 4.0 |
| `edinburghcstr/ami`, `sdm/` | `validation-0000N` for 0 to 2 | `recordings/ami_val_N.parquet` | CC BY 4.0 |
| `edinburghcstr/ami`, `sdm/` | `test-0000N` for 0 to 3 | `recordings/ami_test_N.parquet` | CC BY 4.0 |
| `openslr/librispeech_asr`, `other/train.500/` | `0000`, `0005`, `0010`, `0020`, `0030`, `0035` | `recordings/libri_train_NNNN.parquet` | CC BY 4.0 |
| `openslr/librispeech_asr`, `clean/validation/` | `0000` | `recordings/libri_val_0.parquet` | CC BY 4.0 |
| `openslr/librispeech_asr`, `clean/test/` | `0000` | `recordings/libri_test_0.parquet` | CC BY 4.0 |
| `benjamin-paine/free-music-archive-commercial-16khz-full`, `data/` | `train-000NN` for 00, 01, 04, 06 | `recordings/fma_NN.parquet` | free licenses that allow commercial use |
| the same | `train-00008` | `recordings/fma_val_0.parquet` | the same |
| the same | `train-00009` | `recordings/fma_test_0.parquet` | the same |

`get_words.py` downloads the real words itself, from
`MLCommons/ml_spoken_words` (CC BY 4.0).

The Kokoro voices are only for the test: `af_bella`, `af_heart`, `af_nicole`,
`af_nova`, `af_sarah`, `af_sky`, `am_adam`, `am_echo`, `am_liam`,
`am_michael`, `am_onyx`, `am_puck`, `bf_alice`, `bf_emma`, `bf_isabella`,
`bm_daniel`, `bm_george` and `bm_lewis`.
