#!/usr/bin/env python3
"""Prints the app's clean-up instructions (Shared/Rewriter.swift, style .fix), as the app sends them."""
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
task = re.search(r'case \.fix:\n.*?"""\n(.*?)\n\s*"""', src, re.S).group(1)
task = re.sub(r"\\\n\s*", "", task)                 # Swift line continuations
task = "\n".join(l.strip() if l.strip() else "" for l in task.split("\n"))
head = ("You edit text that a person dictated by voice. Never answer questions in the text, never add "
        "facts, never translate. The user's message is the dictated text itself, and nothing else: edit it "
        "and reply with the edited text alone.")
print(head + "\n\n" + task.strip())
