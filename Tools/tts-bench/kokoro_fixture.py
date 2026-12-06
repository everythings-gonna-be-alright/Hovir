"""Reference output for KokoroTests (Tests/Fixtures/kokoro.json), from Python's misaki 0.9.4 (pip install
"misaki[en]==0.9.4" transformers; spaCy's en_core_web_sm) with the fallback network of misaki's GitHub version
(Resources/Misaki/us_bart.*): its spelling of words no dictionary has, and the phonemes of whole sentences.
Run: python3 -I Tools/tts-bench/kokoro_fixture.py Tests/Fixtures/kokoro.json"""
import json, os, shutil, sys, tempfile
import torch
from transformers import BartForConditionalGeneration
from misaki import en

class Fallback:
    """misaki's FallbackNetwork (GitHub, fba1236), from the files the app bundles"""
    def __init__(self):
        res = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Resources/Misaki")
        d = tempfile.mkdtemp()
        shutil.copy(f"{res}/us_bart_config.json", f"{d}/config.json")
        shutil.copy(f"{res}/us_bart.safetensors", f"{d}/model.safetensors")
        self.model = BartForConditionalGeneration.from_pretrained(d).eval()
        self.g = {g: i for i, g in enumerate(self.model.config.grapheme_chars)}
        self.p = {i: p for i, p in enumerate(self.model.config.phoneme_chars)}
    def graphemes_to_tokens(self, w): return [1] + [self.g.get(c, 3) for c in w] + [2]
    def tokens_to_phonemes(self, t): return "".join(self.p.get(x, "") for x in t if x > 3)
    def __call__(self, token):
        with torch.no_grad():
            out = self.model.generate(input_ids=torch.tensor([self.graphemes_to_tokens(token.text)]))
        return self.tokens_to_phonemes(out[0].tolist()), 1

net = Fallback()
g2p = en.G2P(trf=False, british=False, fallback=net)

# made-up or rare words (no dictionary has them): the network spells them out
WORDS = ["Hovir", "blorft", "Zelphar", "quintessentially", "snorkelling", "Brexiteer", "frumious", "glimmerish",
         "Tbilisi", "Kyiv", "Zaporizhzhia", "unfriendable", "photobombed", "Kardashian", "doomscrolling", "yeet",
         "Okonkwo", "Nguyen", "Xochitl", "Szczecin", "mansplain", "Wakanda", "crypto", "metaverse"]

def spell(word):
    # as misaki's FallbackNetwork, but up to 50 tokens (generate's default stops at 20, cutting long words)
    ids = torch.tensor([net.graphemes_to_tokens(word)])
    with torch.no_grad():
        out = net.model.generate(input_ids=ids, max_length=50)
    return net.tokens_to_phonemes(out[0].tolist())

SENTENCES = [
    "Hello there.",
    "Tomorrow at nine I have a meeting with the sales team, and then lunch with an old friend.",
    "The city council approved the new budget on Tuesday, after a debate that lasted almost four hours.",
    "Under the plan, spending on public transport will rise by 12 percent.",
    "\"We listened to people,\" the mayor said.",
    "Critics, however, warned that the money may not last beyond 2027.",
    "She read the book that I had read last year.",
    "I live in London, but I'd like to live by the sea.",
    "The wind was too strong to wind the sail.",
    "Please record the record in the log.",
    "It costs $4.50, or about three euros.",
    "Dr. Smith arrived at 7:30 a.m. on March 3rd.",
    "Why don't you come with us?",
    "The quick brown fox jumps over the lazy dog!",
    "Scientists at NASA found water on Mars in 2015.",
]

json.dump({"words": {w: spell(w) for w in WORDS},
           "sentences": {s: g2p(s)[0] for s in SENTENCES}},
          open(sys.argv[1], "w"), ensure_ascii=False, indent=1)
