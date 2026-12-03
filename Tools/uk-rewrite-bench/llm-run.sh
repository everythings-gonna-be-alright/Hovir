#!/usr/bin/env bash
# One language model through llama.cpp: start its server, run the cases, stop it.
# usage: llm-run.sh MODEL.gguf NAME RESULTS_DIR INSTRUCTIONS_FILE
set -euo pipefail
cd "$(dirname "$0")"
model=$1 name=$2 results=$3 instructions=$4 port=8091
llama-server -m "$model" --port $port -ngl 99 -c 4096 --log-disable > /dev/null 2>&1 &
server=$!
trap 'kill $server 2>/dev/null' EXIT
for _ in $(seq 1 120); do curl -sf "http://127.0.0.1:$port/health" > /dev/null && break; sleep 0.5; done
python3 llm.py cases.tsv "$instructions" "$results/$name.tsv" $port
