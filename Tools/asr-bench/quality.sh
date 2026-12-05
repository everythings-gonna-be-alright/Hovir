#!/bin/zsh
# Dictation quality on long sentences, per language: speaks corpus/<lang>.txt with macOS voices (once), runs each
# through tinyasr as the app does (live session) and as a whole file, in each mode of corpus/langs.tsv, and reports
# WER per tag plus the problem classes it finds (quality.py).
# Usage: ./quality.sh [WORK_DIR] [LANG…]   (default: /tmp/hovir-quality-bench, every language in langs.tsv)
# Voices: macOS (say) or the app's own Ukrainian voice (holos-female / holos-male, rendered in the simulator).
# Library: the patched build (as the app ships) unless TINYASR_LIB is set.
set -e
here=${0:A:h}
root=$here/../..
work=${1:-/tmp/hovir-quality-bench}; shift $(( $# > 0 ))
only=($@)
tinyasr=${TINYASR:-$root/../tinyasr}
lib=${TINYASR_LIB:-$tinyasr/target/hovir-patched/target/release/libtinyasr.a}
mkdir -p $work/clean $work/models
# the Ukrainian voice's model (onnx/ of patriotyk/HolosTTS at HolosVoice.revision), for holos-* voices
holos=${HOLOS_MODEL:-$HOME/.cache/huggingface/hub/models--patriotyk--HolosTTS/snapshots/5d40fbaa99e55ebd3359a161bc86728ffdbd5c5f/onnx}
clang -O2 -I$tinyasr/include $here/punct.c $lib -framework Accelerate -framework Security -framework CoreFoundation \
  -o $work/punct
: > $work/results.tsv; : > $work/all.tsv
while IFS=$'\t' read -r lang model voices modes; do
  [[ $lang == lang || $lang == \#* || -z $lang ]] && continue
  (( ${#only} )) && (( ! ${only[(Ie)$lang]} )) && continue
  corpus=$here/corpus/$lang.txt
  manifest=$work/manifest-$lang.tsv
  if [[ ! -f $manifest ]]; then
    : > $manifest.part
    i=0
    while IFS=$'\t' read -r tags text; do
      [[ -z $text || $tags == \#* ]] && continue
      i=$((i + 1))
      for vr in ${(s:,:)voices}; do
        voice=${vr%:*}; rate=${vr##*:}
        f=$work/clean/$lang-$i-${voice:l}-$rate.wav
        if [[ $voice == holos-* ]]; then   # the app's voice: rendered below, all at once, in the simulator
          print -r -- "$f.raw.wav	${voice#holos-}	$rate	$text" >> $work/holos-requests.tsv
        else
          say -v "$voice" -r $rate -o $work/tmp.aiff -- "$text"
          afconvert -f WAVE -d LEF32@16000 -c 1 $work/tmp.aiff $f
        fi
        print -r -- "$lang-$i-${voice:l}-$rate	$lang	$f	$text	$tags" >> $manifest.part
      done
    done < $corpus
    if [[ -s $work/holos-requests.tsv ]]; then
      # Tests/HolosCorpusRender: the app's front end (numbers, stress) and HolosTTS, as the phone reads
      TEST_RUNNER_HOVIR_RENDER=$work/holos-requests.tsv TEST_RUNNER_HOVIR_RENDER_MODEL=$holos \
        TEST_RUNNER_HOVIR_RENDER_STRESS=${HOLOS_STRESS:-} $root/scripts/test.sh HolosCorpusRender < /dev/null
      while IFS=$'\t' read -r raw _; do
        afconvert -f WAVE -d LEF32@16000 -c 1 $raw ${raw%.raw.wav} && rm $raw
      done < $work/holos-requests.tsv
      rm $work/holos-requests.tsv
    fi
    mv $manifest.part $manifest
  fi
  m=$root/Resources/$model
  [[ -f $m ]] || m=$tinyasr/models/$model
  if [[ ! -f $m ]]; then
    m=$work/models/$model
    [[ -f $m ]] || gunzip -c $tinyasr/models/$model.gz > $m
  fi
  cat $manifest >> $work/all.tsv
  $work/punct $m $root/Resources/silero_vad.onnx $manifest ${(s:|:)modes} >> $work/results.tsv
done < $here/corpus/langs.tsv
rm -f $work/tmp.aiff
python3 -I $here/quality.py $work/all.tsv $work/results.tsv | tee $work/report.txt
