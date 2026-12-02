# Hovir — notes for agents

On-device dictation, translation and reading aloud for iPhone (Ukrainian and English), with a custom keyboard.
SwiftUI, iOS 18+ (Liquid Glass on iOS 26). Nothing leaves the phone: no analytics, no telemetry, no accounts.

## Layout

| Path | What |
|---|---|
| `App/Dictation/` | the Dictate screen, `DictationService` (mic session, Live Activity), `Recognizer` (tinyasr), live translation |
| `App/Listen/` | the player (`ListenView`), `ReadingSession` (paragraphs, seeking), `ListeningQueue` + `NowPlaying` (queue, mini player), page fetching and article extraction, background playback |
| `App/Voice/` | the natural voice (Supertonic, ONNX Runtime via `OnnxSession.mm`), `Holos/` (Ukrainian voice + text front end: numbers, stress, IPA) |
| `App/History/` | `HistoryStore` (JSON in Documents), the list, entry and conversation details |
| `App/Incoming/` | what the share sheet hands over (`Incoming`, `FileTranscriber`), media reading |
| `App/Settings/`, `App/Onboarding/`, `App/Writing/` | settings pages, the welcome tour, Apple Intelligence rewrite / proofreading |
| `Keyboard/` | the keyboard extension: `KeyboardViewController` + `KeyboardModel`, views (`KeyboardView`, `FullKeyboard`, `EmojiPage`, `KeyParts`), touch handling, `WebEngine` + `Web/engine.html` (mic and recognition in WebKit) |
| `Shared/` | code in the app and the extensions: `Bridge` (App Group state), `Speaker`, theme, glass helpers, `SharedInbox` |
| `Share/`, `Widgets/`, `Intents/`, `LiveActivity/` | share extension, widgets, App Intents, Live Activity |
| `Tests/` | Swift Testing, hosted in the app (`HovirTests`); fixtures in `Tests/Fixtures/` |
| `Tools/asr-bench/` | tinyasr decoder benchmark (greedy vs beam, noise) — see its README |
| `project.yml` | XcodeGen spec: the source of truth for the Xcode project |

## Commands

- `scripts/test.sh [Suite …]` — unit tests in the simulator; name the suites of the feature you touched
  (e.g. `scripts/test.sh ListeningQueueTests ReadingSessionTests`). The whole suite only when asked.
- `scripts/install-device.sh [ENV=VALUE …]` — Debug build on the connected iPhone, optionally launched with env.
- `scripts/release.sh` — archive + upload to App Store Connect (bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`
  in `project.yml` first; Xcode must be signed in).
- `scripts/build-sim.sh` — full simulator build including tinyasr.
- **After adding, moving or deleting files: `xcodegen -q`** (the project is generated; never edit it by hand).

## Debug launch switches (Debug builds only)

Set as environment variables (simulator: `SIMCTL_CHILD_NAME=value xcrun simctl launch …`; device:
`scripts/install-device.sh NAME=value`). Use them to reach a screen and screenshot it instead of tapping.

| Variable | Does |
|---|---|
| `HOVIR_LISTEN=https://…` | opens the player on that page |
| `HOVIR_LISTEN_TEXT="a|||b"` | plays text as if shared; several texts split by `|||` go to the queue |
| `HOVIR_MINI=1` | then minimises the player (mini player above the tab bar) |
| `HOVIR_TOUR=1` | shows the welcome tour from its first page (and resets it) |
| `HOVIR_ONBOARD_STEP=n`, `HOVIR_ONBOARD_KB=1`, `HOVIR_ONBOARD_NOKB=1`, `HOVIR_VOICE_OFFER=1` | a tour page, keyboard added or not, voice not yet downloaded |
| `HOVIR_REWRITE="text"` | the Rewrite screen on that text |
| `HOVIR_TRANSCRIBE=/path` | transcribes that audio file |
| `HOVIR_TAB=…`, `HOVIR_DEMO_HISTORY`, `HOVIR_DEMO_FEED`, `HOVIR_HISTORY_SELECT`, `HOVIR_LIGHT_LIVE=0.6`, `HOVIR_FAKE_TOGGLE`, `HOVIR_KB_PREVIEW` | screenshots: tab, demo content, states |
| `HOVIR_TEST_WAV`, `HOVIR_TTS_TEST`, `HOVIR_TTS_MAXLEN`, `HOVIR_MEMLOG`, `HOVIR_WEBMIC_BENCH`, `HOVIR_ORT_TELEMETRY_AB` | diagnostics: audio through the recognizer, voice tests, memory log, keyboard mic benchmark, telemetry A/B |

Logs: the keyboard writes `kb-timing.log` to the App Group; the app copies it to its Documents on launch
(`xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.mju5bgnrys.hovir --source Documents/kb-timing.log …`).

## Working rules (from the owner)

- Tests: write them first for new logic (pure, injectable: see `ListeningQueue(file:)`, `ReadingSession` with
  `FakeVoice`). Run only the suites of the change; the whole suite only when asked.
- Ask before long on-device runs (they occupy the phone) and before screenshotting the phone; the simulator is free.
- Don't push to GitHub or upload a build unless asked. Don't commit secrets.
- UI: Liquid Glass (`.glass`, `GlassGroup`, `bottomBar`, `softScrollEdge` in `Shared/Glass.swift`), the app's
  colours (`Color.brand` blue, `Color.accent` yellow, History's kind colours). Plain boxes, no red badges, no
  hiding things behind icons when scrolling works. Every user-facing string gets a Ukrainian translation in
  the `.xcstrings` catalog (keep its formatting: `json.dumps(…, ensure_ascii=False, indent=2)`).
- Privacy is a feature: no network requests except what the user starts (a shared page, a voice download).
  ONNX Runtime's telemetry is switched off in `OnnxSession.mm`; keep it that way.

## Gotchas

- The keyboard extension can't record: its mic and tinyasr run in WebKit's process (`Keyboard/Web/engine.html`,
  WebAssembly). Keep WebKit's audio suspended while idle, or iOS shows Hovir as playing audio.
- An open app mic session shows a Live Activity; `DictationService` ends idle sessions 5 s after going to the
  background. Don't keep sessions open "for the keyboard".
- Natural voice runs on the CPU (GPU work is refused in the background, and memory: the app is killed above
  ~1.6 GB). Long text is chunked (`Supertonic` chunks of ≤ 500 characters).
- tinyasr decoding, app and keyboard alike: beam 4 for the final text, and when an utterance comes back with no
  words, its audio decoded again greedily (`Recognizer`, `Keyboard/Web/engine.html`). Beam 4 alone loses whole
  phrases in heavy noise; this combination was best clean and in noise (`Tools/asr-bench`). Re-run the benchmark
  before changing it; `RecognizerTests` guards the fallback.
- Swift strings are graphemes; Python ports (`App/Voice/Holos`) compare code points (`unicodeScalars`, NSString).
