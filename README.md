# Hovir

![Hovir: private AI dictation keyboard for iPhone](docs/promo.png)

On-device dictation and translation for iPhone, with a custom keyboard. Speech is recognized on the
phone; nothing is sent anywhere.

- Dictate in Ukrainian and English (or let Hovir detect the language), in the app or in any app through the
  Hovir keyboard.
- Live Ukrainian ⇄ English translation, phrase by phrase; mistakes fixed by Apple's on-device language model.
- Optional natural voice (Supertonic 3) reads translations aloud, running on the phone's GPU.
- A full keyboard with autocorrect, suggestions and emoji, or a one-button voice keyboard.
- Interface in English and Ukrainian.

[Privacy policy](PRIVACY.md) · Support: [open an issue](https://github.com/everythings-gonna-be-alright/hovir/issues)

## Build

Requirements: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen), an Apple developer team.

```bash
scripts/fetch-onnxruntime.sh   # ONNX Runtime (Microsoft, MIT) into Vendor/
xcodegen generate              # Hovir.xcodeproj from project.yml
open Hovir.xcodeproj
```

`TinyASR.xcframework` and the speech model in `Resources/` are prebuilt from
[tinyasr](https://github.com/dkaraush/tinyasr); to rebuild them, clone tinyasr next to this repository and
run `scripts/build-tinyasr.sh` (needs Rust).

Set your own team in `project.yml` (`DEVELOPMENT_TEAM`) and bundle ids if you build it yourself.

## Licence

Hovir is free software, licensed under the **GNU General Public License v3.0 or later** (see `LICENSE`),
as required by tinyasr, which it is built on.

Third-party components:

| Component | Licence |
|---|---|
| [tinyasr](https://github.com/dkaraush/tinyasr) (speech recognition library and models: Ukrainian/English in the app; Spanish/Italian/Portuguese and French/German downloaded on request) | GPL-3.0-or-later |
| tinylid, part of tinyasr (spoken language identification, for translation between languages of different models) | GPL-3.0-or-later |
| [YODAS v3](https://huggingface.co/datasets/espnet/yodas3) (training data of the speech models) | CC BY 3.0 |
| [Tatoeba](https://tatoeba.org) (sentences the keyboard's next-word suggestions were built from, `Tools/predict`) | CC BY 2.0 FR |
| [Silero VAD](https://github.com/snakers4/silero-vad) | MIT |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | MIT |
| [Supertonic 3](https://huggingface.co/Supertone/supertonic-3) (natural voice model, downloaded on request) | OpenRAIL-M; helper code MIT |

The natural voice model is not part of this repository or the app bundle; the app downloads it from
Hugging Face when the user asks, and its use is subject to the OpenRAIL-M licence's restrictions.

## Privacy

See [PRIVACY.md](PRIVACY.md).
