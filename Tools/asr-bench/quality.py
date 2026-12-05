"""Scores quality.sh: WER per language, path (live as the app / whole file), mode and tag, then looks for classes of
problems word by word and ranks them by how many reference words they cost.
Usage: python3 -I quality.py manifest.tsv results.tsv [--examples N]"""
import os
import re
import sys
from collections import Counter, defaultdict

APOS = str.maketrans({"’": "'", "ʼ": "'", "`": "'"})
RUSSIAN = re.compile(r"[ыэёъ]", re.I)          # letters Ukrainian doesn't have
LATIN = re.compile(r"[a-z]", re.I)
MARK_AFTER = re.compile(r"([\w'-]+)([^\w'\s-]*)")


def tokens(text):
    """(word as written, mark after it): words keep their case, hyphens and apostrophes."""
    text = text.translate(APOS).replace("...", "…")
    out = []
    for m in MARK_AFTER.finditer(text):
        w = m.group(1).strip("-")
        if not w:
            continue
        tail = [c for c in m.group(2) if c in ",.?!:;…"]
        out.append((w, tail[-1] if tail else ""))
    return out


def norm(w):
    return w.lower().replace("-", "")


def align(ref, hyp):
    """Edit operations: ('ok'|'sub', i, j), ('del', i, None), ('ins', None, j)."""
    n, m = len(ref), len(hyp)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1): d[i][0] = i
    for j in range(m + 1): d[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (norm(ref[i - 1]) != norm(hyp[j - 1])))
    ops, i, j = [], n, m
    while i > 0 or j > 0:
        if i > 0 and j > 0 and d[i][j] == d[i - 1][j - 1] + (norm(ref[i - 1]) != norm(hyp[j - 1])):
            ops.append(("ok" if norm(ref[i - 1]) == norm(hyp[j - 1]) else "sub", i - 1, j - 1)); i -= 1; j -= 1
        elif i > 0 and d[i][j] == d[i - 1][j] + 1:
            ops.append(("del", i - 1, None)); i -= 1
        else:
            ops.append(("ins", None, j - 1)); j -= 1
    return ops[::-1]


def seconds(path):
    try:
        return max(os.path.getsize(path) - 80, 0) / 4 / 16000
    except OSError:
        return 0.0


def main():
    show = int(sys.argv[sys.argv.index("--examples") + 1]) if "--examples" in sys.argv else 5
    samples = {}
    for line in open(sys.argv[1], encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) >= 4:
            samples[p[0]] = {"lang": p[1], "path": p[2], "text": p[3], "tags": (p[4] if len(p) > 4 else "").split(",")}

    wer = defaultdict(lambda: [0, 0])                  # (lang, path, mode, group) -> [errors, ref words]
    speed = defaultdict(lambda: [0.0, 0.0])            # (lang, path, mode) -> [ms, audio s]
    problems = defaultdict(lambda: defaultdict(list))  # (lang, path, mode) -> problem -> [(cost, example)]
    subs = defaultdict(Counter)                        # (lang, path, mode) -> (ref, hyp) substitutions
    file_words = {}                                    # (sid, mode) -> set of normalized words in the file pass
    rows = []
    for line in open(sys.argv[2], encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) < 4 or p[0] not in samples:
            continue
        sid, mode, path, ms = p[0], p[1], p[2], float(p[3])
        hyp_text = re.sub(r"\[eou [0-9.]+\]\s*", "", p[4] if len(p) > 4 else "").strip()
        rows.append((sid, mode, path, ms, hyp_text))
        if path == "file":
            file_words[(sid, mode)] = {norm(w) for w, _ in tokens(hyp_text)}

    for sid, mode, path, ms, hyp_text in rows:
        s = samples[sid]
        key = (s["lang"], path, mode)
        speed[key][0] += ms; speed[key][1] += seconds(s["path"])
        ref, hyp = tokens(s["text"]), tokens(hyp_text)
        rw, hw = [w for w, _ in ref], [w for w, _ in hyp]
        ops = align(rw, hw)
        errors = sum(op != "ok" for op, _, _ in ops)
        voice = sid.split("-", 2)[2]
        for g in ["all", f"voice {voice}"] + [f"tag {t}" for t in s["tags"] if t]:
            wer[key + (g,)][0] += errors; wer[key + (g,)][1] += len(rw)
        prob = problems[key]
        ex = lambda: f"{sid}\n      said:  {s['text']}\n      typed: {hyp_text}"

        if not hw:
            prob["nothing typed"].append((len(rw), ex()))
        # words the live session lost that the whole-file pass of the same audio kept (segment boundaries)
        if path == "live":
            fw = file_words.get((sid, mode), set())
            lost = [rw[i] for op, i, _ in ops if op == "del" and norm(rw[i]) in fw]
            if lost:
                prob["live drops words the file pass keeps"].append((len(lost), ex() + f"\n      lost:  {' '.join(lost)}"))
        dels = [rw[i] for op, i, _ in ops if op == "del"]
        if len(dels) >= 3:
            prob["3+ words missing in one sentence"].append((len(dels), ex()))
        ins = [hw[j] for op, _, j in ops if op == "ins"]
        if ins:
            prob["extra words"].append((len(ins), ex() + f"\n      extra: {' '.join(ins)}"))
        rus = [w for w in hw if RUSSIAN.search(w)]
        if s["lang"] == "uk" and rus:
            prob["Russian letters (ы э ё ъ)"].append((len(rus), ex() + f"\n      words: {' '.join(rus)}"))
        for op, i, j in ops:
            r = rw[i] if i is not None else None
            h = hw[j] if j is not None else None
            if op == "sub":
                subs[key][(r.lower(), h.lower())] += 1
            if r is None:
                continue
            if any(c.isdigit() for c in r) and op != "ok":
                prob["numbers"].append((1, f"{sid}: {r!r} -> {h!r}"))
            elif LATIN.search(r) and s["lang"] != "en" and op != "ok":
                prob["English words / brands"].append((1, f"{sid}: {r!r} -> {h!r}"))
            elif "'" in r and op != "ok":
                prob["apostrophe words"].append((1, f"{sid}: {r!r} -> {h!r}"))
            elif op == "sub" and norm(r).replace("'", "") == norm(h).replace("'", ""):
                prob["apostrophe words"].append((1, f"{sid}: {r!r} -> {h!r}"))
            # a name (capitalised, not the sentence's first word) typed right but in lowercase
            if op == "ok" and i > 0 and r[:1].isupper() and not h[:1].isupper() and ref[i - 1][1] not in ".?!":
                prob["names in lowercase"].append((0, f"{sid}: {r!r} -> {h!r}"))
            # punctuation after a word both have
            if op in ("ok", "sub") and ref[i][1] != hyp[j][1]:
                rm, hm = ref[i][1] or "none", hyp[j][1] or "none"
                if (rm, hm) != ("none", "none") and not (i == len(rw) - 1 and rm in ".!" and hm in ".!"):
                    prob[f"punctuation {rm} -> {hm}"].append((0, f"{sid}: {r!r}{ref[i][1]} -> {h!r}{hyp[j][1]}"))

    # ---- report -------------------------------------------------------------------------------------------------
    keys = sorted({k[:3] for k in wer})
    print("WER (words wrong per 100 said) by language, path, mode; speed: decoding time / audio time (this Mac)")
    for k in keys:
        a = wer[k + ("all",)]
        ms, sec = speed[k]
        print(f"\n{k[0]}  {k[1]:4}  mode {k[2]:6}  WER {100 * a[0] / max(a[1], 1):5.1f}%  ({a[1]} words)"
              f"   speed {ms / 1000 / max(sec, 1e-9):.2f}x real time")
        groups = sorted(g for (*kk, g) in wer if tuple(kk) == k and g != "all")
        for g in groups:
            e, n = wer[k + (g,)]
            print(f"    {g:22} {100 * e / max(n, 1):5.1f}%  ({n})")

    print("\n\nProblems, ranked (live, as the app types). count: occurrences; words: reference words it touches")
    for k in keys:
        if k[1] != "live":
            continue
        print(f"\n== {k[0]} live, mode {k[2]}")
        ranked = sorted(problems[k].items(), key=lambda kv: (-sum(max(c, 1) for c, _ in kv[1]), kv[0]))
        for name, items in ranked:
            print(f"\n  {name}: {len(items)} times, {sum(max(c, 1) for c, _ in items)} words")
            for _, e in sorted(items, key=lambda x: -x[0])[:show]:
                print("    " + e)
        print(f"\n  most frequent substitutions (said -> typed):")
        for (r, h), c in subs[k].most_common(25):
            print(f"    {c:3}  {r} -> {h}")


if __name__ == "__main__":
    main()
