#!/bin/zsh
# Builds the harness, speaks the corpus (once) and runs the benchmark, then scores it.
# Usage: ./run.sh [WORK_DIR]   (default: /tmp/hovir-asr-bench); real recordings: see README.md
set -e
here=${0:A:h}
root=$here/../..
work=${1:-/tmp/hovir-asr-bench}
mkdir -p $work
tinyasr=${TINYASR:-$root/../tinyasr}
clang -O2 -I$tinyasr/include $here/bench.c $tinyasr/target/release/libtinyasr.a \
  -framework Accelerate -framework Security -framework CoreFoundation -o $work/bench
[[ -f $work/manifest.tsv ]] || $here/make-corpus.sh $work
cat $work/manifest.tsv $work/real/manifest.tsv(N) > $work/all.tsv
$work/bench $root/Resources/en-ru-uk.tzf $root/Resources/silero_vad.onnx $work/all.tsv $work/babble*.wav > $work/results.tsv
python3 -I $here/score.py $work/all.tsv $work/results.tsv | tee $work/report.txt
