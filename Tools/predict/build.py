"""Next-word models for the keyboard's suggestion strip, one per language, from Tatoeba's sentences (CC BY 2.0 FR,
https://tatoeba.org: short everyday sentences, close to what people type in messages).

  python3 -I Tools/predict/build.py TATOEBA_DIR OUT_DIR [lang ...]

TATOEBA_DIR/<iso3>/sentences.tsv (id, lang, text), from downloads.tatoeba.org/exports/per_language/<iso3>/. For
each language: counts which word follows one or two words (and starts a sentence), keeps the likeliest few after
each context, and writes OUT_DIR/<lang>.ngram (format below, read by Shared/NextWord.swift). Sentences whose id ends
in 0 are held out and scored: how often the next word is the first suggestion, and among the three.

Tatoeba's sentences are full of the same few names (Tom, Mary; Том, Мері): those become <name>, kept as context
but never suggested. Numbers become <num>, likewise.

Format (little-endian): "HVNG", u32 version 1, u32 words, u32 entries; the words, each UTF-8 and NUL-terminated;
shown as usually written mid-sentence ("Kyiv", "I"); then the entries sorted by key: u64 key (FNV-1a 64 of the context: "<s>" for a sentence start, "w1" or "w1 w2"
lowercase, joined by a space) and three u16 word indices (0xFFFF: none), likeliest first.
"""
import collections, os, re, struct, sys

LANGS = {"en": "eng", "uk": "ukr", "es": "spa", "it": "ita", "pt": "por", "fr": "fra", "de": "deu"}
# Tatoeba's stock characters, in each language's spelling
NAMES = {"tom", "mary", "john", "alice", "tomás", "maría", "marie", "maria", "jean", "том", "мері", "томові", "тома",
         "томом", "мері", "джон", "тому"}
WORD = re.compile(r"[^\W\d_]+(?:['’ʼ-][^\W\d_]+)*|\d+(?:[.,]\d+)?")
SENTENCE_END = re.compile(r"[.!?…]+")
CONTEXT_MIN = 2   # a continuation seen fewer times than this after a context isn't kept for that context
TOP = 3
VOCAB_MAX = 65000


def tokens(text, forms=None):
    """Lowercase words (<num>, <name> for numbers and stock names); forms, if given, counts how each word is
    written where its capital means something (not at the start of a sentence)."""
    out = []
    for m in WORD.finditer(text.replace("’", "'").replace("ʼ", "'")):
        w = m.group(0).lower()
        out.append("<num>" if w[0].isdigit() else "<name>" if w in NAMES else w)
        if forms is not None and out and len(out) > 1:
            forms[w][m.group(0)] += 1
    return out


def sentences(path, forms=None):
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            # a line can hold more than one sentence: each starts afresh
            for s in SENTENCE_END.split(parts[2]):
                t = tokens(s, forms)
                if t:
                    yield parts[0].endswith("0"), t


def fnv(s):
    h = 0xcbf29ce484222325
    for b in s.encode("utf-8"):
        h = ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF
    return h


def contexts(t, i):
    """The contexts before position i, longest first: 'w1 w2', 'w1', '<s>' at the start."""
    prev = ["<s>"] + t[:i]
    out = []
    if len(prev) >= 2:
        out.append(" ".join(prev[-2:]))
    out.append(prev[-1])
    return out


def suggestable(w):
    return not w.startswith("<") and not (len(w) == 1 and w not in "aiouyеєіїйоуюяв")


def build(lang, src):
    follow = collections.defaultdict(collections.Counter)
    words = collections.Counter()
    forms = collections.defaultdict(collections.Counter)
    test = []
    for held, t in sentences(src, forms):
        if held:
            test.append(t)
            continue
        for i, w in enumerate(t):
            words[w] += 1
            for c in contexts(t, i):
                follow[c][w] += 1
    vocab = [w for w, _ in words.most_common() if suggestable(w)][:VOCAB_MAX]
    index = {w: i for i, w in enumerate(vocab)}
    table = {}
    for c, counter in follow.items():
        best = [w for w, n in counter.most_common(TOP + 8) if w in index and (n >= CONTEXT_MIN or c == "<s>")][:TOP]
        # a two-word context that only repeats what its last word predicts adds nothing
        if " " in c and best == table_peek(follow, c.split(" ")[1], index):
            continue
        if best:
            table[c] = best
    # shown as usually written mid-sentence (Kyiv, I, Paris); lowercase when it never appeared there
    display = {w: (forms[w].most_common(1)[0][0] if forms[w] else w) for w in vocab}
    return vocab, table, test, display


def table_peek(follow, c, index):
    counter = follow.get(c)
    return [w for w, n in counter.most_common(TOP + 8) if w in index and n >= CONTEXT_MIN][:TOP] if counter else []


def predict(table, t, i, unigram):
    out = []
    for c in contexts(t, i):
        for w in table.get(c, []):
            if w not in out:
                out.append(w)
    for w in unigram:
        if len(out) >= TOP:
            break
        if w not in out:
            out.append(w)
    return out[:TOP]


def score(table, test, unigram):
    n = top1 = top3 = 0
    base1 = base3 = 0
    for t in test:
        for i, w in enumerate(t):
            if not suggestable(w):
                continue
            n += 1
            p = predict(table, t, i, unigram)
            top1 += bool(p) and p[0] == w
            top3 += w in p
            base1 += unigram[0] == w
            base3 += w in unigram[:TOP]
    n = max(n, 1)   # nothing held out (a test fixture)
    return n, top1 / n, top3 / n, base1 / n, base3 / n


def write(path, vocab, table, display):
    rank = {w: i for i, w in enumerate(vocab)}
    used = sorted({w for best in table.values() for w in best}, key=rank.__getitem__)
    index = {w: i for i, w in enumerate(used)}
    entries = sorted((fnv(c), [index[w] for w in best]) for c, best in table.items())
    with open(path, "wb") as f:
        f.write(b"HVNG" + struct.pack("<III", 1, len(used), len(entries)))
        for w in used:
            f.write(display[w].encode("utf-8") + b"\0")
        for key, ids in entries:
            f.write(struct.pack("<QHHH", key, *(ids + [0xFFFF] * (TOP - len(ids)))))
    return len(used), len(entries), os.path.getsize(path)


def main():
    src, out = sys.argv[1], sys.argv[2]
    langs = sys.argv[3:] or list(LANGS)
    os.makedirs(out, exist_ok=True)
    print(f"{'lang':5} {'test words':>10} {'1st':>6} {'top 3':>6} | {'common words only':>17} | {'words':>6} {'contexts':>8} {'size':>8}")
    for lang in langs:
        vocab, table, test, display = build(lang, os.path.join(src, LANGS[lang], "sentences.tsv"))
        unigram = vocab[:TOP]
        n, t1, t3, b1, b3 = score(table, test, unigram)
        w, e, size = write(os.path.join(out, f"{lang}.ngram"), vocab, table, display)
        print(f"{lang:5} {n:>10} {t1:>6.1%} {t3:>6.1%} | {b1:>7.1%} {b3:>8.1%} | {w:>6} {e:>8} {size / 1e6:>6.1f}MB")


if __name__ == "__main__":
    main()
