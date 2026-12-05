# tts-bench: commas in the Ukrainian voice

HolosTTS sometimes lifts the word before a comma so high that the comma sounds like a question mark.
The app caps that rise between the voice's prosody model and its decoder (`App/Voice/Holos/CommaIntonation.swift`).
This benchmark measures how often it happens and scores candidate rules on the same pitch contours.

## Run

```sh
python3 -m venv /tmp/tts-venv && /tmp/tts-venv/bin/pip install onnxruntime numpy
/tmp/tts-venv/bin/python bench.py                      # every rule, table on stdout
/tmp/tts-venv/bin/python bench.py --render out/        # before/after WAVs of the worst commas (chosen rule)
/tmp/tts-venv/bin/python bench.py --voices male --export-fixture ../../Tests/Fixtures/comma-intonation.json
```

The model is read from the Hugging Face cache (`patriotyk/HolosTTS` at the app's pinned revision, `onnx/`), or
`--model DIR` / `HOLOS_MODEL`. Voices: the app's blends in `Resources/holos_voices.json`.

## Data

- 220 news sentences from `Tests/Fixtures/uk-phonemes-golden.json` (N).
- `sentences.txt`: questions (Q), short comma sentences, many before що / як / коли / чи (C), and long
  multi-clause sentences up to what the app sends at once (L). Stress marked as `UkrainianStress` marks it; turned
  into phonemes by the app's own `UkrainianIPA.swift`, compiled alone with `phonemize.swift` (needs `swiftc`).

## Measures

The pitch has two values per decoder frame (12.5 ms each). Commas are scored on statements (N, C, L). For the word
before each comma:

- **tail**: its last quarter against its own median (a jump at the very end);
- **level**: its peak against the speaker's level over the second before it (the word lifted above the sentence).

A comma is question-like when tail > 3 semitones or level > 4. Also: how many commas keep an ordinary small rise
(tail 0.5..3), the sentences' pitch range, and the largest pitch step a rule adds.

Questions (Q, 24, 18 of them with commas) are scored on whether they still sound like questions. Each is also voiced
as a statement (the same words, "?" -> "."); the difference is what the voice puts into a question: how much higher
its top pitch goes (peak cue) and its last word (end cue). Also: how many questions a rule changes at all, and how far
it lowers a question's top pitch.

## Findings

- The voice hardly marks questions: a question and the same words as a statement differ by 0.07-0.22 semitones on
  average. A rise at a comma inside a question may be all that makes it sound like one, so the app leaves commas in
  questions alone.
- Long multi-clause sentences suffer most: one comma in five sounded like a question.

## Result (Dec 2026, both voices, 589 commas in statements, 24 questions)

| rule | question-like | long sentences | small rise kept | questions changed | question top lowered | range kept | jump added |
|---|---|---|---|---|---|---|---|
| none | 9.5% | 20.6% | 12.2% | 0% | 0 | 100% | 0 |
| cap 2.0 vs the word's start | 5.1% | 12.1% | 10.5% | 69% | 1.0 st | 99.6% | 0 |
| cap 3.0 vs the level before | 0.8% | 0% | 11.7% | 67% | 0.9 st | 99.6% | 0 |
| both 2.5 / 3.0, keep 0.25 | 0% | 0% | 11.0% | 75% | 0.9 st | 99.4% | 0 |
| **both 2.5 / 3.0, keep 0.25, not in questions** (the app) | **0%** | **0%** | 11.0% | **0%** | **0** | 99.5% | 0 |

Above a cap, a quarter of the excess is kept. Changing the rule: change it here first, rerun, re-export the fixture,
then port it; `CommaIntonationTests` fails until the app does what the benchmark measured.
