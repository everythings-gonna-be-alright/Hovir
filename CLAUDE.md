# Hovir — notes for agents

Tooling (tests, coverage, App Store screenshots in every language, App Store Connect): `AGENTS.md`.

On-device dictation, translation and reading aloud for iPhone (Ukrainian and English), with a custom keyboard.
SwiftUI, iOS 18+ (Liquid Glass on iOS 26). Nothing leaves the phone: no analytics, no telemetry, no accounts.

## Layout

| Path | What |
|---|---|
| `App/Dictation/` | the Dictate screen, `DictationService` (mic session, Live Activity), `Recognizer` (tinyasr), live translation |
| `App/Listen/` | the player (`ListenView`), `ReadingSession` (paragraphs, seeking), `ListeningQueue` + `NowPlaying` (queue, mini player), page fetching and article extraction, background playback |
| `App/Voice/` | the natural voice (Supertonic, ONNX Runtime via `OnnxSession.mm`), `Holos/` (Ukrainian voice + text front end: numbers, stress, IPA), `Kokoro/` (English voice; `Misaki/`: misaki's pronunciation, vendored from MisakiSwift) |
| `App/History/` | `HistoryStore` (JSON in Documents), the list, entry and conversation details |
| `App/Incoming/` | what the share sheet hands over (`Incoming`, `FileTranscriber`), media reading |
| `App/Settings/`, `App/Onboarding/`, `App/Writing/` | settings pages, the welcome tour, Apple Intelligence rewrite / proofreading |
| `Keyboard/` | the keyboard extension: `KeyboardViewController` + `KeyboardModel`, views (`KeyboardView`, `FullKeyboard`, `EmojiPage`, `KeyParts`), touch handling, `WebEngine` + `Web/engine.html` (mic and recognition in WebKit) |
| `Shared/` | code in the app and the extensions: `Bridge` (App Group state), `Speaker`, theme, glass helpers, `SharedInbox` |
| `Share/`, `Widgets/`, `Intents/`, `LiveActivity/` | share extension, widgets, App Intents, Live Activity |
| `Tests/` | Swift Testing, hosted in the app (`HovirTests`); fixtures in `Tests/Fixtures/` |
| `Tools/asr-bench/` | tinyasr benchmarks: decoder (greedy vs beam, noise), punctuation at pauses (`punct.sh`), long sentences by kind of word (`quality.sh`, `corpus/`) — see its README |
| `Tools/predict/` | the keyboard's next-word models (`build.py`: from Tatoeba's sentences, CC BY 2.0 FR, into `Resources/NextWord/`; scores each on held-out sentences) |
| `Tools/tts-bench/` | Ukrainian voice: question-like commas, the pitch cap the app applies (`CommaIntonation`) — see its README |
| `Tools/appstore/` | App Store Connect through its API (key in `~/.appstoreconnect/`): tips, store listing, screenshots (`capture-shots.sh` → `frame-shots.py` → `asc_screenshots.py`), tip images |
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
| `HOVIR_QUEUE=6` | then opens the queue list after 6 s |
| `HOVIR_LISTEN_MEMO=/path` (+ `HOVIR_MEMO_TEXT="…"`) | opens the player on that audio as a recording kept with its text |
| `HOVIR_TOUR=1` | shows the welcome tour from its first page (and resets it) |
| `HOVIR_SKIP_TOUR=1` | as if the tour was done (a fresh install: to measure or screenshot the app itself) |
| `HOVIR_ONBOARD_STEP=n`, `HOVIR_ONBOARD_KB=1`, `HOVIR_ONBOARD_NOKB=1`, `HOVIR_VOICE_OFFER=1` | a tour page, keyboard added or not (`NOKB` also turns Settings' setup card amber), voice not yet downloaded |
| `HOVIR_REGION=US` | the tour as in that country: its voices page (every voice: Ukrainian, English, the Natural Voice for other languages) ticks the ones for it (US: English; UA, or Ukrainian on the iPhone: Ukrainian; another language the Natural Voice reads: that one) |
| `HOVIR_DOWNLOAD_MODEL=en-es-it-pt` / `fr-de` | downloads that language group's speech model |
| `HOVIR_PAIRS=1` | opens the translation languages sheet |
| `HOVIR_TAB_LATER=settings` / `=history` | switches to that tab 4 s after launch, as a tap would (a first opening, to record) |
| `HOVIR_TABS=settings,dictate,settings` | through those tabs, 2 s apart, from 4 s after launch (switches to record or screenshot) |
| `HOVIR_TAB=settings HOVIR_SETTINGS=translation` / `=keyboard` / `=voice` / `=dictation` / `=history` / `=memos` | opens that Settings page (`=about`: the main page scrolled to its bottom; `=pronunciation`: Voice › Pronunciation with a word typed in and one reading listed) |
| `HOVIR_TEST_WAV=/path` + `HOVIR_AUTOSTART=1` | presses the mic by itself; the file plays in as the mic, in real time |
| `HOVIR_AUTOSTART=memo` | holds the mic by itself: a voice memo (the Voice Memo badge) |
| `HOVIR_DOWNLOAD_VOICES=1` / `=fail` | starts the Ukrainian voice download (the download island at the top) / shows it failed |
| `HOVIR_REWRITE="text"` | the Rewrite screen on that text |
| `HOVIR_TAB=settings HOVIR_TIPS_DEMO=1` | Support Hovir drawn with its prices without a store (the App Review screenshot) |
| `HOVIR_TIPPED=0` / `=1` | the tip card as never tipped (the pitch, its sparkles) / thanked (the gift's image; `=small` / `=medium`: the coffee's, the cake's) |
| `HOVIR_CELEBRATE=0` / `=1` / `=2` (with `HOVIR_TIPS_DEMO`, `HOVIR_TIPPED=0`, Settings' main page scrolled to the card) | 3 s after launch, as if that tip (coffee, cake, gift) went through: the thank-you burst |
| `HOVIR_SHOTS=1` (`=empty`), `HOVIR_DEMO_LANG=es` | App Store screenshots: no setup card or keyboard check (`empty`: a fresh main screen), the language button in that language |
| `HOVIR_DEMO_FEED`, `HOVIR_DEMO_HISTORY`, `HOVIR_LISTEN_ARTICLE` = `en`/`uk`/`es`/`it`/`pt`/`fr`/`de` | the sample conversation, History and article in that language (`App/Debug/DemoContent.swift`) |
| `HOVIR_TRANSCRIBE=/path` | transcribes that audio file |
| `HOVIR_FAKE_FOLD=1` (`=across`) | a pretend fold down the middle (across the screen), drawn in orange: what keeps off it on iPhone Duo's inner screen, which the simulator can't unfold; try it on an iPad simulator |
| `HOVIR_MEMORY_WARNING=5`, `HOVIR_MEMORY_TEST=1` | a real UIKit memory warning after 5 s / reads a line, warns, reads again, logs the footprint ("Hovir memtest") |
| `HOVIR_AUDIO_RESET=5` | after 5 s, iOS's "audio service restarted" notification, then dictation / the player started again (logs "Hovir audioreset") |
| `HOVIR_DAYPART=morning` / `day` / `evening` / `night` | the main screen as at that time of day (its light and greeting; `DayPart`) |
| `HOVIR_PROMPT=3` | the main screen's big line is the time of day's third prompt (`HomePrompts.pool`; with `HOVIR_DAYPART`) |
| `HOVIR_HOME_FACT=2` (with `HOVIR_DEMO_HISTORY`) | the main screen's line shows the second fact from History in place of the greeting (`HomeFacts`) |
| `HOVIR_HISTORY_RANGE=today` / `week` / `month` / `custom` | History's date filter on (`custom`: its sheet open) |
| `HOVIR_HISTORY_DELETE=5` (with `HOVIR_DEMO_HISTORY`) | deletes the second entry after 5 s, as a swipe would (its animation, the Undo bar) |
| `HOVIR_HISTORY_LOOK=glass` / `grouped` / `plain` | History's list drawn another way, for comparing designs (`HistoryLook`) |
| `HOVIR_HISTORY_STACK=4` (with `HOVIR_DEMO_HISTORY`) | opens the first day's stack after 4 s, as a tap would (`HOVIR_HISTORY_STACK_CLOSE=2`: folds it back 2 s later) |
| `HOVIR_HISTORY_SWIPE=left` / `=right` (with `HOVIR_DEMO_HISTORY`) | swipes the first card that can open on its buttons after 5 s (Delete / Listen, Up Next, Copy) |
| `HOVIR_HISTORY_SEARCH=2` | taps History's search field after 2 s (the keyboard, Cancel in Select's place) |
| `HOVIR_HISTORY_GROUPS=1` (with `HOVIR_DEMO_HISTORY`) | two sample groups, Work and Ideas, holding the first entries (never saved) |
| `HOVIR_KB_PREVIEW=1 HOVIR_KB_STATE=recording` / `=finishing` | the keyboard drawn recording (a voice-like level) / finishing a message, in the preview field (a file in the App Group; launch the preview once without it to clear) |
| `HOVIR_KB_PREVIEW=1 HOVIR_KEYS=classic` / `=glass` | the keyboards' keys flat (the default) / Liquid Glass, a style not offered in Settings (it stays set) |
| `HOVIR_TAB=…`, `HOVIR_DEMO_HISTORY`, `HOVIR_DEMO_FEED`, `HOVIR_HISTORY_SELECT`, `HOVIR_LIGHT_LIVE=0.6`, `HOVIR_FAKE_TOGGLE`, `HOVIR_KB_PREVIEW` | screenshots: tab, demo content, states |
| `HOVIR_TEST_WAV`, `HOVIR_TTS_TEST`, `HOVIR_TTS_MAXLEN`, `HOVIR_MEMLOG`, `HOVIR_WEBMIC_BENCH` (`=cold`: a fresh page's first press), `HOVIR_SESSION_TEST=1`, `HOVIR_ORT_TELEMETRY_AB`, `HOVIR_SHADES=0` | diagnostics: audio through the recognizer, voice tests, memory log, keyboard mic benchmarks, whether the app's mic session leaves another app's music playing (`Documents/session-music.log`), telemetry A/B, the main screen's blue drift off (to measure its cost) |

Logs: the keyboard writes `kb-timing.log` to the App Group; the app copies it to its Documents on launch
(`xcrun devicectl device copy from --domain-type appDataContainer --domain-identifier com.mju5bgnrys.hovir --source Documents/kb-timing.log …`).

## Working rules (from the owner)

- Tests: write them first for new logic (pure, injectable: see `ListeningQueue(file:)`, `ReadingSession` with
  `FakeVoice`). Run only the suites of the change; the whole suite only when asked.
- Ask before long on-device runs (they occupy the phone) and before screenshotting the phone; the simulator is free.
- Don't push to GitHub or upload a build unless asked. Don't commit secrets.
- UI: Liquid Glass (`.glass`, `GlassGroup`, `bottomBar`, `softScrollEdge` in `Shared/Glass.swift`), the app's
  colours (`Color.brand` blue, `Color.accent` yellow, History's kind colours). Plain boxes, no red badges, no
  hiding things behind icons when scrolling works. The UI system and its rules: `docs/UI.md` (settings are human-optimised: name, value, control; every sub-page row
  has a 2–6 word detail line, no paragraphs). Settings pages are
  built only from `SettingsHome.swift`'s parts (`SettingsPage`, `SettingsSection`, `SettingsRow`…), never `Form`; icons
  are white SF Symbols on Apple-style bright circles (`SettingsGlyph`, `SettingsTint`: colour for the most important
  settings, grey for the rest), cards Liquid Glass blurring the page's light (`settingsSurface()`, Settings and History alike), never a white glyph on a solid coloured square (App Review 5.2.5). Every user-facing string gets a Ukrainian translation in
  the `.xcstrings` catalog (keep its formatting: `json.dumps(…, ensure_ascii=False, indent=2)`).
- Privacy is a feature: no network requests except what the user starts (a shared page, a voice download).
  ONNX Runtime's telemetry is switched off in `OnnxSession.mm`; keep it that way.

## Gotchas

- iOS makes a new keyboard controller on every appearance (each globe tap) and keeps the old input view: the
  controller's deinit empties it. The dictation engine (its WebKit page and model, ~0.8 s to ready) is made as the
  keyboard shows and goes when it hides. Never one page kept across a hide: WebKit keeps it "hidden" (no mic:
  getUserMedia waits forever, or the context gets no sound), and moving it into the new window or posting
  foreground notifications doesn't wake it. A press opens the mic while the model loads. Before, fast globe taps between Hovir Primary and Secondary piled up a WebKit process each (~7 GB
  after 40) and froze the phone. Stress test (Debug, simulator with both keyboards added): `echo "40 0.15" >` the App
  Group's `kbflip`, then show the keyboard; it switches itself that many times (`model init/deinit, alive N` in
  `keyboard-touch.log`). `kbmic` ("0.5"): the mic pressed that long after the keyboard shows, again 3 s later
  (`kb-timing.log`: "mic: N buffers", 0 = a deaf start: the warm-up's suspend must never land under a start).
- After Apple's keyboard iOS keeps a 17 pt band above ours, outside our window: the full keyboard asks for that much
  less and draws its strip up into it. The band is the field's: once Apple's keyboard was up in a field it stays for
  every keyboard after it, the other Hovir one too; a field only Hovir keyboards were in has none (`KeyboardBand`).
  Back in the field a Hovir keyboard left last, it's decided from the departure both write to the App Group (which,
  when, with the band or not): the band if that one had it, or if something was up in between (not the other Hovir
  keyboard within 1 s, counted from a cold process's start). Elsewhere from the first height iOS gives on appearing,
  the keyboard before ours (Apple's 294 / 277 / the simulator's 226: band; Hovir's 257 / 240, a fresh 216: none). That
  height says nothing back in a field: from the second switch on, iOS starts us at our own last height. Never guess
  from "same text field" alone: Hovir English and Українська are separate keyboards, and that guess cut the strip.
  Check with a UI test that taps the system globe (simctl can't; `kbflip` only switches between Hovir keyboards).
- The keyboard extension can't record: its mic and tinyasr run in WebKit's process (`Keyboard/Web/engine.html`,
  WebAssembly). Keep WebKit's audio suspended while idle, or iOS shows Hovir as playing audio.
- An open app mic session shows a Live Activity; `DictationService` ends idle sessions 5 s after going to the
  background. Don't keep sessions open "for the keyboard", except where the user chose it: Recording Mode › Through App.
- The keyboard's mic and other apps' music (Settings › Keyboard › Recording Mode, `KeyboardMic` / `KeyboardSession`).
  WebKit records in its own audio session: it stops other apps' music when it takes the mic, doesn't resume it, and
  with AirPods moves them to headset mode (BluetoothHFP), 2-3 s at the press while music plays. Nothing the keyboard
  sets on its own session reaches it (tried on an iPhone 16 Pro with AirPods, each without effect: mixWithOthers set
  or active, `.bluetoothHighQualityRecording`, handing the audio back with notifyOthersOnDeactivation, closing the
  page's mic at once, keeping the page after a hide, the iPhone's mic by deviceId: 3-5 s). So the modes: Standard
  asks for the page's recording session ("play-and-record") as the keyboard appears only when nothing else plays
  (first press ~70 ms; ~250 at the press, ~430 with "auto": `App/Debug/WebMicColdBench.swift`), so music plays on
  until the press; Instant opens the mic itself as the keyboard appears and keeps it while it's up
  (`KeyboardSession.keepsMicOpen`, the page's `engine.keepOpen`: no "Starting…", nothing recorded until the press;
  music stops and iOS's mic indicator shows as the keyboard appears, the one case WebKit's audio isn't suspended
  while idle); Through App dictates through the
  app's session, which mixes with music (`App/Debug/SessionMusicTest.swift`: kept playing in every round), opened
  whenever the app is in front and kept `Bridge.keyboardStayReady` minutes in the background after the last
  dictation (`DictationService.holdForKeyboard`, `tick`). The keyboard's log (`kb-timing.log`) has each dictation's
  route and each second's peak.
- Natural voice runs on the CPU (GPU work is refused in the background, and memory: the app is killed above
  ~1.6 GB). Long text is chunked (`Supertonic` chunks of ≤ 500 characters).
- Memory: on iOS's memory warning and on going to the background, `MemoryRelief` lets go of what isn't in use
  (the speech recognizer, the voices' models, tinylid's web view; each reloads on next use). The Ukrainian voice alone
  is ~550 MB, the English one (Kokoro, fp32) ~650 MB: both are kept in memory when the app has room
  for the one loading plus 600 MB (`NaturalVoice.keepsBoth`, from `os_proc_available_memory`), else the other goes first. Anything new that holds a model gets a release there.
- English enhanced voice (Kokoro-82M, onnx-community's fp32 export, pinned + SHA-256; not the fp16 one: NaN, silence, for many
  sentences in some voices): text through misaki
  (`App/Voice/Kokoro/Misaki`, vendored from MisakiSwift @ b7477b15 and fixed against Python's misaki 0.9.4: numbers,
  currency, decimals, tag lookups, "read"'s tense; `KokoroTests` + `Tools/tts-bench/kokoro_fixture.py`). Its data
  is in the app (`Resources/Misaki`), its fallback network runs on the CPU (`MisakiFallback`, not MLX). misaki reads
  small words and homographs by Apple's part-of-speech tagger, whose model the simulator lacks (every word "Other"):
  a table of function words stands in (`EnglishG2P.closedClass`), and the tests that need the real tagger only run
  where it works. `NLTagger.requestAssets` never answers in the simulator: never wait on it.
- tinyasr 7 (commit pinned in `scripts/build-tinyasr.sh`, `SpeechModel.commit`: bump both), built with Hovir's patches
  (`scripts/tinyasr-patches/`, applied to a copy; the keyboard's .wasm is built from it too, needs the
  `wasm32-unknown-unknown` Rust target). `eou-threshold.patch`: a sentence ends at a pause only at end-of-turn
  confidence > 0.8, not 0.5, live and in the whole-file pass (pauses at commas came out as "?" / ".";
  `Tools/asr-bench/punct.sh`);
  `Recognizer.sentenceEnd` must match. Re-check each patch applies when bumping tinyasr. Decoding, app and keyboard alike: beam 4 for the final text, and when an utterance comes back with no
  words, its audio decoded again greedily (`Recognizer`, `Keyboard/Web/engine.html`). Beam 4 alone loses whole
  phrases in heavy noise; this combination was best clean and in noise (`Tools/asr-bench`). Re-run the benchmark
  before changing it; `RecognizerTests` guards the fallback.
- Dependencies are pinned by hash. Downloads (Supertonic, HolosTTS, the stress dictionary): a pinned revision plus
  each file's SHA-256, checked before use (`DownloadIntegrity`). Changing a revision means updating its hashes
  (Hugging Face's API gives LFS SHA-256s; hash small files yourself after checking their git blob IDs).
  Build: ONNX Runtime by SHA-256 (`scripts/fetch-onnxruntime.sh`), tinyasr by commit + model and WebAssembly hashes
  (`scripts/build-tinyasr.sh`; tinyasr has no crate dependencies, so `--locked` has nothing else to pin), tinyAccent
  by commit + model hash (`scripts/build-tinyaccent.sh`, checkout in `../tinyaccent`); marisa, Readability, the two
  xcframeworks and the models in `Resources/` are committed.
- Automatic (and a translation pair inside one model) decodes in one language at a time; tinylid picks it per
  sentence (`LanguageWatch`, wired in `DictationService`: the speech since the last commit, checked at 1/2/5/10 s,
  decoded again on a switch), in dictation, file transcription (`transcribeOnQueue`) and the keyboard's WebKit engine
  (the same logic in JavaScript in `Keyboard/Web/engine.html`: keep the two alike). tinyasr's own pick between
  languages (higher average confidence) typed Ukrainian sentences as English nonsense (`Tools/asr-bench/quality.sh`).
- Next-word suggestions (the full keyboard's strip when no word is being typed): `Shared/NextWord.swift` reads
  `Resources/NextWord/<lang>.ngram` (memory-mapped, from the app's bundle: one copy for both keyboards) and
  `NextWordMemory` (what this user types after which words, `Bridge.nextWordMemoryURL` in the App Group; Settings ›
  Keyboard › Learned Words lists them, removes one or forgets all). Never in password, email, URL or number fields. The tokenizer, contexts and
  keys must match `Tools/predict/build.py` (`NextWordTests` reads a model it built). Rebuild the models after
  changing either: `python3 -I Tools/predict/build.py <tatoeba dir> Resources/NextWord`.
- Languages: Ukrainian + English come with the app (tinyasr's en-ru-uk model). Spanish / Italian / Portuguese
  (en-es-it-pt) and French / German (fr-de) are downloaded on request (`SpeechModel`, `SpeechModelStore`, Settings ›
  Dictation › More Languages) into the App Group, where the keyboard's WebKit engine reads them too. One model is
  loaded at a time: a translation pair needs one model with both languages (`Bridge.allTranslatePairs`). The keyboard
  types each language on Apple's layout for it (QWERTY, AZERTY, QWERTZ; accents on a held letter).
- Voice notes from the app (held-mic memos, dictations, the memo recorder) are saved in paragraphs
  (`App/History/Paragraphs.swift`): breaks only between sentences, where the speaker paused (`Paragraphs.Listener`:
  loudness in 100 ms frames and the word count at each commit, live in `DictationService` and in file transcription),
  plus a length limit. Pauses of ~1.2 s break; for a slow speaker (6+ gaps), relative to their usual pause. The words
  are never changed. Tried and passed over: Foundation Models (no Ukrainian; it rewrites) and `NLContextualEmbedding`
  as a topic signal (no better than chance). Debug log: "Hovir paragraphs".
- iPhone Duo: on large screens the content keeps a readable column (≤ 600 pt) off the fold (`App/ReadableLayout.swift`,
  `.readableColumn()` on each screen's scroll view; iOS 27.1's `reservedRegions(kind: .division)`); landscape only
  where the screen's shorter side is ≥ 600 pt (`AppDelegate`). Where the screen splits (a fold, or the large screen on
  its side: `ReadableLayout.split`), `Panes` uses both halves: History's list | the open entry, Dictate's text | the mic
  and its light, the player's text | its controls (a fold across: text above, controls below). Phones are unchanged.
  New screens get `.readableColumn()`. iPad (the app is iPhone + iPad): the same layout, every orientation
  (`ReadableLayout.orientations(pad:)`); screenshots on the iPad mini (A20 Pro) simulator.
- Quiet speech is brought up before the recognizer hears it (`Shared/Leveller.swift`, the same in the keyboard's
  worker in `Keyboard/Web/engine.html`: keep the two alike; `Tools/asr-bench/level.sh` checks they agree): speech 20 dB
  quieter than usual typed 16.5% of words wrong raw, 9.2% levelled. Only the recognizer's and language detection's
  input: recordings, pauses (`Paragraphs`) and Stop After Silence keep the mic's own level. A new path into
  the recognizer gets a `Leveller` too.
- The Ukrainian voice's text, in order (`HolosEngine.phonemes`): the user's own readings (Settings › Voice ›
  Pronunciation, `Pronunciations`: whole words, also in the natural voice's Ukrainian), numbers, English words in
  Ukrainian letters (`EnglishInUkrainian`: misaki's pronunciation, bundled, loaded on the first Latin word; Intellias →
  Інте́ліас; abbreviations letter by letter, IT → айті́), stress, IPA. Holos knows only Ukrainian sounds: Latin reached it
  raw and was mumbled. Stress (`UkrainianStress`, both Ukrainian voices): the downloaded dictionary where every reading
  it lists stresses the same vowel (Ярослав), the rest tinyAccent, which reads each word in its sentence (го́ри /
  гори́, names, loanwords; its open-data standard-v2 model in the app, one copy shared by the voices; not extended-v3:
  its ULIF lexicon's redistribution terms are unclear). On stressed audiobook text (`Tools/tts-bench/stress_bench.py`
  through `Tests/StressBench.swift`): 96.6% of words right; tinyAccent alone 96.0% (Яро́слав, опі́кується); the
  dictionary + character model + preferred-readings table this replaced 93.0%, 79.5% on words the dictionary lacks
  (аутсорсе́рів, йо́му). Words it still misses are the user's to fix in Pronunciation.
- Swift strings are graphemes; Python ports (`App/Voice/Holos`) compare code points (`unicodeScalars`, NSString).
