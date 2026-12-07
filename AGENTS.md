# Hovir — tools for agents

How to do the recurring release chores with the scripts in this repo. Project notes, layout and working rules
are in `CLAUDE.md`; this file is the tooling around it: tests, App Store screenshots, App Store Connect.

## Tests

| Command | Runs |
|---|---|
| `scripts/test.sh SuiteA SuiteB` | those suites (the usual way: the feature's suites) |
| `scripts/test.sh` | everything (only when asked) |
| `scripts/test.sh IntegrationTests` | whole paths with the real parts (see below) |

`Tests/IntegrationTests.swift` runs real paths end to end, with only the network, the voice and Apple's
translation stood in for:
- voice messages to text: OGG/Opus and M4A fixtures (`voice-en.ogg`, `voice-uk.m4a`, made with macOS `say`)
  through MediaReader and the real en-ru-uk model, the language told apart on its own;
- a shared page fetched (StubServer), its article extracted, read aloud to the end, and in translation;
- the Share extension's inbox to Listen, the keyboard's queued dictation to History;
- the Siri "Read" shortcut to the player.

Coverage (the whole suite, about 2 minutes):

```sh
sim=$(xcrun simctl list devices available | awk -F'[()]' '/iPhone 1[6-9] Pro \(/ {print $2; exit}')
xcodebuild test -project Hovir.xcodeproj -scheme Hovir -destination "id=$sim" -derivedDataPath build/sim \
  -enableCodeCoverage YES -resultBundlePath build/cov.xcresult
xcrun xccov view --report build/cov.xcresult | grep -E 'Hovir.app|\.swift'
```

## App Store screenshots (all languages, one simulator at a time)

```sh
Tools/appstore/make-shots.sh                         # en uk es it pt fr de on iPhone, Duo, iPad mini, 13" iPad
Tools/appstore/make-shots.sh es fr                   # some languages
DEVICES="iphone ipad-13" NO_BUILD=1 Tools/appstore/make-shots.sh en
python3 -I Tools/appstore/asc_screenshots.py 1.5.0                    # dry run of the upload
python3 -I Tools/appstore/asc_screenshots.py 1.5.0 --apply --replace  # upload, swapping the version's own
python3 -I Tools/appstore/asc_tips.py --images --apply                # the tips' images (tip-images.swift)
```

What it does, in one thread (no clones, one simulator running at a time):
1. Builds the Debug app for the simulator (`build/dd`).
2. **Each simulator in turn** (`DEVICES`, default `iphone duo ipad-mini ipad-13`: `HOVIR_SIM` the iPhone 17
   Pro, `HOVIR_DUO_SIM` Hovir Duo, `HOVIR_IPAD_SIM` iPad mini (A20 Pro), `HOVIR_IPAD13_SIM` iPad Pro 13-inch
   (M5)): booted if it wasn't (and shut down after), the app installed, the base's speech models copied in if it
   hasn't them, then `capture-shots.sh` for each language (the tour skipped): the main screen, the player, a
   two-person conversation, the keyboard in a chat (only where the Hovir keyboard is added) and History.
3. **The framed images** (`frame-shots.py`, Chrome headless, several at once): the hovir logo, a label, a
   two-line headline (the second line blue), a subtitle (badges on the first), the screen in a device frame.
   The iPhone's: 1206 × 2622 (the store's `APP_IPHONE_61` set); the 13" iPad's (`--ipad`): 2064 × 2752
   (`APP_IPAD_PRO_3GEN_129`, the set the store asks of an iPad app), "iPhone" in the texts reading "iPad"; the
   iPhone Duo's (`--duo`): 2007 × 2853 (`APP_IPHONE_DUO`), the screen as captured (folded: the outer one).

Out: `Tools/appstore/shots/raw/<lang>/` (the iPhone), `shots/raw/{duo,ipad-mini,ipad-13}/<lang>/`,
`shots/final/<lang>/` and `shots/final/ipad-13/<lang>/` (for the store); logs in `shots/logs/<device>-<lang>.log`.
The folder is git-ignored: it's made again each time.

The base simulator is prepared once, by hand (the others get its speech models copied):
- the app opened once; the language groups downloaded: launch with `HOVIR_DOWNLOAD_MODEL=en-es-it-pt`, then
  `fr-de` (`SIMCTL_CHILD_HOVIR_DOWNLOAD_MODEL=… xcrun simctl launch <sim> com.mju5bgnrys.hovir`);
- for the keyboard shot: the Hovir keyboard added in Settings › General › Keyboard, **Allow Full Access** on
  (without it, that simulator has no keyboard shot).

Robustness built in (each came from a real failure): a warm-up launch first (the keyboard is slow to load the
first time); launches retried for up to a minute, the simulator restarted once if it won't start the app; a
blank screenshot (< 150 KB) taken again.

Where things are:
- the screens' sample content in each language: `App/Debug/DemoContent.swift` (article, conversation, chat,
  History), Debug builds only;
- the headlines, labels, subtitles and badges per language: `TEXT` in `Tools/appstore/frame-shots.py`;
- the screens and their debug switches: `Tools/appstore/capture-shots.sh` (`HOVIR_SHOTS`, `HOVIR_DEMO_LANG`,
  `HOVIR_LISTEN_ARTICLE`, `HOVIR_DEMO_FEED`, `HOVIR_DEMO_HISTORY`, `HOVIR_KB_PREVIEW`; see CLAUDE.md).

A new language: its demo content in `DemoContent.swift`, its texts in `frame-shots.py`, its locale in
`asc_screenshots.py` (`LOCALES`) and in `capture-shots.sh` (`-AppleLanguages`), then `make-shots.sh <lang>`.

## App Store Connect

All through the App Store Connect API with an **App Manager** key: `~/.appstoreconnect/private_keys/
AuthKey_<KEY_ID>.p8` (never in the repo); the key and issuer IDs are in `Tools/appstore/asc_tips.py`
(`ASC_KEY_ID`, `ASC_ISSUER_ID` override them). Every script is a dry run unless `--apply`, and skips what's there.

| Script | Does |
|---|---|
| `asc_tips.py [--apply]` | the three tips (consumables): names and descriptions in 7 languages, prices, all countries, review note and screenshot |
| `asc_listing.py 1.4.0 [--apply]` | a version's store pages in 7 languages: name, subtitle, description, keywords, What's New, promotional text |
| `asc_screenshots.py 1.5.0 [--apply] [--replace]` | the framed screenshots, iPhone and 13" iPad, to every store page (`--replace`: swapping the ones there) |
| `swift tip-images.swift Tools/appstore` | the tips' 1024 × 1024 images (the icon with one, two, three hearts) |

The API can't: the Paid Apps agreement (bank, tax); a first in-app purchase's submission (it goes with an app
version, ticked on the version's page in the website); emoji in a tip's display name. Building and uploading:
`scripts/release.sh` (bump `CURRENT_PROJECT_VERSION` first); if Xcode's account is signed out, sign in again in
Xcode › Settings › Accounts (an App Manager API key can't sign for the store).

## Writing store text, What's New and release notes

Every upload's text (App Store description, What's New, promotional text, tips, the GitHub release and
CHANGELOG) reads as if a person wrote it, in each language. Before applying (`asc_listing.py … --apply`), go
through every language against this list and fix what doesn't pass.

Plain, human writing:
- Say what it does in ordinary sentences: "Hovir is a keyboard you talk to. Tap the mic in any app, speak, and the
  text appears." Facts over adjectives.
- Short paragraphs under plain headings (Dictation, Voice memos, Translation). Not a wall of bullets.
- What's New: a few short paragraphs, the biggest change first, a simple thank-you at the end.

Remove the typical AI patterns:
- No long dashes (— –) between parts of a sentence, and no spaced hyphen ( - ) standing in for one. Rewrite the
  sentence with a comma, a full stop or "and" instead.
- No "Label: text" at the start of every bullet or line ("Local AI: …", "Private by design: …").
- No slogans or hype: "Why Hovir", "Make it yours", "biggest update yet", "seamless", "effortless", "unlock",
  "supercharge", "elevate", "game-changer", "As always".
- No lists of three in every sentence ("no X, no Y, no Z"); one is fine, not one per paragraph.
- No rhetorical questions, no exclamation marks except a thank-you.

Each language is written, not translated word for word:
- Read every language as a native speaker would, and rewrite calques of the English (Ukrainian «Приватність за
  задумом» for "private by design", «Під себе:», «черга грає далі сама» all sounded translated). German and French
  need the same check.
- Punctuation follows the language: Ukrainian uses «» quotes and a real тире (—) only where Ukrainian grammar needs
  one, never a hyphen in its place (better still, a sentence that needs neither); German „…“; French « … » with
  spaces before : ; ! ?; Spanish «» or "".
- European Portuguese (pt-PT) is written on its own, not made from the Brazilian text by replacing words (ecrã,
  transferir, partilhar, «está a falar», «mantenha premido»).
- Use Apple's own names for things in that language (Settings › Ajustes / Réglages / Einstellungen / Параметри;
  Shortcuts › Atajos / Raccourcis / Kurzbefehle / Команди).

Then check: Apple's limits (`asc_listing.py` asserts them on a dry run), and read the applied text back from App
Store Connect. Names, subtitles and keywords are tuned for search: change them only on purpose.
