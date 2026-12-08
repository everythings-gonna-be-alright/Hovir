#!/bin/zsh
# The keyboard's way to 16 kHz against a proper one, on real speech: the real set's clips kept at their own rate
# (real/orig/: Common Voice at 48 kHz, our own recordings) through
#   ref    afconvert straight to 16 kHz (high quality, as the app's own mic path)
#   <name>@48k, <name>@24k   the clip at the WebKit mic's rates, then the PROC worklet of each ENGINE_HTML (resample.mjs)
# each decoded as the app does (live session, beam 4, the clip's own language), then WER per way and language.
# Usage: ./resample.sh WORK_DIR name=engine.html [name=engine.html …]   (WORK_DIR: real-set.py's; ONLY='own-*': those clips; LANGS=uk)
#   e.g. ./resample.sh /tmp/rb old=<(git show HEAD~1:Keyboard/Web/engine.html) new=Keyboard/Web/engine.html
set -e
here=${0:A:h}
root=$here/../..
work=${1:?WORK_DIR}; shift
tinyasr=${TINYASR:-$root/../tinyasr}
lib=${TINYASR_LIB:-$tinyasr/target/hovir-patched/target/release/libtinyasr.a}
out=$work/resample
mkdir -p $out
clang -O2 -I$tinyasr/include $here/punct.c $lib -framework Accelerate -framework Security -framework CoreFoundation \
  -o $out/punct
engines=()
for spec in $@; do   # copied: a <(…) file is read once
  cp ${spec#*=} $out/${spec%%=*}.html; engines+=(${spec%%=*})
done
: > $out/all.tsv; : > $out/results.tsv
for lang in ${LANGS:-uk en}; do
  for way in ref ${^engines}@48k ${^engines}@24k; do
    m=$out/manifest-$lang-$way.tsv; : > $m
    while IFS=$'\t' read -r id l wav16 text tags; do
      [[ -z $ONLY || $id == ${~ONLY} ]] || continue
      o=(${(f)"$(print -l $work/real/orig/$id.*(N))"})
      (( ${#o} )) || continue   # FLEURS: 16 kHz already, nothing to compare
      f=$out/$id-$way.wav
      if [[ ! -f $f ]]; then
        if [[ $way == ref ]]; then afconvert -f WAVE -d LEF32@16000 -c 1 $o[1] $f
        else
          rate=${way##*@}; rate=${rate%k}000
          afconvert -f WAVE -d LEF32@$rate -c 1 $o[1] $out/tmp.wav
          node $here/resample.mjs $out/${way%@*}.html $out/tmp.wav $f
        fi
      fi
      print -r -- "$id~$way	$lang	$f	$text	$way" >> $m
    done < $work/real/manifest-$lang.tsv
    cat $m >> $out/all.tsv
    PUNCT_LIVE_ONLY=1 $out/punct $root/Resources/en-ru-uk.tzf $root/Resources/silero_vad.onnx $m $lang >> $out/results.tsv
  done
done
rm -f $out/tmp.wav
python3 -I $here/resample-score.py $out/all.tsv $out/results.tsv | tee $out/report.txt
