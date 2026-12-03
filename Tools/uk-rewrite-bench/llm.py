#!/usr/bin/env python3
"""A small language model (llama.cpp's llama-server, local) with the app's clean-up instructions.

usage: llm.py CASES INSTRUCTIONS_FILE OUT.tsv [PORT]
The server must be running with the model loaded (run.sh starts and stops it). Temperature 0: the most likely
answer, the same every run.
"""
import csv
import json
import sys
import time
import urllib.request

cases, instructions, out_path = sys.argv[1], open(sys.argv[2], encoding="utf-8").read(), sys.argv[3]
port = sys.argv[4] if len(sys.argv) > 4 else "8091"


def ask(text):
    body = json.dumps({
        "messages": [
            {"role": "system", "content": instructions},
            {"role": "user", "content": "Dictated text (Ukrainian):\n" + text},
        ],
        "temperature": 0,
        "max_tokens": 200,
    }).encode()
    req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/chat/completions", body,
                                 {"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)["choices"][0]["message"]["content"]


with open(cases, encoding="utf-8") as f, open(out_path, "w", encoding="utf-8") as out:
    for row in csv.DictReader(f, delimiter="\t"):
        start = time.time()
        try:
            text = ask(row["raw"]).strip()
        except Exception as e:  # noqa: BLE001 (a failed case is scored as empty)
            print("error", row["id"], e, file=sys.stderr)
            text = ""
        # the reply alone: no "Result:" label, no quotes around it, one line
        for label in ("Result:", "Edited:", "Edited text:"):
            if text.startswith(label):
                text = text[len(label):].strip()
        if len(text) > 1 and text[0] == text[-1] == '"':
            text = text[1:-1]
        text = " ".join(text.split())
        out.write(f"{row['id']}\t{text}\t{int((time.time() - start) * 1000)}\n")
print("llm: done", out_path)
