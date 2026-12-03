#!/usr/bin/env python3
"""The punctuation / capitals / sentence-boundary model (1-800-BAD-CODE/punct_cap_seg_47_language, Apache-2.0,
ONNX, 47 languages incl. Ukrainian). It only adds punctuation and capital letters: the words stay as given.

usage: pcs.py CASES MODEL_DIR OUT.tsv [INPUT.tsv]
  INPUT.tsv: id, text, ms (e.g. stages/clean.tsv from rules: fillers, repeats and spelling already fixed);
  without it, the raw text of each case.
"""
import csv
import sys
import time

import numpy as np
import onnxruntime as ort
import sentencepiece as spm

cases, model_dir, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
source = next((a for a in sys.argv[4:] if not a.startswith("--")), None)

session = ort.InferenceSession(f"{model_dir}/pcs.onnx")
sp = spm.SentencePieceProcessor(model_file=f"{model_dir}/pcs.model")
POST = ["", ".", ",", "?", "？", "，", "。", "、", "・", "।", "؟", "،", ";", "።", "፣", "፧"]
PRE = ["", "¿"]


def punctuate(text):
    # the model's vocabulary has no apostrophe: words go in without it and come back whole (it never changes
    # words, only adds punctuation and capitals around them)
    original = text.split()
    ids = sp.encode(" ".join(w.replace("’", "").replace("'", "").replace("ʼ", "") for w in original).lower())[:126]
    inp = np.array([[sp.bos_id()] + ids + [sp.eos_id()]], dtype=np.int64)
    pre, post, cap, seg = session.run(None, {"input_ids": inp})
    words, caps, after = [], [], []
    for i, tid in enumerate(ids, start=1):  # skip the BOS / EOS positions
        piece = sp.id_to_piece(tid)
        start = piece.startswith("▁")
        if start or not words:
            words.append(""); caps.append([]); after.append("")
        chars = piece[1:] if start else piece
        offset = 1 if start else 0  # the word-start mark counts as a character in the capitals
        words[-1] += chars
        caps[-1] += [bool(cap[0, i, j + offset]) for j in range(len(chars))]
        after[-1] = POST[post[0, i]]  # punctuation after the word's last piece only
    out = []
    for k, w in enumerate(original[:len(words)]):
        c = caps[k]
        if c and all(c) and len(c) > 1:
            shown = w.upper()
        elif c and c[0]:
            shown = w[:1].upper() + w[1:]
        else:
            shown = w
        out.append(shown + after[k])
    return " ".join(out)


QUESTION_STARTS = {"чи", "де", "чому", "хто", "скільки", "куди", "звідки", "навіщо", "можеш", "можете", "що"}
COMMA_AFTER_FIRST = {"привіт", "вибач", "добре", "так", "ні", "слухай"}


def fixups(text):
    """What the rules know and the model misses: a question by its first word (or "чи"), and a comma after an
    opening greeting / "добре" / "так"."""
    words = text.split()
    if not words:
        return text
    bare = [w.strip(".,?!").lower() for w in words]
    if len(words) > 1 and bare[0] in COMMA_AFTER_FIRST and words[0][-1] not in ".,?!":
        words[0] += ","
        words[1] = words[1][:1].lower() + words[1][1:]  # the greeting doesn't end the sentence
    # the last sentence: a question by how it starts
    last_start = max((i + 1 for i, w in enumerate(words[:-1]) if w[-1] in ".?!"), default=0)
    first = bare[last_start] if last_start < len(bare) else ""
    second = bare[last_start + 1] if last_start + 1 < len(bare) else ""
    if (first in QUESTION_STARTS or "чи" in bare[last_start:] or (first == "а" and second in QUESTION_STARTS | {"як"})) \
            and words[-1].endswith("."):
        words[-1] = words[-1][:-1] + "?"
    return " ".join(words)


FIXUPS = "--fixups" in sys.argv
inputs = {}
if source:
    with open(source, encoding="utf-8") as f:
        for line in f:
            p = line.rstrip("\n").split("\t")
            inputs[p[0]] = (p[1], float(p[2]))

with open(cases, encoding="utf-8") as f, open(out_path, "w", encoding="utf-8") as out:
    for row in csv.DictReader(f, delimiter="\t"):
        text, before_ms = inputs.get(row["id"], (row["raw"], 0)) if source else (row["raw"], 0)
        start = time.time()
        result = punctuate(text) if text.strip() else ""
        if FIXUPS:
            result = fixups(result)
        ms = (time.time() - start) * 1000 + before_ms
        out.write(f"{row['id']}\t{result}\t{int(ms)}\n")
print("pcs: done", out_path)
