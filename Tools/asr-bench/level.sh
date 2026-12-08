#!/bin/zsh
# The Leveller on real speech: each clip of real-set.py's set as the mic gave it (raw) and levelled live as the app
# and keyboard do (Shared/Leveller.swift, compiled in), decoded as the app does (live session, beam 4, the clip's
# own language); then WER per way, language and source, clip by clip. Also checks the keyboard's copy (engine.html)
# makes the same audio as the app's (level.mjs).
# Usage: ./level.sh WORK_DIR [LANG…]     (WORK_DIR: real-set.py's; ONLY='own-*': those clips)
set -e
here=${0:A:h}
root=$here/../..
work=${1:?WORK_DIR}; shift $(( $# > 0 ))
only=($@); (( ${#only} )) || only=(uk en)
tinyasr=${TINYASR:-$root/../tinyasr}
lib=${TINYASR_LIB:-$tinyasr/target/hovir-patched/target/release/libtinyasr.a}
out=$work/level
mkdir -p $out
clang -O2 -I$tinyasr/include $here/punct.c $lib -framework Accelerate -framework Security -framework CoreFoundation \
  -o $out/punct
swiftc -O -parse-as-library $root/Shared/Leveller.swift $here/level.swift -o $out/level
: > $out/all.tsv; : > $out/results.tsv
for lang in $only; do
  m=$work/real/manifest-$lang.tsv
  [[ -s $m ]] || { print -u2 "$m: none (real-set.py first)"; continue }
  pairs=(); : > $out/m-$lang.tsv
  while IFS=$'\t' read -r id l wav text tags; do
    [[ -z $ONLY || $id == ${~ONLY} ]] || continue
    pairs+=($wav $out/$id.wav)
    print -r -- "$id~ref	$lang	$wav	$text	ref" >> $out/m-$lang.tsv
    print -r -- "$id~level	$lang	$out/$id.wav	$text	level" >> $out/m-$lang.tsv
  done < $m
  $out/level $pairs
  node $here/level.mjs $root/Keyboard/Web/engine.html $pairs
  cat $out/m-$lang.tsv >> $out/all.tsv
  PUNCT_LIVE_ONLY=1 $out/punct $root/Resources/en-ru-uk.tzf $root/Resources/silero_vad.onnx $out/m-$lang.tsv $lang \
    >> $out/results.tsv
done
python3 -I $here/resample-score.py $out/all.tsv $out/results.tsv | tee $out/report.txt
