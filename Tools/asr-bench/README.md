# tinyasr decoder benchmark

Compares tinyasr's decoding settings on the same audio before choosing one for the app or the keyboard:
greedy (beam 1), beam 2 and beam 4, each in the phrase's own language and in Auto (`uk,en`).

Every phrase runs clean, and with two kinds of noise mixed in at 10, 5, 2 and 0 dB SNR:
- **hiss**: smoothed white noise (a fan, a street);
- **babble**: other voices talking (a café, an office).

The report gives, per language, mode and beam:
- **WER**: words wrong (substituted, missing or extra) per 100 reference words;
- **lost**: runs where nothing at all came out (the worst case for a keyboard: the user gets no text);
- **avg ms**: decoding time on this Mac (relative only: the keyboard runs the same code as WebAssembly).

It also counts, run by run on the same audio, how often beam 2 and beam 4 did better or worse than greedy.

## Run

```sh
Tools/asr-bench/run.sh [WORK_DIR]
```

Needs the tinyasr checkout next to Hovir (`../tinyasr`, built with `cargo build --release`; or set `TINYASR`).
The first run speaks the phrases with macOS voices (`make-corpus.sh`): Ukrainian with Lesya at two speeds, English
with Samantha, Daniel and Karen. The phrases (`phrases-uk.txt`, `phrases-en.txt`) are written for this benchmark.

## Real speech (`real-set.py`, `real.sh`)

Synthetic voices are cleaner and more regular than people. The real set is people:

```sh
python3 -I Tools/asr-bench/real-set.py WORK_DIR [--per=75]   # ~1 min: streams just enough of each archive
Tools/asr-bench/real.sh WORK_DIR [uk|en]                     # ~8 min: WER by source and tag, then punctuation
```

- **FLEURS** (CC BY 4.0): read Wikipedia sentences, uk_ua / en_us dev;
- **Common Voice 19** (CC0): volunteers on their own phones and laptops, uk / en test, ≤ 2 clips a speaker;
- **our own**: line n of `real-prompts-<lang>.txt` read aloud on an iPhone (Voice Memos is fine) and saved as
  `WORK_DIR/own/<lang>/<n>.m4a`. The prompts cover what the app is for and the public sets lack: names, places,
  code-switching, numbers, questions, a pause mid-sentence, apostrophes, fast, long, quiet, noisy. Their tags come
  through to the report (`tag names`, `tag pause`…).

Pinned revisions, the same clips every run; the audio stays in WORK_DIR (never in the repo). `real-set.py` also
writes `real/manifest.tsv`, which `run.sh` picks up (noise added to it too).

Baseline (Dec 2026, live, beam 4, 300 clips): **uk 9.3%** WER (FLEURS 8.1, CV 12.0), **en 10.9%** (FLEURS 9.0,
CV 15.7). Automatic (`uk,en`) here is tinyasr's own pick between languages, not the app's tinylid one: uk 19.1%,
en 11.9%, whole Ukrainian sentences typed as English nonsense. Its "Problems, ranked" lists what goes wrong most
(extra words, commas, apostrophes, numbers) with examples.

Punctuation on real speech (`punct.py`'s rows; "fix": with `SentenceRejoin`): Ukrainian commas typed as "." 5.1% ->
3.4%, no sentence end joined; English unchanged (the rule is Ukrainian-only). Real "?" are too few in these sets
(1-2) to say anything: the own prompts tagged `questions` are for that.

## The keyboard's resampler (`resample.sh`, `resample.mjs`)

The keyboard gets the mic at 48 or 24 kHz in WebKit and takes it to 16 kHz itself (`PROC` in `Keyboard/Web/engine.html`).
`resample.mjs` runs that worklet in node (`--tones`: how much of a tone above 8 kHz folds back into the speech band);
`resample.sh WORK_DIR old=<(git show REV:Keyboard/Web/engine.html) new=Keyboard/Web/engine.html` decodes the real
set's 48 kHz originals through each against `afconvert` straight to 16 kHz.

The old way (a 3-sample average, then linear interpolation) let tones above 8 kHz fold down into speech at -3 to
-12 dB (at 24 kHz, -2 to -3 dB) and dulled 6 kHz by 2 dB; the polyphase windowed sinc (cutoff 0.46 of the output
rate, 12 zero crossings, Blackman) keeps up to 6 kHz flat and folds 9.5 kHz and up at -79 dB or less. On Common Voice (75 clips a language) WER barely moves, since 64 kbps MP3s hold little above
8 kHz: ref uk 11.58 / en 15.73; old@48k 11.58 / 15.25; new@48k 11.05 / 15.89. Clip by clip, though, the new one
types what `afconvert` does on 73-74 of 75 clips, the old one differs on 6-9. Full-band iPhone recordings (own set)
are the fair test.

## Quiet speech (`level.sh`, `level.swift`, `level.mjs`)

```sh
Tools/asr-bench/level.sh WORK_DIR [uk|en]    # the real set raw and levelled (Shared/Leveller.swift, compiled in)
```

tinyasr loses words on quiet input. The real set's Ukrainian public clips turned down (Dec 2026, live, beam 4):

| speech level           | raw    | levelled |
|------------------------|--------|----------|
| as recorded (≈ -18 dBFS) | 9.10% | 8.94% |
| 20 dB down (≈ -38: Voice Memos at arm's length) | 16.47% | 9.21% |
| 30 dB down             | 20.75% | 9.21% |
| 40 dB down             | 23.08% | 16.74% |

So the app and keyboard bring quiet speech up before the recognizer hears it (`Leveller`: toward -25 dBFS, at most
+40 dB, live, from the speech so far; never down). A first version also turned loud speech down toward -20 dBFS: on
speech already loud enough that only moved words at random (as many clips better as worse). `level.mjs` runs the
keyboard's copy (`class Leveller` in engine.html) and checks it makes the same audio as the app's (it did: 0
difference on 184 clips). To redo the table: scale the clips (any tool), then `level` and `punct` as `level.sh` does.

## Punctuation (`punct.sh`)

Why a comma sometimes comes out as "?" or ".": tinyasr asks its end-of-turn head at every pause (0.24-0.48 s) whether
the sentence ended; if it says yes, the words so far are decoded again as a finished sentence, and a clause like
"Якщо буде час" gets "?" (or "."). Said without a pause, commas come out right.

```sh
Tools/asr-bench/punct.sh [WORK_DIR]
```

Speaks `phrases-uk-punct.txt` with Lesya as written, and with 0.7 s and 1.2 s of silence at each comma (someone
thinking mid-sentence); runs each through a live session as the app does (`punct.c`: 100 ms chunks, beam 4, commits
joined) and the whole-file pass, in Ukrainian and Auto; aligns the words with the reference and compares the mark after
each (`punct.py`). The phrases include real two-sentence cases ("Я вдома. Що купити?") so that a fix that joins
sentences is caught breaking them. `fix` rows: the live text after the candidate rule `rejoin` (a "?" / "." becomes a
comma when the next clause clearly continues the sentence: after якщо / хоча / бо…, before що / де / коли… in a
statement, before який / щоб / бо, and "…? Чи …?" after a yes/no question).

Result (Dec 2026, synthetic voice; real recordings in `WORK_DIR/real/` are better evidence):

| Ukrainian, live | comma -> "?" | comma -> "." | real sentence ends broken by the fix |
|---|---|---|---|
| no pause | 0% | 0% | |
| 0.7 s pause | 7.4% -> 3.7% with the fix | 18.5% -> 16.7% | 0 |
| 1.2 s pause | 5.6% -> 3.7% with the fix | 16.7% -> 14.8% | 0 |

The end-of-turn confidence doesn't tell these false ends from real ones (median 0.56 for both), so it can't be used to
undo them. What remains needs the audio ("Сьогодні дуже холодно. Візьми теплу куртку." is also correct as two
sentences). Questions themselves often lose their "?" (42% in Ukrainian with this voice).

## Long sentences, by kind of word (`quality.sh`)

```sh
Tools/asr-bench/quality.sh [WORK_DIR] [LANG…]
```

`corpus/<lang>.txt`: long dictation sentences, each tagged with what it tests (clauses, numbers, names, English words
and brands, questions, lists, apostrophes, ґ/є/ї, quotes). `corpus/langs.tsv` says per language which model, which
macOS voices and speeds, and which language settings to run (`uk` fixed, `uk,en` the app's Automatic). Another
language: add `corpus/es.txt` and a line `es	en-es-it-pt.tzf	Mónica:180	es|en,es` (models not in `Resources/` are
unpacked from `../tinyasr/models/`). Voices: macOS (`Lesya:175`) or the app's own Ukrainian voice (`holos-female:1.0`,
`holos-male:1.0`), rendered with the app's code in the simulator (`Tests/HolosCorpusRender.swift`: numbers spelled out,
stress, HolosTTS; needs the model from Hugging Face in `~/.cache/huggingface` or `HOLOS_MODEL`, and the stress
dictionary in the simulator app or `HOLOS_STRESS`). Uses the patched library the app ships (`TINYASR_LIB` to compare another).

`quality.py` gives WER per tag and voice, then ranks problems: sentences that lost 3+ words, words the live session
dropped but the file pass kept, extra words, Russian letters, numbers, English words, apostrophe words, names typed in
lowercase, punctuation changes, and the most frequent substitutions.

Result (Dec 2026, Ukrainian, Lesya at 175 and 215 words/min, 40 sentences, 1532 words; live and file nearly equal):

| setting | WER | worst tags |
|---|---|---|
| Ukrainian | 4.9% | ґ/є/ї names 13%, English words 10%, names 9%, numbers 8% |
| Automatic (uk,en) | 10.6% | English words 40%, names 31%, ґ/є/ї 31%, units 18% |

In Automatic, 5 of 80 sentences came out entirely as English ("National way director Boghdad Mihourewich…"):
sentences with brands, names or numbers. The time "о пів на десяту" came out as "8:30" (it is 9:30).

With the app's voice (Holos female / male, plus Lesya at 175; 2298 words), live:

| setting | Holos female | Holos male | Lesya |
|---|---|---|---|
| Ukrainian | 3.9% | 4.7% | 4.8% |
| Automatic (uk,en) | 3.9% | 14.2% | 8.4% |
| commas typed as "." (Ukrainian) | 10% | 18% | 2% |

Holos pauses at commas like a person, and those pauses still end sentences (commas -> "." even at the 0.8 threshold).
In Automatic the male voice turned 3 of 40 sentences partly into English ("Me number telephono the continuates…").
