"""Scores bench results: word error rate (WER), phrases lost entirely (empty output), and time, per language,
language mode (fixed / auto) and beam width, for clean speech, light noise (10, 5 dB) and heavy noise (2, 0 dB).
Usage: python3 -I score.py manifest.tsv results.tsv"""
import re
import sys
from collections import defaultdict

def words(text):
    text = text.lower().replace("’", "'").replace("ʼ", "'").replace("ё", "е")
    return re.findall(r"[\w']+", text)

def edits(ref, hyp):
    d = list(range(len(hyp) + 1))
    for i, r in enumerate(ref, 1):
        prev, d[0] = d[0], i
        for j, h in enumerate(hyp, 1):
            prev, d[j] = d[j], min(d[j] + 1, d[j - 1] + 1, prev + (r != h))
    return d[len(hyp)]

refs = {}
for line in open(sys.argv[1], encoding="utf-8"):
    sid, lang, _, text = line.rstrip("\n").split("\t", 3)
    refs[sid] = words(text)

def band(noise, snr):
    if noise == "clean": return "clean"
    return "light" if float(snr) >= 5 else "heavy"

# (lang, mode, beam, band) -> [errors, ref words, lost, runs, ms]
acc = defaultdict(lambda: [0, 0, 0, 0, 0.0])
by_run = defaultdict(dict)   # (sid, noise, snr, mode) -> beam -> errors
for line in open(sys.argv[2], encoding="utf-8"):
    parts = line.rstrip("\n").split("\t")
    if len(parts) < 7: continue
    sid, lang, noise, snr, beam, mode, ms = parts[:7]
    hyp = words(parts[7] if len(parts) > 7 else "")
    ref = refs[sid]
    e = edits(ref, hyp)
    a = acc[(lang, mode, int(beam), band(noise, snr))]
    a[0] += e; a[1] += len(ref); a[2] += not hyp; a[3] += 1; a[4] += float(ms)
    by_run[(sid, noise, snr, mode)][int(beam)] = e

bands = ["clean", "light", "heavy"]
for lang in sorted({k[0] for k in acc}):
    for mode in ("fixed", "auto"):
        print(f"\n{lang.upper()}  ·  {'its own language' if mode == 'fixed' else 'Auto (uk,en)'}")
        print(f"{'beam':>5} | " + " | ".join(f"{b:^22}" for b in bands) + " | avg ms")
        print(f"{'':>5} | " + " | ".join(f"{'WER':>7} {'lost':>6} {'runs':>6}" for _ in bands) + " |")
        for beam in (1, 2, 4):
            cells, ms, runs = [], 0.0, 0
            for b in bands:
                a = acc.get((lang, mode, beam, b))
                if not a: cells.append(f"{'-':>22}"); continue
                cells.append(f"{100 * a[0] / max(a[1], 1):6.1f}% {a[2]:>6} {a[3]:>6}")
                ms += a[4]; runs += a[3]
            print(f"{beam:>5} | " + " | ".join(cells) + f" | {ms / max(runs, 1):6.0f}")

# head to head: in how many runs each beam beat greedy, or lost to it
print("\nBeam vs greedy, run by run (same audio): better / same / worse")
for beam in (2, 4):
    better = same = worse = 0
    for r in by_run.values():
        if 1 in r and beam in r:
            better += r[beam] < r[1]; same += r[beam] == r[1]; worse += r[beam] > r[1]
    print(f"  beam {beam}: {better} better, {same} same, {worse} worse")
