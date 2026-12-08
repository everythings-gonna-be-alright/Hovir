"""WER per way (resample.sh: ways to 16 kHz; level.sh: raw / levelled), language and source, then clip by clip.
Usage: resample-score.py all.tsv results.tsv   (ids: <clip>~<way>; the clip id's first part is its source)"""
import re, sys
from collections import defaultdict
def words(t):
    t = re.sub(r"\[eou [\d.]+\]", " ", t)  # punct's end-of-turn marks, not words
    return re.findall(r"[\w']+", t.lower().replace("’", "'").replace("ʼ", "'").replace("ё", "е"))
def edits(r, h):
    d = list(range(len(h) + 1))
    for i, a in enumerate(r, 1):
        p, d[0] = d[0], i
        for j, b in enumerate(h, 1):
            p, d[j] = d[j], min(d[j] + 1, d[j - 1] + 1, p + (a != b))
    return d[len(h)]
ref = {}
for l in open(sys.argv[1], encoding="utf-8"):
    sid, lang, _, text, way = l.rstrip("\n").split("\t")[:5]
    ref[sid] = (lang, way, words(text))
acc = defaultdict(lambda: [0, 0, 0])
for l in open(sys.argv[2], encoding="utf-8"):
    p = l.rstrip("\n").split("\t")
    if len(p) < 4 or p[2] != "live": continue
    lang, way, r = ref[p[0]]
    e = edits(r, words(p[4] if len(p) > 4 else ""))
    a = acc[(lang, way)]; a[0] += e; a[1] += len(r); a[2] += 1
print(f"{'way':<12}" + "".join(f"{l:>16}" for l in ("uk", "en")))
for way in sorted({k[1] for k in acc}, key=lambda w: (w != "ref", w.split("@")[-1], w)):
    print(f"{way:<12}" + "".join(f"{100 * acc[(l, way)][0] / max(acc[(l, way)][1], 1):9.2f}% ({acc[(l, way)][2]:>3})" for l in ("uk", "en")))

# by source (own, cv, fleurs: the clip id's first part)
src = defaultdict(lambda: [0, 0])
for l in open(sys.argv[2], encoding="utf-8"):
    p = l.rstrip("\n").split("\t")
    if len(p) < 4 or p[2] != "live": continue
    lang, way, r = ref[p[0]]
    a = src[(lang, p[0].split("-")[0], way)]; a[0] += edits(r, words(p[4] if len(p) > 4 else "")); a[1] += len(r)
if len({k[1] for k in src}) > 1:
    print()
    for lang, s_, way in sorted(src):
        e, n = src[(lang, s_, way)]
        print(f"  {lang} {s_:<7} {way:<10} {100 * e / max(n, 1):6.2f}%  ({n} words)")

# run by run on the same clip: each way against the old keyboard path and the reference (fewer / same / more errors)
per = defaultdict(dict)   # (lang, clip) -> way -> errors
for l in open(sys.argv[2], encoding="utf-8"):
    p = l.rstrip("\n").split("\t")
    if len(p) < 4 or p[2] != "live": continue
    lang, way, r = ref[p[0]]
    per[(lang, p[0].split("~")[0])][way] = edits(r, words(p[4] if len(p) > 4 else ""))
ways = sorted({w for d in per.values() for w in d})
for base in [w for w in ("ref", "old@48k", "old@24k") if w in ways]:
    print(f"\nagainst {base}: clips with fewer / same / more errors")
    for way in ways:
        if way == base or way.split("@")[-1] != base.split("@")[-1] and base != "ref": continue
        for lang in ("uk", "en"):
            c = [0, 0, 0]
            for (l, _), d in per.items():
                if l == lang and way in d and base in d:
                    c[(d[way] > d[base]) - (d[way] < d[base]) + 1] += 1
            print(f"  {way:<10} {lang}: {c[0]:>3} / {c[1]:>3} / {c[2]:>3}")
