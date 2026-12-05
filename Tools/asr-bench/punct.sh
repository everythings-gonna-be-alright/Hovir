#!/bin/zsh
# Punctuation benchmark: speaks phrases-uk-punct.txt (once), runs tinyasr live and on whole files, scores the marks.
# Usage: ./punct.sh [WORK_DIR]   (default: /tmp/hovir-punct-bench). Real recordings: WORK_DIR/real/manifest.tsv, as in
# README.md (the reference text with its punctuation).
set -e
here=${0:A:h}
root=$here/../..
work=${1:-/tmp/hovir-punct-bench}
mkdir -p $work/clean
tinyasr=${TINYASR:-$root/../tinyasr}
clang -O2 -I$tinyasr/include $here/punct.c $tinyasr/target/release/libtinyasr.a \
  -framework Accelerate -framework Security -framework CoreFoundation -o $work/punct
if [[ ! -f $work/manifest.tsv ]]; then
  : > $work/manifest.tsv
  i=0
  while IFS= read -r line; do
    [[ -z $line ]] && continue
    i=$((i + 1))
    # as said, and with a pause at each comma (someone thinking mid-sentence): 0.7 s, 1.2 s
    for pause in 0 700 1200; do
      text=$line
      (( pause )) && text=${line//, /, [[slnc $pause]] }
      f=$work/clean/uk-$i-p$pause.wav
      say -v Lesya -r 190 -o $work/tmp.aiff -- "$text"
      afconvert -f WAVE -d LEF32@16000 -c 1 $work/tmp.aiff $f
      print -r -- "uk-$i-p$pause	uk	$f	$line" >> $work/manifest.tsv
    done
  done < $here/phrases-uk-punct.txt
  rm -f $work/tmp.aiff
fi
cat $work/manifest.tsv $work/real/manifest.tsv(N) > $work/all.tsv
$work/punct $root/Resources/en-ru-uk.tzf $root/Resources/silero_vad.onnx $work/all.tsv uk "" > $work/results.tsv
python3 -I $here/punct.py $work/all.tsv $work/results.tsv | tee $work/report.txt
