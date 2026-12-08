"""Word stress of the Ukrainian voice against stressed audiobook text (dmytro-m/uk-tts-stressed-*, Apache-2.0:
each sentence as the narrator said it, stress marked). Scored per word of two or more vowels that the reference
stresses once: the stressed vowel the same or not. With --trie, also the words missing from that stress dictionary.

  python3 -I stress_bench.py reference.txt system1.txt [system2.txt …] [--trie stress.trie] [--show 20]

reference.txt: stressed sentences, one per line; each system file: the same lines stressed by a system (the app's
own: Tests/StressBench.swift; tinyAccent: tinyaccent-cli -i plain.txt -o out.txt). plain.txt for them:
  python3 -I stress_bench.py --plain reference.txt > plain.txt

Reference: the oleksa and tetiana sets, every split (6,992 sentences, 31,647 words; neither in tinyAccent's
training). Result (2026-12-08):
  ULIF dictionary (ukrainian-word-stress) + accent model (ukrainian-accentor) + preferred readings  93.03%
      (words missing from the dictionary: 79.51% of 5,882)
  tinyAccent 0.3.0 standard-v2 (open data; the app's since)                                       95.96%  (95.00%)
  tinyAccent 0.3.0 extended-v3 (its lexicon's terms unclear; not used)                            96.87%  (95.34%)
  extended-v3, but the dictionary's answer where it has exactly one                               96.85%
  the app since (UkrainianStress): the dictionary where every reading it lists stresses the same
      vowel, else standard-v2 (Tests/StressBench.swift)                                         96.61%  (95.10%)
"""
import argparse, re, sys, unicodedata

ACUTE = "́"
VOWELS = set("аеєиіїоуюяАЕЄИІЇОУЮЯ")
# a word: letters, joined by apostrophes and stress marks
WORD = re.compile(r"[^\W\d_]+(?:['’ʼ́][^\W\d_́]*)*")


def words(line):
    """(plain word, [stressed letter indices]) for each word, the stress marks taken out."""
    out = []
    for w in WORD.findall(unicodedata.normalize("NFC", line)):
        marks, plain = [], ""
        for ch in unicodedata.normalize("NFD", w):
            if ch == ACUTE:
                marks.append(len(plain) - 1)
            elif unicodedata.category(ch) != "Mn":
                plain += ch
        out.append((unicodedata.normalize("NFC", plain), marks))
    return out


def plain_line(line):
    return unicodedata.normalize("NFC", "".join(c for c in unicodedata.normalize("NFD", line) if c != ACUTE))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("--plain", action="store_true")
    ap.add_argument("--trie")
    ap.add_argument("--show", type=int, default=0, help="print that many errors per system")
    a = ap.parse_args()
    ref = open(a.files[0], encoding="utf-8").read().split("\n")
    if a.plain:
        sys.stdout.write("\n".join(plain_line(l) for l in ref))
        return
    trie = None
    if a.trie:
        import marisa_trie
        trie = marisa_trie.BytesTrie(); trie.load(a.trie)
    for f in a.files[1:]:
        sysl = open(f, encoding="utf-8").read().split("\n")
        assert len(sysl) == len(ref), (f, len(sysl), len(ref))
        n = ok = oov_n = oov_ok = 0
        errors = []
        for r, s in zip(ref, sysl):
            rw, sw = words(r), words(s)
            if [w.lower() for w, _ in rw] != [w.lower() for w, _ in sw]:
                continue  # a system changed the words: the sentence isn't scored
            for (w, rm), (_, sm) in zip(rw, sw):
                if sum(c in VOWELS for c in w) < 2 or len(rm) != 1:
                    continue
                right = sm == rm
                n += 1; ok += right
                key = w.replace("’", "'")
                missing = trie is not None and not any(k in trie for k in (key, key.lower(), key.title()))
                if missing:
                    oov_n += 1; oov_ok += right
                if not right and len(errors) < a.show:
                    errors.append(f"{w}: {rm} vs {sm}")
        line = f"{f}: {ok / n:.2%} of {n} words"
        if trie is not None and oov_n:
            line += f"; not in the dictionary {oov_ok / oov_n:.2%} of {oov_n}"
        print(line)
        for e in errors:
            print("   ", e)


if __name__ == "__main__":
    main()
