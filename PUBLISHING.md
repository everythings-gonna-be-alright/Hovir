# Publishing Hovir to the App Store

What is ready in the project, what you still have to decide or do in App Store Connect, and drafts for the
store listing. Rules were checked against public sources; re-read Apple's current
[App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) before submitting.

## 1. Decide first (blockers)

### tinyasr is GPL-3.0 — the app's source must be compatible
`tinyasr` (speech recognition) **and its model files** are licensed GPL-3.0-or-later. Its README asks that any
app distributing them release its own source code. Shipping Hovir as a closed-source App Store app with
tinyasr inside would violate that licence. Options:

1. **Open-source Hovir under GPL-3.0** (publish this repository) — the README's own request. Note: the FSF has
   argued App Store terms conflict with the GPL (VLC was pulled in 2011 over this); asking the tinyasr author
   for an explicit OK to distribute through the App Store removes that doubt.
2. **Ask the author (`dkaraush`) for a separate licence** (commercial / App Store exception) and keep Hovir closed.
3. **Replace the recognizer** with one under a permissive licence (e.g. Apple's Speech framework, or a
   MIT/Apache-licensed on-device model).

Nothing here is legal advice — if in doubt, ask a lawyer.

### Supertonic 3 (natural voice) is OpenRAIL-M
Commercial use is allowed, but the licence's use restrictions must be passed on to users. The Acknowledgements
screen links it; also reference it in your terms (EULA) — Apple's standard EULA plus a line such as
"The optional natural voice is subject to the Supertonic OpenRAIL-M licence" in the App Store description
or a custom EULA.

## 2. Review risks to know about

| Risk | Where | What to do |
|---|---|---|
| **4.4.1 — keyboards may not launch other apps** | `KeyboardViewController.openHostApp` opens Hovir (responder-chain `openURL`) when the in-keyboard engine can't record | Explain in Review Notes that it only opens Hovir itself, to start the microphone iOS won't give keyboards. If rejected: remove the fallback and show "Open Hovir to dictate" text instead. |
| Undocumented-API pattern | the same `openURL:options:completionHandler:` call through the responder chain | Widely used (Wispr Flow etc.) but not public API. Same mitigation. |
| Background audio (`UIBackgroundModes: audio`) | the dictation session stays alive for the keyboard | Explain in Review Notes: the app records only while the user dictates from the keyboard; a Live Activity shows the session and has a Stop button. |
| Full Access | keyboard `RequestsOpenAccess` | Explain why (shared state with the app, microphone through the app); no network use. |
| Large download | natural voice model (~400 MB from huggingface.co) | Only on explicit tap, size shown, can be deleted. Mention in privacy policy (it contacts Hugging Face). |

## 3. Done in the project

- **Version** 1.0, build 1 (`project.yml` → `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`; bump the build
  for every upload). All three targets match.
- **Export compliance**: `ITSAppUsesNonExemptEncryption = NO` (no encryption of our own).
- **Privacy manifests** (`PrivacyInfo.xcprivacy`) in the app, keyboard and widgets: no tracking, no collected
  data; required-reason APIs declared (UserDefaults `CA92.1`, system boot time `35F9.1`).
- **Tip jar** (Settings → Support Hovir): three consumable In-App Purchases via StoreKit 2, unlocking nothing
  (guideline 3.1.1 allows tipping the developer through IAP). Local test config: `Hovir.storekit`
  (used automatically when running from Xcode).
- **Acknowledgements** screen with every bundled licence.
- Debug-only code (test hooks, touch logging, simulator helpers) is compiled out of Release builds.
- App icon: 1024×1024, no transparency.

## 4. To do in App Store Connect

1. Agreements, Tax and Banking → sign the **Paid Apps Agreement** (needed for tips) and add banking/tax.
2. Create the app record: bundle id `com.mju5bgnrys.hovir`, SKU e.g. `hovir-ios`, primary language English (or Ukrainian).
3. **In-App Purchases** → three **Consumable** products, ids exactly:
   - `com.mju5bgnrys.hovir.tip.small` — Small Tip — $0.99
   - `com.mju5bgnrys.hovir.tip.medium` — Medium Tip — $2.99
   - `com.mju5bgnrys.hovir.tip.large` — Large Tip — $4.99

   Each needs a display name, description and a review screenshot (Settings → Support Hovir). Submit them with
   the first app version.
4. **App Privacy** questionnaire: "Data Not Collected".
5. **Privacy Policy URL** (required): host the draft below (GitHub Pages, Notion, your site).
6. Age rating: 4+. Category: Productivity (secondary: Utilities).
7. Screenshots: 6.9" iPhone (1320×2868) at minimum — Dictate (empty + with text), translation feed,
   keyboard (voice and full layouts), Settings.
8. Review Notes: see section 6.

## 5. Build and upload

```bash
xcodegen generate
xcodebuild -project Hovir.xcodeproj -scheme Hovir -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/Hovir.xcarchive archive
```
Then Xcode → Window → Organizer → the archive → **Distribute App → App Store Connect** (or use
`xcodebuild -exportArchive` with an export options plist and `xcrun altool`/Transporter). Test the build in
**TestFlight** first, including a real tip in the sandbox.

## 6. Drafts

### App Store listing

**Name:** Hovir — Voice Keyboard
**Subtitle:** Private dictation & translation

**Promotional text:** Speak instead of typing — in any app, in Ukrainian or English. Everything stays on your iPhone.

**Description:**
> Hovir turns your speech into text right on your iPhone. Nothing is recorded, uploaded or stored on a server —
> recognition runs entirely on the device.
>
> • Dictate in Ukrainian and English, or let Hovir detect the language automatically.
> • Use it in any app with the Hovir keyboard: tap the mic and speak, or type on a full keyboard with
>   autocorrect, suggestions and emoji.
> • Live translation between Ukrainian and English, phrase by phrase, with each language colour-coded.
> • Fixes misheard words with Apple's on-device language model.
> • Optional natural voice reads translations aloud (downloaded once, runs on your iPhone).
> • History of your dictations, kept only on your device.
>
> No account. No ads. No tracking.

**Keywords:** dictation,voice typing,speech to text,ukrainian,keyboard,translate,transcribe,offline,private

### Privacy policy (host this)

> **Hovir Privacy Policy**
>
> Hovir does not collect, store on servers, or share any personal data.
>
> • Speech recognition, translation, text correction and the optional natural voice all run on your device.
>   Audio is processed in memory and never saved or sent anywhere.
> • Dictation history is stored only on your device; you can turn it off or delete it in the app.
> • The Hovir keyboard asks for Full Access only to exchange text with the Hovir app on the same device;
>   it does not use the network and does not log what you type.
> • If you choose to download the natural voice, the model files are downloaded from huggingface.co; that
>   request is subject to Hugging Face's privacy policy. No personal data is sent.
> • Optional tips are processed by Apple; we receive no payment details.
>
> Contact: <your email>

### Review Notes (App Store Connect → App Review Information)

> Hovir is an on-device dictation app with a custom keyboard. No account or login is needed.
>
> To test the keyboard: Settings → General → Keyboard → Keyboards → Add New Keyboard → Hovir, then enable
> Allow Full Access (needed only to share state with the Hovir app on the device; the keyboard makes no network
> requests). In any text field, switch to Hovir with the globe key and tap the microphone.
>
> When the keyboard cannot start recording by itself, it opens the Hovir app (and only Hovir) so the user can
> grant/start the microphone, which iOS does not allow keyboards to do. The app uses the "audio" background mode
> only to keep that dictation session alive while the user dictates from the keyboard; a Live Activity shows it
> and has a Stop button.
>
> Tips (Settings → Support Hovir) are optional consumable in-app purchases and unlock nothing.
