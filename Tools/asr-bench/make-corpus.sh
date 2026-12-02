#!/bin/zsh
# Speaks the test phrases with macOS voices into 16 kHz mono float WAVs, and writes the manifest (id, language,
# file, reference text). Also a "babble" track (several voices talking at once, other sentences) used as noise.
# Usage: ./make-corpus.sh OUT_DIR
set -e
out=${1:?output directory}
mkdir -p $out/clean
here=${0:A:h}
manifest=$out/manifest.tsv
: > $manifest
speak() {  # voice rate text file
  say -v "$1" -r $2 -o $out/tmp.aiff -- "$3"
  afconvert -f WAVE -d LEF32@16000 -c 1 $out/tmp.aiff $4
}
i=0
while IFS= read -r line; do
  [[ -z $line ]] && continue
  i=$((i + 1))
  for rate in 170 220; do
    f=$out/clean/uk-$i-lesya-$rate.wav
    speak Lesya $rate "$line" $f
    print -r -- "uk-$i-lesya-$rate	uk	$f	$line" >> $manifest
  done
done < $here/phrases-uk.txt
i=0
while IFS= read -r line; do
  [[ -z $line ]] && continue
  i=$((i + 1))
  for voice in Samantha Daniel Karen; do
    f=$out/clean/en-$i-${voice:l}.wav
    speak $voice 190 "$line" $f
    print -r -- "en-$i-${voice:l}	en	$f	$line" >> $manifest
  done
done < $here/phrases-en.txt
# babble: three voices reading other text, mixed later (by bench) into one noise track
speak Moira 200 "The weather report says it will rain all week, so the market moved inside the old station, where people sell vegetables, books and second hand clothes, and children run between the stalls." $out/babble1.wav
speak Tessa 185 "Our neighbours have a small garden with apple trees and a wooden bench, and every summer they invite everyone from the street for tea, cakes and long conversations about nothing in particular." $out/babble2.wav
speak Lesya 200 "Вчора ми довго гуляли парком, говорили про подорожі, про нові книжки, про те, як змінилося місто за останні роки, і не помітили, як настав вечір." $out/babble3.wav
rm -f $out/tmp.aiff
echo "$(wc -l < $manifest) samples in $manifest"
