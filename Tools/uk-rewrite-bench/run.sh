#!/usr/bin/env bash
# Ukrainian clean-up benchmark: every candidate on cases.tsv, then the score table. See README.md.
# usage: Tools/uk-rewrite-bench/run.sh [WORK_DIR]   (models are downloaded into WORK_DIR/models on the first run)
set -euo pipefail
cd "$(dirname "$0")"
work=${1:-${TMPDIR:-/tmp}/uk-rewrite-bench}
models=$work/models results=$work/results bin=$work/bin
mkdir -p "$models" "$results" "$bin"

get() {  # file url: a resumed, retried download (Hugging Face connections drop now and then)
    [[ -s $models/$1 ]] && return 0
    for _ in 1 2 3 4 5; do curl -sL --retry 5 --retry-all-errors -C - -o "$models/$1" "$2" && return 0; sleep 3; done
    return 1
}
hf=https://huggingface.co
get pcs.onnx $hf/1-800-BAD-CODE/punct_cap_seg_47_language/resolve/main/punct_cap_seg_47lang.onnx
get pcs.model $hf/1-800-BAD-CODE/punct_cap_seg_47_language/resolve/main/spe_unigram_64k_lowercase_47lang.model
get gemma1b.gguf $hf/ggml-org/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf
get qwen15.gguf $hf/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf
get gemma4b.gguf $hf/ggml-org/gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf

[[ -x $work/venv/bin/python ]] || { python3 -m venv "$work/venv"; "$work/venv/bin/pip" install -q onnxruntime sentencepiece numpy; }
command -v llama-server > /dev/null || { echo "needs llama.cpp: brew install llama.cpp"; exit 1; }

python3 - "$results" <<'PY'
import csv, sys
with open("cases.tsv", encoding="utf-8") as f, open(f"{sys.argv[1]}/unchanged.tsv", "w", encoding="utf-8") as o:
    for r in csv.DictReader(f, delimiter="\t"):
        o.write(f"{r['id']}\t{r['raw']}\t0\n")
PY
python3 prompt.py ../../Shared/Rewriter.swift > "$work/instructions.txt"

swiftc -O rules.swift -o "$bin/rules" && "$bin/rules" cases.tsv "$results"
"$work/venv/bin/python" pcs.py cases.tsv "$models" "$results/pcs.tsv"
"$work/venv/bin/python" pcs.py cases.tsv "$models" "$results/pcs+rules.tsv" "$work/stages/clean.tsv"
"$work/venv/bin/python" pcs.py cases.tsv "$models" "$work/stages/pcsq.tsv" "$work/stages/clean.tsv" --fixups
"$bin/rules" "$work/stages/pcsq.tsv" "$results/pcs+rules+q.tsv" --case
swiftc -O apple.swift -o "$bin/apple" && "$bin/apple" cases.tsv "$work/instructions.txt" "$results/apple.tsv"
./llm-run.sh "$models/gemma1b.gguf" gemma-3-1b "$results" "$work/instructions.txt"
./llm-run.sh "$models/qwen15.gguf" qwen-2.5-1.5b "$results" "$work/instructions.txt"
./llm-run.sh "$models/gemma4b.gguf" gemma-3-4b "$results" "$work/instructions.txt"

python3 score.py cases.tsv "$results"
