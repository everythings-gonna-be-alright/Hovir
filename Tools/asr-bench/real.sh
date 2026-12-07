#!/bin/zsh
# Dictation on real speech (real-set.py's clips: FLEURS, Common Voice, our own recordings), as the app runs it: a live
# session, 100 ms chunks, beam 4, in each clip's own language and in Automatic (uk,en). Reports WER per source and
# tag (quality.py), then punctuation, mark by mark, with and without SentenceRejoin's rule (punct.py's "fix" rows).
# Usage: ./real.sh WORK_DIR [LANG…]     (WORK_DIR: real-set.py's; FILE=1 also runs the whole-file pass)
# ~1 s a clip and setting on an M-series Mac: the default 300 clips, two settings each, ~8 min.
set -e
here=${0:A:h}
root=$here/../..
work=${1:?WORK_DIR}; shift $(( $# > 0 ))
only=($@); (( ${#only} )) || only=(uk en)
tinyasr=${TINYASR:-$root/../tinyasr}
lib=${TINYASR_LIB:-$tinyasr/target/hovir-patched/target/release/libtinyasr.a}
out=$work/report
mkdir -p $out
clang -O2 -I$tinyasr/include $here/punct.c $lib -framework Accelerate -framework Security -framework CoreFoundation \
  -o $out/punct
: > $out/all.tsv; : > $out/results.tsv
for lang in $only; do
  m=$work/real/manifest-$lang.tsv
  [[ -s $m ]] || { print -u2 "$m: none (real-set.py first)"; continue }
  cat $m >> $out/all.tsv
  [[ -n $FILE ]] || export PUNCT_LIVE_ONLY=1
  $out/punct $root/Resources/en-ru-uk.tzf $root/Resources/silero_vad.onnx $m $lang uk,en >> $out/results.tsv
done
{
  python3 -I $here/quality.py $out/all.tsv $out/results.tsv
  print "\n--- punctuation (real speech; fix: with SentenceRejoin's rule) ---"
  python3 -I $here/punct.py $out/all.tsv $out/results.tsv --examples 5
} | tee $out/report.txt
