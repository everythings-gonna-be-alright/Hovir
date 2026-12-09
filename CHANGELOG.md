# Changelog

## 1.5.1

- **Quiet speech, typed right.** A soft voice, or the iPhone held low or far away, is now brought up to a steady level before Hovir recognizes it: in the app, in file transcription and in the keyboard. On speech 20 dB quieter than usual, 38% fewer words come out wrong in Ukrainian and 64% fewer in English, and 12% fewer in Ukrainian through the keyboard. At normal volume dictation is as before, and recordings keep their own level.
- **Commas where you paused.** A Ukrainian sentence you paused in ("Якщо буде час… я подзвоню") is no longer cut in two by a full stop or a question mark: the comma comes back, in the app and the keyboard. A third fewer commas typed as full stops, and no real sentence end joined.
- **A cleaner keyboard mic.** The keyboard now converts the microphone's sound properly, so high-pitched sounds no longer fold down into the voice.
- **Recording Mode for the keyboard.** Settings › Keyboard › Recording Mode chooses how the keyboard's mic starts. Standard: music in another app keeps playing while you type and pauses when you press the mic. Instant: the mic starts with the keyboard, as it opens, so recording begins the moment you press; while the keyboard is open, music is paused and the microphone indicator is on. Through App: the keyboard dictates through the Hovir app, so your music keeps playing; open Hovir first, and it stays ready for 5 minutes, 15 minutes or an hour after you leave it, with its Live Activity and the microphone indicator showing.
- **A faster keyboard mic.** With nothing else playing, the first press after the keyboard appears starts recording in about 0.07 s, down from about 0.4 s.
- **The keyboard after a switch.** Switching keyboards with the globe key no longer leaves the top of the Hovir keyboard cut off or too tall, whether you come from Apple's keyboard or from Hovir's other keyboard.
- **Ukrainian stress, read in context.** The Ukrainian voices now place stress with tinyAccent, which reads each word in its sentence: го́ри or гори́, names, and newer words such as аутсо́рсерів. On stressed audiobook text 96.6% of words are stressed right, up from 93.0%, and 95% of the words missing from the stress dictionary, up from 80%.
- **English words in the Ukrainian voice.** English names and words are said in Ukrainian sounds with their own stress (Intellias as Інте́ліас, Microsoft as Ма́йкрософт), and abbreviations letter by letter (IT as айті́). Before, they were mumbled or skipped.
- **Your own pronunciations.** In Settings › Voice › Pronunciation you can tell both Ukrainian voices how to say a word: type it, write how it sounds, tap the stressed vowel and listen.
- **See what the keyboard learned.** Settings › Keyboard › Learned Words lists the words the keyboard suggests from your typing, each after the word it follows and with how often you typed it. Search them, remove one it picked up by mistake, or forget them all.
- **Change a saved pronunciation.** In Settings › Voice › Pronunciation, the pencil beside a saved word opens it again with its stressed vowel, so you can move the stress and save. A new word's vowels are ready to tap as soon as you type it.
- **Dates read as dates.** "з 15 березня 2027 року" is now read as "з п'ятнадцятого березня дві тисячі двадцять сьомого року", and a year takes the case of its sentence ("у 2027 році", "2024 р.").
- **Support Hovir, redrawn.** In light mode, sakura petals fall past the title like real ones, swinging and turning over as they go. In dark mode, small gold stars twinkle and catch the light in turn. Both stay beside the title, so the text under it is easy to read, and they keep still with Reduce Motion.
- **A thank-you for a tip.** When a tip goes through, hearts burst from the card with petals or stars, larger for a larger tip, with a light tap you can feel. The card then shows your tip's coffee, cake or gift and puts the tip buttons away, with a small Tip again link under the thanks.

The dictation changes were measured against 1.5.0 on real people's speech: FLEURS (CC BY 4.0), Common Voice (CC0) and our own iPhone recordings, Ukrainian and English. The benchmarks are in `Tools/asr-bench` (`real-set.py`, `real.sh`, `level.sh`, `resample.sh`; see its README). The Ukrainian stress was measured on two narrators' stressed audiobook recordings (Apache-2.0) with `Tools/tts-bench/stress_bench.py`.

## 1.5.0

- **iPad and iPhone Duo.** Hovir runs on iPad in every orientation. On large screens the text keeps a readable column, and where the screen splits (iPhone Duo's fold, or the large screen on its side) both halves are used: History's list beside the open entry, the text beside the mic, the player's text beside its controls.
- **A new History.** A card per entry, each day a stack that opens with a tap (and stays open until Show Less); search, a date filter (today, the last 7 or 30 days, or two days you pick), kind chips you reorder by holding, and groups of your own. Delete at once, with Undo.
- **Hovir Settings, redesigned.** Liquid Glass pages with Apple-style icons, a short line under every row, the setup status on the main page. A delete's question now appears at the bin you tapped.
- **A livelier main screen.** Its light follows the time of day, a new line invites you in at each opening, and now and then it shows a fact from your History.
- **Enhanced English voice.** Kokoro, downloaded on request, joins the enhanced Ukrainian voice; Settings › Voice lists a voice per language, and both stay in memory when there's room.
- **A better player.** One Now Playing design for articles and memos, one way through the queue with Repeat, ⏪ ⏩ through a memo, swipe the mini player away to stop, switch the reading language mid-article.
- **Voice memos in paragraphs.** Dictated notes and memos break into paragraphs where you paused; the words are never changed.
- **The keyboard.** Next-word suggestions that learn what you type (Settings › Keyboard › Forget Learned Words), quotes and dashes per language, flat keys, a redesigned Voice Only keyboard (a waveform across the row; tap its language tag to switch), "Finishing…" until the last words are in. Keyboard dictations remember the kind of field they went into. Input History is off until you turn it on, and recording everywhere asks to turn it on.
- **A steadier keyboard mic.** Fast switching between Hovir Primary and Hovir Secondary no longer freezes the iPhone; the mic starts in about 0.2 s right after a switch and no longer stays deaf after the keyboard was closed and opened again; no wait after a video.
- **A clearer welcome tour.** Every voice is offered, the one for your country first and ticked (Enhanced Voice for Ukrainian and English, Basic Natural Voices for the other languages); the keyboard choices are pictured.
- **More accurate dictation.** With Automatic, Hovir picks the language of each sentence (Ukrainian sentences with names no longer come out as English); a pause mid-sentence no longer ends it with a full stop; the Ukrainian voice's commas no longer sound like questions.
- **Smoother and lighter.** 120 frames a second on ProMotion, recording no longer stalls the screen, models are let go under memory pressure, and dictation recovers when iOS restarts its audio.
- **Tips.** Support Hovir's card and the tip images in the app's new look.

## 1.4.1

- **Automatic picks the language of each sentence.** With Ukrainian and English both on, Hovir listens for which language each sentence is in (on-device language identification) and decodes it in that one. Ukrainian sentences with names or brands no longer come out as English nonsense, in the app, on the keyboard and when transcribing a file.
- **Pauses no longer end sentences.** A pause in the middle of a sentence (at a comma) no longer types "." or "?"; a sentence ends only when the recognizer is fairly sure it's over.
- **The Ukrainian voice's commas.** It no longer lifts the word before a comma into a question.
- **History.** A keyboard dictation that kept its recording is a "Keyboard Recording", not a "Voice Memo"; entries with a recording show a small waveform; Select mode keeps the categories and each entry's type icon, and slides in smoothly.
- **Steadier.** Less memory in the background and on memory warnings (the voices and the speech model are let go when unused); recovery when iOS restarts its audio service; keyboard entries are no longer lost on their way to History; language detection recovers if its web view stops; the voice no longer waits on the main thread between sentences.

## 1.4.0

- **Seven languages.** Spanish, Italian, Portuguese, French and German join Ukrainian and English: download a language group once, then dictate offline in the app and the keyboard. The app itself is translated into all seven (Russian-language phones get Ukrainian).
- **Translation between any two.** New pairs such as Ukrainian ⇄ Portuguese: Hovir hears who is speaking (on-device language identification) and translates for the other. Hold Translate to choose both languages and download what's missing; Apple's language packs per pair in Settings › Translation.
- **Hovir Primary and Hovir Secondary.** Two keyboards, each set to a language of its own or to Multilang (which languages to swipe between is up to you). They replace Hovir English, Hovir Українська and Hovir Multilang.
- **Say it again, or rewrite.** After dictating, hold the mic: dictate it again, or let Apple Intelligence clean it up, from the start or from the cursor. On the mic-only keyboard too.
- **A better full keyboard.** Autocorrect like the system's, accents on a held letter, each language's own layout (QWERTY, AZERTY, QWERTZ), a number pad in number fields, emoji on the 123 page, letters sized like the system's.
- **Your own voices.** Add a Supertonic voice style from Files as a new speaker for the Natural Voice.
- **Clearer setup.** The welcome tour asks for the keyboard first and lets you try it, then offers the voices (the Ukrainian one by default); downloads show their progress at the top.
- **Your language from the start.** On a Spanish, Italian, Portuguese, French or German iPhone, the welcome tour offers dictation in that language and downloads it as you go on; the app and keyboard then use it.
- **Siri and Shortcuts.** "Dictate with Hovir", "Translate into Spanish with Hovir", "Read the clipboard with Hovir"; in Shortcuts, Read with Hovir takes a page or text (e.g. from Safari's share sheet).
- **A steadier keyboard mic.** It recovers when iOS leaves its audio stuck (before, only switching Full Access off and on helped), a dictation right after another starts at once, and the key shows "Starting…" until the mic really listens.
- **Setup help.** If the welcome tour was skipped, the main screen lists what's left; after an update, a note if the keyboard may have lost Full Access.
- **Pages in your language.** A page in the app's language is read as written; others are translated into it.
- **Voice memos.** Touch and hold the record button to keep your voice with its text in History (Settings › Recordings, off until you turn it on); recordings from the keyboard too, if you choose. Memos play in the player with a waveform you can drag like tape, and ⏪ ⏩ held wind it like a tape deck. Recordings with no words heard are kept as well.
- **More dictation settings.** Stop after a few seconds of silence, copy the text when you finish, and your own word replacements (in the app and the keyboard).
- **The Hovir icon's menu.** Touch and hold the app icon: Dictate, New Voice Memo, Translate, Read Clipboard.
- **A clearer History entry.** Its details in one box (type, time, language, length, words), Listen, Copy and Share under it.
- **A calmer player.** It pauses when you start dictating, and after an item ends it plays the next one you haven't finished.
- **Keyboard languages your way.** English and your iPhone's language by default; a newly downloaded language waits until you switch it on.
- **Tips.** Optional tips in Settings › Support Hovir, which unlock nothing; supporters get a thank-you with Hovir's heart badge.
- **Privacy, enforced.** Network requests only to declared hosts over HTTPS, with checked redirects; every download pinned and checked by SHA-256.
- **Fixes.** Translation right after the first download, the player not opening, the Translate button reacting late, and many smaller ones.

## 1.3

- **Listening queue.** Share more while Hovir reads, and it plays on by itself, even with the screen locked.
- **Mini player.** Swipe the player down and keep listening while you use the app.
- **Share text.** Share selected text from any app to hear it.
- **Enhanced Ukrainian voice (beta).** HolosTTS, with better stress in words and names; a more natural voice for English.
- **Faster keyboard mic**, and fewer phrases lost in noisy places.
- **New icon** and a redesigned welcome tour.
- **Fixes.** A crash at launch on iOS 18, and many smaller fixes.

## 1.2

- **Listen & Translate.** Share any web page to Hovir: it reads the article aloud, without menus, ads or comments. Pages in other languages are translated into English, and you can switch to Ukrainian. Speed 1×, 1.5×, 2×, and it keeps reading with the screen locked, with Lock Screen controls.
- **Transcribe voice messages and videos.** Share a voice message, recording or video from Telegram, WhatsApp, Voice Memos, Photos or Files, and Hovir turns it into text on device.
- **Rewrite with Apple Intelligence.** Clean up, shorten, make polite or formal, or turn dictated text into a list, on device.
- **Listen to History.** Any saved entry can be read aloud; saved articles get their own filter.
- **Redesigned History.** Full-width rows with type colours, the time on the right, filter chips, light and dark.
- **New icon.** Blue with yellow bars.
- **Fixes.** The natural voice no longer runs out of memory on long sentences; smaller fixes throughout.

## 1.1

- **One-language keyboards.** Add Hovir English or Hovir Українська next to Hovir Multilang.
- **Redesigned keyboard.** Emoji with search, a new record key, faster delete, space-bar trackpad, better haptics.
- **Instant recording.** The mic now starts about 10× faster.
- **New look.** Liquid Glass app icon, and a light that glows blue and turns red while you speak.
- **Clearer translation.** Cleaner phrase cards, and a speak button that shows when the voice is preparing.
- **Natural voice in setup.** Download the lifelike voice for translations right from onboarding.
- **Better History.** Filter by type, select several items, jump through dates, swipe to copy or delete.
- **Simpler setup.** Short steps to add the keyboard.
- **Fixes.** Stopped a storage leak from voice model files; smaller fixes throughout.

## 1.0

- First release: on-device dictation and translation for Ukrainian and English, with a keyboard for any app.
