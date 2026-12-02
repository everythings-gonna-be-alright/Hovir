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

## Real recordings (recommended)

Synthetic voices are cleaner and more regular than people. Add your own: put 16 kHz mono float WAVs in
`WORK_DIR/real/` and list them in `WORK_DIR/real/manifest.tsv`, one per line, tab-separated:

```
real-1	uk	/full/path/real/1.wav	що ми сказали в цьому записі
```

Convert any recording with `afconvert -f WAVE -d LEF32@16000 -c 1 in.m4a out.wav`.
They're picked up by the next `run.sh` (with the same noise added to them too).
