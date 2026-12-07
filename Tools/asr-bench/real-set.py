"""Builds the real-speech evaluation set: people, not synthetic voices.

  python3 -I Tools/asr-bench/real-set.py WORK_DIR [--per N]

Into WORK_DIR/real/ (16 kHz mono float WAVs) and WORK_DIR/real/manifest-<lang>.tsv (id, lang, path, text, tags):
- FLEURS (google/fleurs, CC BY 4.0): read Wikipedia sentences, studio-ish; uk_ua and en_us dev splits.
- Common Voice 19 (fsicoli/common_voice_19_0, CC0): volunteers on their own phones and laptops; uk and en test splits.
  At most 2 clips per speaker, validated ones only (more up votes than down).
- Our own recordings: WORK_DIR/own/<lang>/<n>.<m4a|wav|caf|mp3> is line n of real-prompts-<lang>.txt (its tags
  and text), read aloud on an iPhone (Voice Memos, any app) and dropped in. See README.md.

N clips per source and language (75 by default), the first in each archive that qualify, no sentence twice. The
archives are streamed and left as soon as there are enough (a few MB of each, not the whole 0.2-1.6 GB). Pinned
revisions, so the set is the same on every run; the audio stays in WORK_DIR (never in the repo: licences, size).
"""
import csv, io, os, subprocess, sys, tarfile, urllib.request

csv.field_size_limit(10**8)
FLEURS = "https://huggingface.co/datasets/google/fleurs/resolve/70bb2e84b976b7e960aa89f1c648e09c59f894dd/data"
CV = "https://huggingface.co/datasets/fsicoli/common_voice_19_0/resolve/590c8abec6cf7c8d06e650f1438e60332a796e11"
SOURCES = [  # (tag, lang, transcripts, archive, name of the source's language)
    ("fleurs", "uk", f"{FLEURS}/uk_ua/dev.tsv", f"{FLEURS}/uk_ua/audio/dev.tar.gz"),
    ("fleurs", "en", f"{FLEURS}/en_us/dev.tsv", f"{FLEURS}/en_us/audio/dev.tar.gz"),
    ("cv", "uk", f"{CV}/transcript/uk/test.tsv", f"{CV}/audio/uk/test/uk_test_0.tar"),
    ("cv", "en", f"{CV}/transcript/en/test.tsv", f"{CV}/audio/en/test/en_test_0.tar"),
]
HERE = os.path.dirname(os.path.abspath(__file__))


def fetch(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "asr-bench"}), timeout=120)


def transcripts(tag, url):
    """file name -> (text, speaker)"""
    text = fetch(url).read().decode("utf-8")
    out = {}
    if tag == "fleurs":  # id, file, raw transcription, normalized, letters, samples, gender (no header)
        for row in csv.reader(io.StringIO(text), delimiter="\t", quoting=csv.QUOTE_NONE):
            if len(row) >= 3:
                out[row[1]] = (" ".join(row[2].split()), row[0])  # speaker unknown: the sentence id stands in
    else:
        for row in csv.DictReader(io.StringIO(text), delimiter="\t", quoting=csv.QUOTE_NONE):
            if int(row["up_votes"] or 0) > int(row["down_votes"] or 0):
                out[row["path"]] = (row["sentence"].strip(), row["client_id"])
    return out


def to_wav(data, suffix, dst, keep):
    """16 kHz float WAV; keep: the original file too (real/orig/<id><suffix>), at its own rate, for comparing ways
    of getting it to 16 kHz (resample.sh: the keyboard's WebKit mic runs at 48 or 24 kHz)"""
    orig = os.path.join(os.path.dirname(dst), "orig", os.path.basename(dst)[:-4] + suffix)
    with open(orig, "wb") as f:
        f.write(data)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEF32@16000", "-c", "1", orig, dst], check=True)
    if not keep:
        os.remove(orig)


def seconds(path):
    return (os.path.getsize(path) - 44) / 4 / 16000


def public(work, per):
    rows = {"uk": [], "en": []}
    for tag, lang, tsv, archive in SOURCES:
        texts = transcripts(tag, tsv)
        got, sentences, speakers = [], set(), {}
        with fetch(archive) as stream, tarfile.open(fileobj=stream, mode="r|*") as tar:
            for member in tar:
                name = os.path.basename(member.name)
                if not member.isfile() or name not in texts:
                    continue
                text, speaker = texts[name]
                if not text or text.lower() in sentences or speakers.get(speaker, 0) >= (1 if tag == "fleurs" else 2):
                    continue
                sid = f"{tag}-{lang}-{len(got) + 1:03d}"
                dst = os.path.join(work, "real", sid + ".wav")
                if not os.path.exists(dst):
                    to_wav(tar.extractfile(member).read(), os.path.splitext(name)[1], dst, keep=tag == "cv")
                if not 1.0 <= seconds(dst) <= 30:
                    os.remove(dst)
                    continue
                sentences.add(text.lower()); speakers[speaker] = speakers.get(speaker, 0) + 1
                got.append((sid, lang, dst, text, tag))
                if len(got) >= per:
                    break
        print(f"{tag} {lang}: {len(got)} clips, {sum(seconds(r[2]) for r in got) / 60:.1f} min", file=sys.stderr)
        rows[lang] += got
    return rows


def own(work, rows):
    for lang in rows:
        prompts = os.path.join(HERE, f"real-prompts-{lang}.txt")
        folder = os.path.join(work, "own", lang)
        if not (os.path.exists(prompts) and os.path.isdir(folder)):
            continue
        lines = [l.rstrip("\n").split("\t", 1) for l in open(prompts, encoding="utf-8")]
        lines = [l for l in lines if len(l) == 2 and not l[0].startswith("#")]
        n = 0
        for f in sorted(os.listdir(folder)):
            stem, ext = os.path.splitext(f)
            if not stem.isdigit() or ext.lower() not in (".m4a", ".wav", ".caf", ".mp3", ".aac") or not 1 <= int(stem) <= len(lines):
                continue
            tags, text = lines[int(stem) - 1]
            sid = f"own-{lang}-{int(stem):03d}"
            dst = os.path.join(work, "real", sid + ".wav")
            src = os.path.join(folder, f)
            subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEF32@16000", "-c", "1", src, dst], check=True)
            with open(src, "rb") as a, open(os.path.join(work, "real", "orig", sid + ext.lower()), "wb") as b:
                b.write(a.read())
            rows[lang].append((sid, lang, dst, text, "own," + tags))
            n += 1
        if n:
            print(f"own {lang}: {n} recordings", file=sys.stderr)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not args:
        sys.exit(__doc__)
    work = args[0]
    per = next((int(a.split("=", 1)[1]) for a in sys.argv if a.startswith("--per=")), 75)
    os.makedirs(os.path.join(work, "real", "orig"), exist_ok=True)
    rows = public(work, per)
    own(work, rows)
    for lang, rs in rows.items():
        with open(os.path.join(work, "real", f"manifest-{lang}.tsv"), "w", encoding="utf-8") as f:
            for r in rs:
                f.write("\t".join(r) + "\n")
    # run.sh's full-pass benchmark (with noise mixed in) reads real/manifest.tsv: every language
    with open(os.path.join(work, "real", "manifest.tsv"), "w", encoding="utf-8") as f:
        for rs in rows.values():
            for r in rs:
                f.write("\t".join(r[:4]) + "\n")


if __name__ == "__main__":
    main()
