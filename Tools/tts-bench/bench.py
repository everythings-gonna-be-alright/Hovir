"""HolosTTS commas: how often the Ukrainian voice turns a comma into a question, and what capping the pitch does.

Runs the voice up to its pitch (encoder -> prosody) once per sentence and voice, caches it, then scores each pitch
rule on the same contours. See README.md.

    python bench.py                    # baseline + the grid, table on stdout
    python bench.py --render out/      # also writes before/after WAVs of the worst commas with the chosen rule
"""
import argparse, json, os, subprocess, sys, tempfile
from pathlib import Path

import numpy as np
import onnxruntime as ort

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
DEFAULT_MODEL = Path.home() / ".cache/huggingface/hub/models--patriotyk--HolosTTS/snapshots/5d40fbaa99e55ebd3359a161bc86728ffdbd5c5f/onnx"
PUNCT = ",.?!:;"


# --- data ---------------------------------------------------------------------------------------------------------

def phonemize(lines):
    """The app's own transcriber (App/Voice/Holos/UkrainianIPA.swift), compiled alone."""
    exe = Path(tempfile.gettempdir()) / "hovir-phonemize"
    src = [REPO / "App/Voice/Holos/UkrainianIPA.swift", HERE / "phonemize.swift"]
    if not exe.exists() or any(s.stat().st_mtime > exe.stat().st_mtime for s in src):
        subprocess.run(["swiftc", "-O", "-parse-as-library", *map(str, src), "-o", str(exe)], check=True)
    out = subprocess.run([str(exe)], input="\n".join(lines) + "\n", capture_output=True, text=True, check=True)
    return out.stdout.splitlines()


def sentences():
    """(set, text, ipa): 220 news sentences from the app's tests (N), and questions (Q) / comma sentences (C)."""
    out = [("N", x["text"], x["ipa"]) for x in json.load(open(REPO / "Tests/Fixtures/uk-phonemes-golden.json"))]
    rows = [l.rstrip("\n").split("\t") for l in open(HERE / "sentences.txt", encoding="utf-8") if l.strip() and not l.startswith("#")]
    for (kind, text), ipa in zip(rows, phonemize([t for _, t in rows])):
        out.append((kind, text, ipa))
    return out


# --- the voice, up to its pitch -----------------------------------------------------------------------------------

class Holos:
    def __init__(self, model_dir):
        self.dir = Path(model_dir)
        m = json.load(open(self.dir / "holos_onnx.json"))
        self.rate = m["sample_rate"]
        self.vocab = {}
        for i, n in enumerate(m["vocab"]):
            self.vocab.setdefault(n, i)
        so = ort.SessionOptions(); so.log_severity_level = 3
        self.enc = ort.InferenceSession(str(self.dir / "encoder.onnx"), so)
        self.pro = ort.InferenceSession(str(self.dir / "prosody.onnx"), so)
        self.dec = None
        self.voices = json.load(open(REPO / "Resources/holos_voices.json"))

    def prosody(self, ipa, voice):
        """As HolosTTS.synthesize: tokens (unknown characters dropped) -> durations, f0, energy."""
        chars = [c for c in ipa if c in self.vocab]
        toks = np.array([[0] + [self.vocab[c] for c in chars] + [0]], np.int64)
        v = np.array([self.voices[voice]], np.float32)
        e = dict(zip([o.name for o in self.enc.get_outputs()],
                     self.enc.run(None, {"tokens": toks, "voice": v, "speed": np.array([1.0], np.float32)})))
        d = e["durations"].reshape(-1)
        f2t = np.repeat(np.arange(len(d)), d).astype(np.int64)
        p = dict(zip([o.name for o in self.pro.get_outputs()],
                     self.pro.run(None, {"prosodic_tokens": e["prosodic_tokens"], "frame_to_token": f2t, "voice": v})))
        f0 = p["f0"].reshape(-1)
        # the pitch has two values per frame (12.5 ms each): f2t here maps each pitch value to its token
        per = len(f0) // len(f2t)
        assert per * len(f2t) == len(f0), (len(f0), len(f2t))
        return dict(chars=["^"] + chars + ["$"], f2t=np.repeat(f2t, per), frames=f2t, f0=f0, energy=p["energy"], enc=e, voice=v)

    def audio(self, r, f0):
        if self.dec is None:
            so = ort.SessionOptions(); so.log_severity_level = 3
            self.dec = ort.InferenceSession(str(self.dir / "decoder.onnx"), so)
        a = dict(zip([o.name for o in self.dec.get_outputs()], self.dec.run(None, {
            "acoustic_tokens": r["enc"]["acoustic_tokens"], "frame_to_token": r["frames"],
            "f0": f0.reshape(1, -1).astype(np.float32), "energy": r["energy"], "voice": r["voice"]})))
        return a["audio"].reshape(-1)[: int(a["audio_lengths"].reshape(-1)[0])]


# --- pitch rules (the candidates; the chosen one is ported to HolosTTS.capCommaRises) -----------------------------

VOICED = 30.0  # Hz: below is unvoiced (the model writes ~0 there)
LEVEL = 80     # pitch values (12.5 ms each): the speaker's level is taken over the second before a word
MIN_VOICED = 12  # pitch values (150 ms): less voice than that in a word is too little to judge


def word_before(chars, f2t, i):
    """Pitch values of the word that ends at token i (a punctuation mark), the mark's own included."""
    j = i - 1
    while j > 0 and chars[j] != " ":
        j -= 1
    return np.where((f2t > j) & (f2t <= i))[0]


def in_question(chars, i):
    """The comma at i belongs to a question: the first sentence end after it is a question mark."""
    for c in chars[i + 1:]:
        if c in ".!?…":
            return c == "?"
    return False


def cap_rule(cap, keep, ref="start", questions=True):
    """The word before each comma: pitch above `ref` + cap semitones keeps only `keep` of the excess.
    questions=False: commas inside a question are left alone (their rise may be all that makes it a question)."""
    def apply(chars, f2t, f0):
        f0 = f0.copy()
        for i, c in enumerate(chars):
            if c != "," or (not questions and in_question(chars, i)):
                continue
            frames = word_before(chars, f2t, i)
            voiced = frames[f0[frames] > VOICED]
            if len(voiced) < MIN_VOICED:
                continue
            if ref == "start":      # the word's own first half (before the rise)
                base = np.median(f0[voiced[: len(voiced) // 2]])
            else:                   # the speaker's level over the second before the word
                before = np.arange(max(0, frames[0] - LEVEL), frames[0])
                lv = f0[before][f0[before] > VOICED]
                base = np.median(lv) if len(lv) >= MIN_VOICED else np.median(f0[voiced[: len(voiced) // 2]])
            s = 12 * np.log2(f0[voiced] / base)
            s = np.where(s > cap, cap + (s - cap) * keep, s)
            f0[voiced] = base * 2 ** (s / 12)
        return f0
    return apply


# --- scores -------------------------------------------------------------------------------------------------------

def st(a, b):
    return 12 * np.log2(a / b)


def rises(chars, f2t, f0, mark):
    """Per `mark`: how far the end of the word before it rises (semitones), two ways:
    tail: its last quarter against its own median; level: its peak against the speaker's level in the second before."""
    out = []
    for i, c in enumerate(chars):
        if c != mark:
            continue
        frames = word_before(chars, f2t, i)
        vf = f0[frames][f0[frames] > VOICED]
        if len(vf) < MIN_VOICED:
            continue
        tail = float(st(np.mean(vf[-max(3, len(vf) // 4):]), np.median(vf)))
        before = np.arange(max(0, frames[0] - LEVEL), frames[0])
        lv = f0[before][f0[before] > VOICED]
        level = float(st(np.max(vf[len(vf) // 2:]), np.median(lv))) if len(lv) >= MIN_VOICED else tail
        out.append((tail, level))
    return out


def badness(r):
    """How question-like the sentence's worst comma is: semitones over either threshold (tail 3, level 4)."""
    return max([max(t - 3, l - 4) for t, l in rises(r["chars"], r["f2t"], r["f0"], ",")] or [-99])


def jumps(f0):
    """Largest pitch step between neighbouring voiced frames (semitones): a rule must not add clicks or yelps."""
    v = f0 > VOICED
    both = v[1:] & v[:-1]
    d = np.abs(st(f0[1:][both], f0[:-1][both]))
    return float(d.max()) if len(d) else 0.0


def range_st(f0):
    """The sentence's pitch range: spread of its voiced frames in semitones (flatter speech: smaller)."""
    vf = f0[f0 > VOICED]
    return float(np.std(st(vf, np.median(vf)))) if len(vf) > 10 else 0.0


def shape(f0):
    """Voiced pitch in semitones over the sentence's median."""
    vf = f0[f0 > VOICED]
    return st(vf, np.median(vf)) if len(vf) else np.zeros(1)


def question_cues(r, f0, twin_f0):
    """What makes it sound like a question: the question against the same words said as a statement (? -> .).
    peak: how much higher the sentence's top pitch goes (95th percentile); end: how much higher its last word is."""
    def end(rec, f):
        last = next((i for i in range(len(rec["chars"]) - 1, 0, -1) if rec["chars"][i] in "?."), len(rec["chars"]) - 1)
        w = word_before(rec["chars"], rec["f2t"], last)
        v = f[w][f[w] > VOICED]
        return float(np.mean(st(v, np.median(f[f > VOICED])))) if len(v) else 0.0
    peak = float(np.percentile(shape(f0), 95) - np.percentile(shape(twin_f0), 95))
    return peak, end(r, f0) - end(r["twin"], twin_f0)


def score(cache, rule):
    """Commas are scored on statements (N, C, L); questions (Q) on whether they still sound like questions."""
    apply = (lambda r, f: rule(r["chars"], r["f2t"], f)) if rule else (lambda r, f: f)
    comma_tail, comma_level, jump_added, flat = [], [], [], []
    per_set = {}
    q_changed, q_peak, q_end, q_peak0, q_end0, q_drop, q_commas = [], [], [], [], [], [], []
    for r in cache:
        f0 = apply(r, r["f0"])
        jump_added.append(jumps(f0) - jumps(r["f0"]))
        base = range_st(r["f0"])
        if base > 0:
            flat.append(range_st(f0) / base)
        if r["kind"] == "Q":
            twin = apply(r["twin"], r["twin"]["f0"])
            p0, e0 = question_cues(r, r["f0"], r["twin"]["f0"])
            p1, e1 = question_cues(r, f0, twin)
            q_peak0.append(p0); q_end0.append(e0); q_peak.append(p1); q_end.append(e1)
            q_changed.append(not np.array_equal(f0, r["f0"]))
            q_drop.append(float(np.percentile(shape(r["f0"]), 95) - np.percentile(shape(f0), 95)))
            q_commas.extend(t > 3 or l > 4 for t, l in rises(r["chars"], r["f2t"], f0, ","))
            continue
        rs = rises(r["chars"], r["f2t"], f0, ",")
        comma_tail += [t for t, _ in rs]
        comma_level += [l for _, l in rs]
        per_set.setdefault(r["kind"], []).extend(t > 3 or l > 4 for t, l in rs)
    ct, cl = np.array(comma_tail), np.array(comma_level)
    return {
        "commas": len(ct),
        "QUESTION-LIKE % (either)": 100 * float(np.mean((ct > 3) | (cl > 4))),
        **{f"{k} question-like %": 100 * float(np.mean(v)) for k, v in sorted(per_set.items()) if v},
        "tail max": float(ct.max()),
        "continuation % (tail 0.5..3)": 100 * float(np.mean((ct > 0.5) & (ct <= 3))),
        "Q changed %": 100 * float(np.mean(q_changed)),
        "Q commas rising %": 100 * float(np.mean(q_commas)) if q_commas else 0.0,
        "Q peak cue st": float(np.mean(q_peak)), "Q peak cue (none)": float(np.mean(q_peak0)),
        "Q end cue st": float(np.mean(q_end)), "Q end cue (none)": float(np.mean(q_end0)),
        "Q top drop max st": float(max(q_drop)),
        "pitch range kept %": 100 * float(np.mean(flat)),
        "jump added max st": float(max(jump_added)),
    }


# --- main ---------------------------------------------------------------------------------------------------------

RULES = {"none": None}
for cap in (1.0, 1.5, 2.0, 2.5, 3.0):
    for keep in (0.0, 0.25, 0.5):
        RULES[f"cap {cap} keep {keep}"] = cap_rule(cap, keep)
for cap in (2.0, 3.0, 4.0):
    RULES[f"cap {cap} keep 0.25 vs level"] = cap_rule(cap, 0.25, ref="level")


def both(start_cap, level_cap, keep, questions=True):
    """Against the word's start, then against the speaker's level before it."""
    a, b = cap_rule(start_cap, keep, questions=questions), cap_rule(level_cap, keep, ref="level", questions=questions)
    return lambda chars, f2t, f0: b(chars, f2t, a(chars, f2t, f0))


for start_cap, level_cap in ((2.0, 3.0), (2.0, 4.0), (2.5, 3.0), (2.5, 4.0), (3.0, 4.0)):
    RULES[f"both {start_cap}/{level_cap} keep 0.25"] = both(start_cap, level_cap, 0.25)
RULES["both 2.5/3.0 keep 0.25, not in questions"] = both(2.5, 3.0, 0.25, questions=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default=os.environ.get("HOLOS_MODEL", DEFAULT_MODEL))
    ap.add_argument("--voices", default="male,female")
    ap.add_argument("--render", help="write before/after WAVs of the worst commas here, with --rule")
    ap.add_argument("--rule", default="both 2.5/3.0 keep 0.25, not in questions")
    ap.add_argument("--export-fixture", help="write the worst contours, before and after --rule, for the app's test")
    a = ap.parse_args()

    holos = Holos(a.model)
    data = sentences()
    cache = []
    for voice in a.voices.split(","):
        for kind, text, ipa in data:
            r = holos.prosody(ipa, voice)
            r.update(kind=kind, text=text, ipa=ipa, voice_name=voice)
            if kind == "Q":   # the same words as a statement: what the question adds
                r["twin"] = holos.prosody(ipa.replace("?", "."), voice)
            cache.append(r)
    print(f"{len(data)} sentences x {len(a.voices.split(','))} voices", file=sys.stderr)

    rows = [(name, score(cache, rule)) for name, rule in RULES.items()]
    keys = list(rows[0][1])
    print("rule".ljust(30) + "".join(k[:26].rjust(28) for k in keys))
    for name, s in rows:
        print(name.ljust(30) + "".join((f"{s[k]:.1f}" if isinstance(s[k], float) else str(s[k])).rjust(28) for k in keys))

    if a.export_fixture:
        rule = RULES[a.rule]
        worst = sorted(((badness(r), k) for k, r in enumerate(cache)), reverse=True)[:4]
        # and a question, which must come back unchanged
        # and a question whose comma rises (the rule must leave it), and one without a comma
        qs = [k for k, r in enumerate(cache) if r["kind"] == "Q" and "," in r["chars"]]
        worst.append((0, max(qs, key=lambda k: max(t for t, _ in rises(cache[k]["chars"], cache[k]["f2t"], cache[k]["f0"], ",")) if rises(cache[k]["chars"], cache[k]["f2t"], cache[k]["f0"], ",") else -99)))
        worst.append((0, next(k for k, r in enumerate(cache) if r["kind"] == "Q" and "," not in r["chars"])))
        cases = [dict(text=cache[k]["text"], symbols=cache[k]["chars"], valueToToken=cache[k]["f2t"].tolist(),
                      f0=[round(float(x), 4) for x in cache[k]["f0"]],
                      expected=[round(float(x), 4) for x in rule(cache[k]["chars"], cache[k]["f2t"], cache[k]["f0"].astype(np.float64))])
                 for _, k in worst]
        json.dump(cases, open(a.export_fixture, "w"), ensure_ascii=False)
        print(f"{len(cases)} contours -> {a.export_fixture}", file=sys.stderr)

    if a.render:
        import wave
        out = Path(a.render); out.mkdir(parents=True, exist_ok=True)
        rule = RULES[a.rule]
        worst = sorted(((badness(r), k) for k, r in enumerate(cache)), reverse=True)[:8]
        for _, k in worst:
            r = cache[k]
            pcm = np.concatenate([holos.audio(r, r["f0"]), np.zeros(holos.rate // 2, np.float32),
                                  holos.audio(r, rule(r["chars"], r["f2t"], r["f0"]))])
            with wave.open(str(out / f"{r['voice_name']}-{k}.wav"), "wb") as w:
                w.setnchannels(1); w.setsampwidth(2); w.setframerate(holos.rate)
                w.writeframes((np.clip(pcm, -1, 1) * 32767).astype(np.int16).tobytes())
            print(f"{r['voice_name']}-{k}.wav  {r['text']}", file=sys.stderr)


if __name__ == "__main__":
    main()
