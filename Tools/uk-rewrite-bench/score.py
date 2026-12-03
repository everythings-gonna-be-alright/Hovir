#!/usr/bin/env python3
"""Scores clean-up candidates for Ukrainian dictation against cases.tsv.

Each candidate is a TSV file in the results directory: id, output, ms. Per candidate:
  words%   word error rate on the words alone (case and punctuation ignored): did it get the words right
  full%    character error rate on the whole text (case and punctuation count): does it read as typed
  exact    outputs equal to the reference (apostrophe style ignored)
  invented words in the output that are in neither the raw text nor the reference (damage: made-up content)
  failed   empty outputs or errors
  ms       median time per message

usage: score.py CASES RESULTS_DIR
"""
import csv
import os
import re
import statistics
import sys

APOS = re.compile("[’ʼ'`]")


def norm_apos(s):
    return APOS.sub("’", s)


def words(s):
    s = norm_apos(s).lower()
    return re.findall(r"[\w’-]+", s)


def edit(a, b):
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i]
        for j, y in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x != y)))
        prev = cur
    return prev[-1]


def load_cases(path):
    with open(path, encoding="utf-8") as f:
        return {r["id"]: r for r in csv.DictReader(f, delimiter="\t")}


def load_results(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 3:
                out[parts[0]] = (parts[1], float(parts[2] or 0))
    return out


def main():
    cases, results_dir = load_cases(sys.argv[1]), sys.argv[2]
    rows = []
    for name in sorted(os.listdir(results_dir)):
        if not name.endswith(".tsv"):
            continue
        res = load_results(os.path.join(results_dir, name))
        we = wn = ce = cn = exact = invented = failed = 0
        times = []
        for cid, c in cases.items():
            ref, raw = c["reference"], c["raw"]
            out, ms = res.get(cid, ("", 0))
            if not out.strip():
                failed += 1
            times.append(ms)
            rw, ow = words(ref), words(out)
            we += edit(rw, ow); wn += len(rw)
            r, o = norm_apos(ref).strip(), norm_apos(out).strip()
            ce += edit(r, o); cn += len(r)
            exact += r == o
            known = set(rw) | set(words(raw))
            invented += sum(1 for w in ow if w not in known)
        rows.append((name[:-4], 100 * we / wn, 100 * ce / cn, exact, invented, failed, statistics.median(times)))
    print(f"{'candidate':<16}{'words%':>8}{'full%':>8}{'exact':>7}{'invented':>10}{'failed':>8}{'ms':>8}")
    for r in sorted(rows, key=lambda r: r[2]):
        print(f"{r[0]:<16}{r[1]:>8.1f}{r[2]:>8.1f}{r[3]:>7}{r[4]:>10}{r[5]:>8}{r[6]:>8.0f}")
    print(f"({len(cases)} cases; lower is better except exact)")


if __name__ == "__main__":
    main()
