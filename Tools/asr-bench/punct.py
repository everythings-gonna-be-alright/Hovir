"""Scores punctuation in dictation: the marks after each word against the reference, word by word (aligned like WER),
per path (live as the app / whole file), language setting and pause at commas.
Usage: python3 -I punct.py manifest.tsv results.tsv [--examples N]"""
import re
import sys
from collections import Counter, defaultdict

MARKS = {",": ",", ".": ".", "?": "?", "!": "!", ":": ":", ";": ";", "…": "…"}


def tokens(text):
    """(word, mark): each word and the punctuation right after it ('' none; '...' counts as '…')."""
    text = text.replace("...", "…").replace("’", "'").replace("ʼ", "'")
    out = []
    for m in re.finditer(r"([\w']+)([^\w'\s]*)", text):
        tail = [c for c in m.group(2) if c in MARKS]
        out.append((m.group(1).lower(), MARKS[tail[-1]] if tail else ""))
    return out


# --- the candidate fix: a sentence the model closed at a pause, put back together -----------------------------------

# a clause opened by one of these can't stand alone: what follows its "?" / "." belongs to it
SUBORDINATE = {"якщо", "хоча", "хоч", "оскільки", "поки", "доки", "щойно", "бо", "щоб", "аби", "якби"}
SUBORDINATE_PAIRS = {("як", "тільки"), ("перш", "ніж"), ("тому", "що"), ("після", "того"), ("для", "того")}
# these open a dependent clause after a comma; a sentence of its own only as a question
RELATIVE = {"бо", "щоб", "аби", "який", "яка", "яке", "які", "якого", "якої", "яку", "яким", "якій", "яких", "якими",
            "котрий", "котра", "котре", "котрі"}
WH = {"що", "де", "коли", "як", "куди", "звідки", "чому", "скільки", "чи", "ніж"}
QUESTION_START = {"що", "де", "коли", "як", "куди", "звідки", "чому", "скільки", "чи", "хто", "навіщо", "який",
                  "яка", "яке", "які", "котра", "невже", "хіба"}


def first_words(body, n=2):
    return [w.lower() for w in re.findall(r"[\w']+", body)[:n]]


def should_join(s1, m1, s2, m2):
    """s1 + m1 ("?" / ".") then s2 + m2: one sentence the model closed at a pause?"""
    a, b = first_words(s1), first_words(s2)
    if not a or not b:
        return False
    if a[0] in SUBORDINATE or tuple(a[:2]) in SUBORDINATE_PAIRS:
        return True                       # "Якщо буде час? Я подзвоню." -> "Якщо буде час, я подзвоню."
    if b[0] in RELATIVE:
        return not (m2 == "?" and m1 == ".")  # "Програма. Яку ми встановили..." but not "Я тут. Який сьогодні день?"
    if b[0] in WH:
        if m2 != "?":
            return True                   # "Він сказав. Що запізниться." -> "Він сказав, що запізниться."
        # "Ти вже поїв? Чи ще ні?" -> "Ти вже поїв, чи ще ні?"; not "Як справи? Що нового?"
        return b[0] == "чи" and m1 == "?" and a[0] not in QUESTION_START
    return False


def rejoin(text):
    """Sentences put back together where should_join says so: the mark becomes a comma, the next word lowercase."""
    parts = re.findall(r"(.+?)([.?!…]+|$)(?:\s+|$)", text.strip())
    out = []
    for body, mark in parts:
        if not body.strip():
            continue
        if out and out[-1][1] in {"?", "."} and should_join(out[-1][0], out[-1][1], body, mark or "."):
            prev, _ = out[-1]
            out[-1] = (prev + ", " + body[:1].lower() + body[1:], mark)
        else:
            out.append((body, mark))
    return " ".join(b + m for b, m in out)


EOU = re.compile(r"\[eou ([0-9.]+)\]\s*")


def ends_with_confidence(raw):
    """The text without the [eou p] markers, and for each word that ends a sentence (index in tokens()) the
    end-of-turn confidence that came with it: the last marker since the previous sentence end (None if none)."""
    conf, pending, n = {}, [], 0
    for m in re.finditer(r"\[eou ([0-9.]+)\]|(\S+)", raw):
        if m.group(1):
            pending.append(float(m.group(1)))
            continue
        t = tokens(m.group(2))
        n += len(t)
        if t and t[-1][1] in {".", "?", "!", "…"}:
            conf[n - 1] = pending[-1] if pending else None
            pending = []
    return EOU.sub("", raw).strip(), conf


def align(ref, hyp):
    """Pairs (i, j) of reference and hypothesis words matched or substituted (Levenshtein backtrace)."""
    n, m = len(ref), len(hyp)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n + 1): d[i][0] = i
    for j in range(m + 1): d[0][j] = j
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (ref[i - 1][0] != hyp[j - 1][0]))
    pairs, i, j = [], n, m
    while i > 0 and j > 0:
        if d[i][j] == d[i - 1][j - 1] + (ref[i - 1][0] != hyp[j - 1][0]):
            pairs.append((i - 1, j - 1)); i -= 1; j -= 1
        elif d[i][j] == d[i - 1][j] + 1: i -= 1
        else: j -= 1
    return pairs[::-1]


def main():
    refs = {}
    for line in open(sys.argv[1], encoding="utf-8"):
        sid, _, _, text = line.rstrip("\n").split("\t", 3)
        refs[sid] = text
    show = int(sys.argv[sys.argv.index("--examples") + 1]) if "--examples" in sys.argv else 12
    conf = defaultdict(Counter)          # (path, langs, pause) -> Counter((ref mark, hyp mark))
    examples = defaultdict(list)         # (path, langs) -> comma read as "?"
    damage = defaultdict(list)           # langs -> a real sentence end the fix turned into a comma
    repaired = defaultdict(list)         # langs -> a comma the fix put back
    ends = defaultdict(list)             # (langs, kind) -> the end-of-turn confidence of each sentence end
    for line in open(sys.argv[2], encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) < 4: continue
        sid, langs, path = parts[0], parts[1], parts[2]
        hyp_text, eou = ends_with_confidence(parts[4] if len(parts) > 4 else "")
        pause = sid.rsplit("-p", 1)[1] if "-p" in sid else "real"
        runs = [(path, hyp_text)]
        if path == "live":   # the app's text, then with the candidate fix
            runs.append(("fix", rejoin(hyp_text)))
        before = tokens(hyp_text)   # the fix changes marks only, word for word
        for path, text in runs:
            ref, hyp = tokens(refs[sid]), tokens(text)
            for i, j in align(ref, hyp):
                r, h = ref[i][1], hyp[j][1]
                conf[(path, langs, pause)][(r, h)] += 1
                if r == "," and h == "?":
                    examples[(path, langs)].append(f"{sid}: {text}")
                if path == "fix" and r in {"?", "."} and h == "," and before[j][1] != ",":
                    damage[langs].append(f"{sid}: {hyp_text}  ->  {text}")
                if path == "live" and h in {".", "?", "!", "…"} and eou.get(j) is not None and r in {",", ".", "?", "!"}:
                    ends[(langs, "false end (a comma)" if r == "," else "real end")].append(eou[j])
                if path == "fix" and r == "," and h == "," and before[j][1] != ",":
                    repaired[langs].append(f"{sid}: {hyp_text}  ->  {text}")

    def rate(c, r, hs):
        total = sum(v for (a, _), v in c.items() if a == r)
        return 100 * sum(v for (a, b), v in c.items() if a == r and b in hs) / total if total else float("nan"), total

    print("Marks after each word, reference -> dictation (%). pause: silence at each comma (ms).")
    print(f"{'path':5} {'langs':5} {'pause':>5} | {'commas':>6} {',->,':>6} {',->?':>6} {',->.':>6} {',->none':>8} |"
          f" {'?':>4} {'?->?':>6} {'?->.':>6} {'?->,':>6} | {'.':>4} {'.->?':>6} {'.->,':>6} | {'extra ?':>7}")
    order = {"file": 0, "live": 1, "fix": 2}
    for key in sorted(conf, key=lambda k: (k[1], order[k[0]], k[2] == "real", int(k[2]) if k[2].isdigit() else 0)):
        c = conf[key]
        cc, n_c = rate(c, ",", {","}); cq, _ = rate(c, ",", {"?"}); cd, _ = rate(c, ",", {".", "…", "!"}); cn, _ = rate(c, ",", {""})
        qq, n_q = rate(c, "?", {"?"}); qd, _ = rate(c, "?", {".", "…", "!"})
        dq, n_d = rate(c, ".", {"?"}); dc, _ = rate(c, ".", {","}); qc, _ = rate(c, "?", {","})
        extra = sum(v for (a, b), v in c.items() if b == "?" and a != "?")
        print(f"{key[0]:5} {key[1]:5} {key[2]:>5} | {n_c:>6} {cc:6.1f} {cq:6.1f} {cd:6.1f} {cn:8.1f} |"
              f" {n_q:>4} {qq:6.1f} {qd:6.1f} {qc:6.1f} | {n_d:>4} {dq:6.1f} {dc:6.1f} | {extra:>7}")
    print("\nEnd-of-turn confidence at the model's sentence ends (live): real ends vs commas it ended a sentence at")
    for (langs, kind), ps in sorted(ends.items()):
        q = sorted(ps)
        pct = lambda f: q[min(len(q) - 1, int(f * len(q)))]
        print(f"  {langs:5} {kind:22} n={len(q):3}  min {q[0]:.2f}  p10 {pct(0.1):.2f}  median {pct(0.5):.2f}  p90 {pct(0.9):.2f}"
              f"  below 0.7: {sum(x < 0.7 for x in q)}  below 0.8: {sum(x < 0.8 for x in q)}")
    for langs, ex in sorted(repaired.items()):
        print(f"\nCommas the fix put back ({langs}): {len(ex)}")
        for e in ex[:show]:
            print("  " + e)
    for langs, ex in sorted(damage.items()):
        print(f"\nReal sentence ends the fix turned into commas ({langs}): {len(ex)}")
        for e in ex[:show]:
            print("  " + e)
    for key, ex in sorted(examples.items()):
        print(f"\nComma written as '?' ({key[0]}, {key[1]}): {len(ex)}")
        for e in ex[:show]:
            print("  " + e)


if __name__ == "__main__":
    main()
