"""Stress of words the dictionary doesn't have: the neural accent model alone vs. first the stress of related
dictionary words (the longest stem the word shares with them). Tried and passed over: see the result below.

Each sampled word is hidden from the dictionary together with its own forms (every word sharing all but its last
three letters), so only related words are left (аутсо́рсинг for аутсорсерів), as for a word really missing.

  python3 -m venv /tmp/tts-venv && /tmp/tts-venv/bin/pip install onnxruntime numpy marisa-trie
  /tmp/tts-venv/bin/python stress_analogy.py path/to/stress.trie [--n 4000]

stress.trie: ukrainian-word-stress's (StressDictionary.remote); the accent model: Resources/uk-accentor.* as of Hovir
commit fca0d9e (tinyAccent has taken its place since: stress_bench.py).

Result (2,000 words, 2026-12-08): the model alone 90.2%, related words first 84.4%; where related words decide they
are right 78% of the time (the model 95%), and 7% where the model stresses past the shared stem (the model 90%).
Ukrainian stress moves with the suffix (хва́лений, хвале́ному), so the app doesn't use them (CLAUDE.md).
"""
import argparse, json, os, random, sys
import marisa_trie, numpy as np, onnxruntime as ort

VOWELS = set("аеєиіїоуюя")
HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(HERE, "..", "..", "Resources")


def options(b):
    """UkrainianStress.options: the distinct sets of stress positions of a dictionary value."""
    if 0xFF not in b:
        return [list(b)] if b else []
    out = []
    for r in b.split(b"\xff"):
        a = list(r.split(b"\xfe")[0])
        if a and a not in out:
            out.append(a)
    return out


class Model:
    def __init__(self):
        v = json.load(open(os.path.join(RES, "uk-accentor.json")))
        self.vocab, self.oov, self.n = v["vocab"], v["oov"], v["maxLength"]
        self.s = ort.InferenceSession(os.path.join(RES, "uk-accentor.onnx"))

    def position(self, w):
        ids = [self.vocab.get(c, self.oov) for c in w.lower()][: self.n]
        ids += [0] * (self.n - len(ids))
        p = self.s.run(["probs"], {"chars": np.array([ids], dtype=np.int64)})[0].reshape(-1)[: len(w)]
        return int(np.argmax(p)) + 1


def single(trie, w):
    """The one stress position of a word, or None (several, or several stresses)."""
    vals = trie.get(w)
    if not vals:
        return None
    o = [x for b in vals for x in options(b)]
    return o[0][0] if len(o) == 1 and len(o[0]) == 1 else None


def analogy(trie, w, hidden=lambda k: False, min_stem=4, min_words=3, agree=0.9):
    """The rule in UkrainianStress.relatedStress: the longest stem (at least min_stem letters, a vowel in it) that
    dictionary words start with; their stress if at least min_words of them have one, all but 1 - agree on the
    same position, inside the stem. None: the model decides."""
    for length in range(len(w) - 1, min_stem - 1, -1):
        stem = w[:length]
        if not VOWELS & set(stem):
            return None
        votes = {}
        for k in trie.iterkeys(stem):
            if k == w or hidden(k):
                continue
            p = single(trie, k)
            if p is not None:
                votes[p] = votes.get(p, 0) + 1
        total = sum(votes.values())
        if total == 0:
            continue
        if total < min_words:
            return None
        p, n = max(votes.items(), key=lambda kv: kv[1])
        return p if n / total >= agree and p <= length else None
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("trie")
    ap.add_argument("--n", type=int, default=4000)
    ap.add_argument("--seed", type=int, default=1)
    a = ap.parse_args()
    trie = marisa_trie.BytesTrie()
    trie.load(a.trie)
    model = Model()
    keys = [k for k in trie.keys() if k.islower() and k.isalpha() and len(k) >= 5 and sum(c in VOWELS for c in k) >= 2]
    random.Random(a.seed).shuffle(keys)
    sample = [(k, single(trie, k)) for k in keys[: a.n * 3]]
    sample = [(k, p) for k, p in sample if p is not None][: a.n]

    rows = []
    for w, truth in sample:
        cut = len(w) - 3
        hidden = lambda k, w=w, cut=cut: k[:cut] == w[:cut]
        m = model.position(w)
        r = analogy(trie, w, hidden)
        rows.append((w, truth, m, r))

    n = len(rows)
    model_ok = sum(m == t for _, t, m, _ in rows)
    used = [(w, t, m, r) for w, t, m, r in rows if r is not None]
    both_ok = sum((r if r is not None else m) == t for _, t, m, r in rows)
    print(f"{n} words hidden with their own forms")
    print(f"model alone:            {model_ok / n:.1%}")
    print(f"related words, else model: {both_ok / n:.1%}  (related words decide {len(used) / n:.0%} of words)")
    print(f"  where related words decide: they {sum(r == t for _, t, _, r in used) / max(1, len(used)):.1%},"
          f" the model {sum(m == t for _, t, m, _ in used) / max(1, len(used)):.1%}")
    fixed = [(w, t, m, r) for w, t, m, r in used if r == t and m != t][:8]
    broke = [(w, t, m, r) for w, t, m, r in used if r != t and m == t][:8]
    mark = lambda w, p: w[:p] + "́" + w[p:]
    print("fixed:", ", ".join(mark(w, t) for w, t, _, _ in fixed))
    print("broken:", ", ".join(f"{mark(w, t)} (→ {mark(w, r)})" for w, t, _, r in broke))


if __name__ == "__main__":
    sys.exit(main())
