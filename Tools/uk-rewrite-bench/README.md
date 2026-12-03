# Ukrainian clean-up benchmark

Compares ways to clean up Ukrainian dictation (what Rewrite / Clean Up does) before choosing one: plain rules,
a punctuation model, Apple's on-device model, and small open language models run locally.

`cases.tsv`: 60 messages, each as the recognizer types it (lowercase, no punctuation, fillers like "е-е",
repeated words, missing apostrophes, a few misheard words and self-corrections) next to how it should read.
The references keep the speaker's own words ("вже", "в мене"): only mistakes are fixed, not style.

## Candidates

| Name | What |
|---|---|
| `unchanged` | the raw text: the floor |
| `rules` | `rules.swift`: fillers, repeated words, spelling via the system's Ukrainian dictionary (also puts back apostrophes), commas before що / щоб / бо / але / який…, a capital and a full stop or question mark |
| `pcs` | `pcs.py`: [punct_cap_seg_47_language](https://huggingface.co/1-800-BAD-CODE/punct_cap_seg_47_language) (Apache-2.0, 233 MB ONNX): punctuation, capitals, sentence breaks; never changes words |
| `pcs+rules` | the rules' word fixes, then the punctuation model |
| `pcs+rules+q` | the same, then the rules' question mark (by the first word) and a comma after "Привіт" / "Вибач" / "Добре" |
| `apple` | `apple.swift`: Apple Intelligence with exactly the app's instructions (read from `Shared/Rewriter.swift`) |
| `gemma-3-1b`, `qwen-2.5-1.5b`, `gemma-3-4b` | `llm.py` via llama.cpp (4-bit), the same instructions, temperature 0 |

## Scores

- **words%**: word errors (case and punctuation ignored): were the words right
- **full%**: character errors on the whole text (case and punctuation count): does it read as typed
- **exact**: messages exactly as the reference (apostrophe style ignored)
- **invented**: words in neither the raw text nor the reference: made-up content, the damage that matters most
- **ms**: median time per message on this Mac

## Run

```sh
Tools/uk-rewrite-bench/run.sh [WORK_DIR]
```

Needs `llama.cpp` (`brew install llama.cpp`) and Apple Intelligence on the Mac. The first run downloads ~4.6 GB
of models into `WORK_DIR/models`.

## Results (2026-12-03, M3 Pro)

```
candidate         words%   full%  exact  invented  failed      ms
pcs+rules+q          2.0     2.7     40         0       0       7
pcs+rules            2.0     3.0     37         0       0       6
rules                2.0     3.0     30         0       0       0
gemma-3-4b           5.1     3.4     40         8       0    1310
apple                6.1     4.6     35        11       0     663
pcs                  6.3     5.3     26         0       0       6
qwen-2.5-1.5b       11.4     8.7      9        22       0     282
gemma-3-1b          10.4     9.3     12        20       0     390
unchanged            6.3    10.9      0         0       0       0
```

- The phone-sized language models (Gemma 3 1B, Qwen 2.5 1.5B) are worse than leaving the text alone: they
  change and invent words. Apple's model and Gemma 3 4B (2.5 GB, too big for an iPhone app) punctuate well but
  still change words (Apple: "треба" -> "потрібно", "сьомій" -> "сім'ї"; 8–11 invented words).
- The rules plus the punctuation model never invent a word and get the most messages exactly right, in a few
  milliseconds. What none of the deterministic candidates do: self-corrections ("о сьомій ні о пів на восьму"),
  names that are also common words ("Олені", "Марку"), sentence breaks between two short clauses.
- The rules and the glue around the model were tuned on these 60 cases: check on fresh cases before trusting the
  exact numbers.

**Correction (same day):** Hovir's recognizer already capitalises and punctuates Ukrainian ("Привіт, я хотів
сказати, що…"), so the raw texts here (lowercase, no punctuation) overstate what's left to fix in real dictation.
What real output still needs is word-level (misheard words, self-corrections, fillers, repeats), where the rules
do little and the models damage words. Decision: no ✦ Rewrite for Ukrainian in the keyboard; the app's Clean Up
uses the rules (`Shared/UkrainianCleanup.swift`). Re-run on real recognizer output before revisiting.
