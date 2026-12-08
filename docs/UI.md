# Hovir UI system

How Hovir looks, and the rules new screens follow. Code: `Shared/Theme.swift` (colours, spacing, radii, type),
`Shared/Glass.swift` (Liquid Glass and its fallbacks), `App/Settings/SettingsHome.swift` (the settings parts).

## Foundations

- **The time of day** (`DayPart`): the main screen's light at rest is always blue, light to deep: a light sky blue in the
  morning (5–11), Hovir's blue by day (11–17), a deeper blue in the evening (17–22) and a dimmer navy at night (the
  owner's rule: the main screen in blues only, no violet or orange). Each opening of the app (not a tab
  switch) the light blooms up out of the mic button (`bloom`, 1.6 s) and a greeting types itself in above the
  headline ("Good evening", `TypedLine`). All subtle: the text holds the eye.
- **Facts from History** (`HomeFacts`): every other opening, in the greeting's place, one fact from the user's own
  History, taking turns: words dictated today / this week, messages typed by voice, phrases translated, articles
  listened to, typing time saved (36 words a minute against the speaking time), days in a row. Small numbers are
  left out (nothing worth telling: the greeting). Counted on the phone when the app opens; plurals in the catalog.
- **The main screen's light** drifts slowly through its shades at rest (azure, a deeper blue, sky; 7 s each; +4° / −12°: further and the blue turns violet) by turning one light's hue (`ButtonLight(shades: true)`, `hueRotation`: a colour filter, nothing redrawn). Never animate by cross-fading copies of the light: three of them cost 15–50 % of a core.
- **Colours.** `Color.brand` (blue) for actions and anything chosen; `Color.accent` (yellow) for highlights and the
  Beta badge; `Color.live` (red) for recording and destructive actions; History's kind colours
  (`HistoryView.color`: blue voice note, amber keyboard, green conversation, violet article). Text, values and
  controls use only these. Settings' icons have their own bright set (`SettingsTint`, below).
- **Spacing** from `Space` (4, 8, 12, 16, 24, 32), **corners** from `Radius` (chip 10, card 20; settings and History cards and page heads
  `Radius.surface`, 28).
- **Type.** System face; rounded only for the user's own words (`Font.transcript`) and the wordmark.
- **Surfaces.** Settings' and History's cards are Liquid Glass (`settingsSurface()`, which uses `.glass(in:tint:)`;
  a material before iOS 26), blurring the page's coloured light behind them (the owner's choice, December 2026, after
  trying "Liquid Glass lite", `LiteGlass`, a see-through fill, for scrolling's sake). Each page's head (the intro
  blocks, the main page's status block) is the same glass, tinted with their colour. Real Liquid Glass is
  for controls floating above content: the tab bar, the player's and Dictate's controls. Floating controls go in a `bottomBar`,
  with `softScrollEdge` under them. Buttons inside content are plain bordered capsules, not glass, and neutral:
  grey with a label in the text colour (`.buttonStyle(.bordered)`, `.buttonBorderShape(.capsule)`, `.tint(.primary)`),
  never filled with Hovir's blue (`Color.brand`): the blue belongs to the mic and the screen's light, and a blue
  button in a card pulled the eye from them (the owner's call; the keyboard check and setup cards on the main screen).
  A card's icon is a Settings glyph (`SettingsGlyph`): grey for a note or a check, a colour only where it matters. Plain boxes: no red badges, nothing hidden behind an icon where
  scrolling works.
- **Large screens.** Every screen's scroll view gets `.readableColumn()`; screens that split use `Panes`
  (`App/ReadableLayout.swift`).

## Icons

Hovir uses SF Symbols only, following Apple's [icon guidelines](https://developer.apple.com/design/human-interface-guidelines/icons):
simple, recognisable shapes, one consistent weight and size per context, and meaning that matches the system's.
Icons are **bright and clear**: you can tell them apart at a glance, by colour and by shape.

- **Row icons** (`SettingsGlyph`), Apple-style circles: a white symbol (14 pt semibold) on a solid 30 pt circle
  of its bright colour, with the system's subtle same-hue gradient (`Color.gradient`). No pastel tint, edge, shadow
  or glass.
- **Always a circle.** Never a rounded square: white-on-coloured-square tiles are iOS Settings' look, and App Review
  rejected that under guideline 5.2.5.
- **Colour means importance.** Only the settings that matter most get a bright colour: each area on the main
  page, and on a sub-page its main switch or choice (Language, Fix Mistakes, Keep Recordings, Languages, Natural
  Voice, the enhanced voices (Ukrainian, English: one amber each), Layout, Keep History). Everything secondary has a **grey** icon: Stop After Silence,
  Copy When Finished, Word Replacements, the keyboard's options and slots, voice pickers, Preview, Storage, About's
  rows. Destructive actions are red. A page should have one or two coloured icons, so they lead the eye.
- **Colours** (`SettingsTint`): bright, and checked with white on top in light and dark mode:

  | Tint | Light / dark | Used for |
  |---|---|---|
  | blue | `#0A6CFF` / `#1A7DFF` | Dictation, Language, Translation › Languages |
  | red | `#FF2D20` / `#FF3B30` | Recordings, Keep Recordings, destructive actions |
  | green | `#00B84A` / `#14CC5C` | Translation, "ready" |
  | violet | `#8A2BFF` / `#9B45FF` | Voice, Natural Voice, Fix Mistakes |
  | amber | `#FF7A00` / `#FF8A00` | Keyboard, Layout, the enhanced voices, "almost ready" |
  | teal | `#00A6D6` / `#0DB8E6` | History, Keep History |
  | indigo, pink | `#4B3BFF` / `#5E50FF`, `#FF1F6E` / `#FF3A80` | spare, for a new area; pink for the tip heart |
  | grey | `#8E8E95` | every secondary row |

  An area keeps its colour on every page (the keyboard is amber everywhere).
- **Prefer the filled variant** (`keyboard.fill`, `speaker.wave.2.fill`) with simple, bold shapes that read in white
  at 14 pt. Newer symbols beat older near-duplicates (`arrow.trianglehead.swap`,
  `clock.arrow.trianglehead.counterclockwise.rotate.90`).
- **Symbol changes animate** (`.contentTransition(.symbolEffect(.replace))`). Icons are hidden from VoiceOver; the
  row's text says what it is.
- The tip card's heart uses the same style, larger (42 pt, pink). Once someone has tipped, the thanks wear their
  tip's image as in the App Store (`TipBadge`: a white coffee, cake or gift on amber, pink or violet), and the tips are
  put away behind a small "Tip again" under the thanks, in the text's own black or white. Its corner (`Sparkles` in `TipJar.swift`, only
  while the card has never been tipped; still with Reduce Motion): in light mode sakura petals in the heart's pink
  falling like leaves (swinging, tumbling to their paler undersides, near ones larger and crisp, far ones small and
  soft, now and then a breeze) over a faint pink light; in dark mode a small cluster of hand-drawn gold stars over a warm one, a slow
  twinkle each, one catching the light in turn.
  A tip that goes through (`TipCelebration.swift`, 3 s, drawn over the page): a flash and two rings at the heart, a
  burst from it (hearts with petals in light mode, with gold stars in dark; more for a larger tip) rising and falling
  away, their tip's image popping in and the thanks fading in; a success haptic and a VoiceOver announcement. Reduce
  Motion: no burst, a plain cross-fade.
- **The welcome tour** uses circles too: each page's large icon (96 pt), the feature and voice rows (32 pt), the start tiles.

## Settings pages

Every Settings page, the main one and each sub-page, is built from the same parts in `SettingsHome.swift`. Use
these, not `Form` or `List`:

| Part | Use |
|---|---|
| `SettingsPage(title, area:, intro:) { … }` | a sub-page: scroll view, page colour, readable column. Its name is in the intro block, which stands where a large title would (content starts at the main page's height); the bar shows the name only once the block has scrolled away. Pages without an intro get a large title. |
| `SettingsPage(title, area:)` / `.settingsBackground(area)` | one light for all of Settings (`SettingsBackdrop`): the main screen's light (`ButtonLight`, still, dimmed, and a quarter weaker again: `SettingsBackdrop.strength`, so the settings hold the eye) rising from the bottom, **grey** on the main page and the area's colour on each sub-page (Dictation blue, Recordings red, Translation green, Voice violet, Keyboard amber, History teal). The colour turns over 1 s as the page opens: the old colour's light under the new one's, cross-faded by opacity (the GPU only composites: mixing the colours frame by frame redrew the gradients on the main thread at every frame, and the tabs stuttered), never a cut. The turn's progress lives in `SettingsBackdrop` (`turn`, `turning`), not in each view: a view made mid-way (a tab come back to) stayed on the old colour: opening Settings fades the main screen's blue to grey, and opening or leaving a page fades between colours. Pages don't bring a light of their own, so nothing slides in. |
| `SettingsIntro` (made by `SettingsPage`'s `intro: .init(symbol:text:)`; the main page's status block is `SetupStatusIntro`) | the block at the top of every sub-page: the area's icon (44 pt), the page's name (title 2, bold) and one sentence on what the page is for, on glass tinted with the area's colour (18 % light, 30 % dark) |
| `SettingsSection(header, beta:) { rows } footer: { Text }` | a small-capitals heading (when it adds meaning), a glass card of rows, a one-sentence footer (only when needed) |
| `SettingsRow(title, detail, symbol, color) { value }` | icon, name, a 2–6 word detail (every sub-page row), current value, chevron when it opens a page |
| `SettingsToggle`, `SettingsPicker`, `SettingsChoice` | a switch (brand-tinted), a choice in a menu, one of a few (blue tick) |
| `SettingsAction(…, destructive:)` | does something; destructive rows are red with a bin and are always confirmed first |
| `SettingsProgressRow`, `SettingsShowMore` | a download in progress; Show More under a list cut to three |
| `SettingsDivider()` / `SettingsDivider(inset: 16)` | between rows: under the text, or full width where rows have no glyph |
| `SettingsTint` | the glyph colours: blue, green, amber, violet, red, grey |

Rules:

- **Main page.** Under its large title "Hovir Settings", the setup status as a block of its own, in the intro's
  style (`SetupStatusIntro`). When all is set up it's quiet: a green tick on green-tinted glass, "Ready to dictate", "Everything is
  set up on this iPhone.". When something is left it turns **amber**, with "!": "Almost
  ready", "Still to do: …" and the next step as a small amber capsule under it (Set Up, Allow, Get), or the download's
  percentage. Then one compact card: a row per area, with its name and what it's set to, and no detail lines (the page
  itself explains). Then Support, then About.
- **Names.** The tab is "Settings"; the main page's title is "Hovir Settings" (whose settings these are). Above all, the
  look must differ from iOS Settings.
- **Delete list items** with a visible bin on the row (confirmed first), not by swiping (cards aren't lists).
- **Every new string** gets all its translations in `Localizable.xcstrings`.

## Human-optimised settings

A settings page is read at a glance, not studied. Every page follows these rules:

0. **Every sub-page opens with its intro** (`SettingsIntro`): the area's icon, the page's name and one sentence, about twelve words,
   on what the page is for ("Everything you dictate, kept only on this iPhone."). It sits above the first card,
   names the purpose and not the controls, and is the only sentence-length text on the page.
1. **Name, value, control.** Each row is an icon, a short name and its current value or switch. You can read a page
   by scanning down its left edge.
2. **A detail line only where the name isn't enough.** Two to six words under the name, saying what the name can't:
   Fix Mistakes, "Apple Intelligence, on this iPhone"; Predictive Text, "Suggests the next word"; Input History,
   "What you dictate in other apps". **No detail** when it would repeat the name ("Speak Translation: reads each
   translation aloud"), on pickers that already show their value (Language, Layout, Voice), or on buttons (Preview,
   Add, Delete, Get). One explanation per thing: a row's detail and its section's footer never say the same, and a
   line that applies to every row in a card is one footer, not a detail on each row. The main page has none.
3. **No paragraphs.** No marketing, no credits (those go in Acknowledgements). A footer is one short sentence, and
   only for something you can't see on the page: a gesture ("To record a memo, hold the record button on the main
   screen"), a state ("Nothing you dictate is saved"), or a fact about the whole card ("Downloaded once, then works
   offline").
4. **Warnings appear only when they apply.** Something wrong (Fix Mistakes unavailable, a failed download) shows in
   red under its row while it's wrong, and is silent otherwise.
5. **Group by task, fewest cards possible.** The most-used settings come first, in one unheaded card. Then named
   groups (Corrections, More Languages). A card has a heading only when it adds meaning.
6. **One row per thing.** A download is one row: Get with its size, a bar while downloading, then ✓ with a bin.
   Not a row and a separate Delete row.
7. **Settings and actions don't share a card.** Switches and pickers go in one card. Actions with consequences go in
   their own card below: Forget Learned Words, Clear History. A download's size and its bin go on one row in a
   Storage card at the end of the page (Voice), or on the item's own row (More Languages). Destructive actions are
   red, with a bin, and always confirmed first.
8. **Compact rhythm.** Rows are at least 48 pt with 10 pt vertical padding, glyphs 30 pt, 16 pt between groups.
   Nothing is hidden to save space: compactness comes from cutting words, not features.

## History

History uses Settings' look and parts; the player (`ListenView`) keeps its own. Its content is **real Liquid Glass**
over the page's light, as Settings' (the owner's choice, December 2026, after trying "Liquid Glass lite"): the entry
cards and the stack's edges under a day's top card, an entry's text and info cards, its header card, a conversation's
bubbles, as well as its controls (chips, search, toolbar and action buttons, the Undo bar). An entry's and a
conversation's page are plain (the grouped grey), no light glowing behind. Day
headings in the system's secondary grey (`.secondaryLabel`: `.secondary` came out too faint in a list's header).

- **An open stack** turns the page black behind the list (its light going out over a second, back in 0.3 s as it folds; `StackFocus`; in light mode the list takes its dark look from halfway, so its headings stay readable) and dims the other days to half (`dimmed(_:)`), all back as it folds.
- **Stacks.** Each entry is a card of its own (`HistoryLook.cards`, real Liquid Glass, 10 pt between: a little more than the system's 8, for the glass's rim and shadow). A day of
  several entries is a stack until tapped, as notifications': its newest entry on top, the rounded lower lips of two
  more whole cards under it (`StackedCardBehind`: a soft fill, no outline, which drew sharp thin lines; each a step
  lower and narrower, hanging into the gap before the next day), "4 more"; a tap opens it into a card each, Show
  Less (white / black, not blue) in the day's heading folds it back. Searching and Select mode show every day open
  (nothing hidden). Opened days are kept for the visit. The stack is drawn on its top entry's own row (`DayStack`),
  never a row of its own, and adds no height: a swapped or resized row is crossfaded by the List (doubled text).
  Opening changes the list at once, unanimated, then the cards drop in a short way, one just after another
  (`openStack`, `tucked` for the motion, `veiled` for the fade); not from all the way under the top card: the cards
  are see-through, and travelling over each other their texts overlapped. Folding back fades them all at once as
  they rise, then the List animates the days below up into the room (`closeStack`). Never animate the List through
  the opening: it fades the new rows in over the days below as they move. Never put a modifier such as
  `onGeometryChange` on the row outside `historyCardRow()`: the List loses the row's settings and draws solid white
  rows, grey headings and its own separators. (Rows folded to nothing don't work either: a List row won't shrink
  below its minimum height.)
- **Search.** A real Liquid Glass capsule (`.glass(in:interactive:)`), interactive.
- **Tab switches.** The system's switch, no animation of our own (`TabAnimation.preset = .none`, the owner's pick).
  Two more are kept in the code for later (their Debug picker, Settings › Developer › Tab Animation, is taken out
  for now): Light (a 24 pt nudge
  in 0.18 s, the light moving along) and Slide: a tab's screen slides in 56 pt from the side of the tab left (0.28 s), fully drawn, no fade (from the right going
  right; `TabEntrance` in `HovirApp.swift`; no motion with Reduce Motion), not the system's instant swap. Every
  switch goes through `go(_:)`, which remembers the tab left (`tabFrom`). No swipe between tabs: the tab bar only (the owner's call: swiping between
  tabs was confusing; tried from the screen's edges, unreliable, then from anywhere, following the finger). The screen's light stays put, as if shared:
  only what's on it slides (`tabSlide` in the environment; `settingsBackground` and Dictate's light move back by as
  much). A new screen's own background must do the same. The app opening, the first screen comes from in front
  instead: 8 % larger and a little higher, settling into place. The light's colour fades over 1 s from the tab left
  to the new one's, as between Settings' pages: one `SettingsBackdrop` for the whole app (`RootView`), History's
  pages on it too. Dictate draws its own light, so each side lays the other's over its own and fades it away
  (Dictate: `arriveFromTab`; the others: `SettingsBackdrop.fadeFromMain`, a copy of Dictate's resting light, in
  `SharedLight`, without the ring around the record button (a blue circle where there's no button), gone in 0.4 s). A list's background is drawn inside the list and clipped at its edge: mid-slide that left a hard
  vertical edge and a dark strip, so `TabEntrance` draws `SharedLight` behind the sliding screen as well (History,
  Settings).
- **The list.** The page's still light in grey, as Settings' main page (`.settingsBackground(.grey)`; the owner's choice: teal stays History's colour in Settings and on its icons). Each day is one glass
  card, as Settings' sections: a small-capitals heading over it, its entries as rows with inset dividers between
  them. Each row draws only its slice of the card (`CardSlice`: the first rounds the top corners, the last the
  bottom), so the list stays lazy at any length; a slice's glass runs on past a join and is cut off there, so only the
  card's real edges show a rim. A swipe slides one row. The entry open beside the list (two panes) is tinted blue; a
  pressed row is shaded, as Settings' rows.
- **Icons.** Each kind's symbol is white on a circle of its colour (`KindBadge` → `SettingsGlyph`), from Settings'
  bright set (`HistoryView.tint`): voice note blue, keyboard amber, conversation green, article violet. Select mode
  puts its tick circle before it; nothing else moves.
- **Filter chips.** Glass capsules with the kind's icon in its colour; the chosen one solid. The kinds after All are in the user's order: held, a chip lifts (larger, a shadow); slid sideways, it passes the chips whose middle the finger crosses, they making room; let go, the order is kept (`KindChipOrder`, saved as `historyKindOrder`; VoiceOver: Move Left / Right). Not SwiftUI's drag and drop: it never started inside the list. The hold is UIKit's long press (`ChipHold`, a `UIGestureRecognizerRepresentable`): a touch that moves before it fires is the row's, which scrolls (SwiftUI's press-then-drag claimed every touch on a chip, and the row stopped scrolling); ended or cancelled, it lets the chip go. A held chip's place is worked out from the chips' widths (`KindChipOrder.middles`), never measured mid-hold: its own shift showed in its measure, which shifted it further, thousands of times a second, and the app hung.
- **Date filter.** The toolbar's filter button (filled while on): Any Time, Today, Last 7 Days, Last 30 Days, or
  Custom Range… (a sheet: From and To as Settings rows). While on, a blue glass chip above the list names the days;
  tap it to change them, × to show every day again (`HistoryDateRange`: whole days, both ends kept).
- **Groups** (`HistoryGroups`, `history-groups.json` beside `history.json`): the user's own, each a name and one
  of Settings' bright colours; an entry can be in several. Chips in the kinds' line, after them (one line, scrolling
  sideways): each group's folder in its colour, its name and count; a tap shows only it (filled with its colour), again
  shows all; All clears kind and group. A long tap picks a group's chip up: dropped on another, it takes that place;
  let go without moving: Edit, Delete Group (its entries stay). The line ends in New Group (named while there are
  none, then just +). Entries go in
  from Select mode (Add to Group in the bottom bar: a group, or New Group… made with them in it) or an open entry's
  ⋯ menu (each group ticked, a tap puts it in or takes it out). Inside a group, swipe › Remove from Group, and Select
  offers Remove from "…". A row shows its groups as small dots of their colours; an open entry lists them as a
  Groups fact. Entries deleted for good leave their groups. The group sheet (`GroupSheet`): the name with the
  folder glyph in the chosen colour, and the colours as circles, in one Settings card.
- **An open entry** (`DictationDetail`): the light in its kind's colour (`HistoryView.area`); its intro block
  (`SettingsIntro`: the kind's icon and name, the date and time), the name in the bar once it has scrolled away
  (`settingsTitle(_, inIntro: true)`); its facts in a separate card of Settings rows with grey icons (Language,
  Length or Source, Words, Groups). Tinted and clear glass are never joined into one element. Then the actions: Play /
  Listen, the main one (the play symbol in a white disc, a recording's length, blue glass with a soft blue glow),
  and clear glass circles for Copy, Share (with a recording kept: a choice of Text or Audio) and Rewrite. Then the
  saved text on a glass card headed "Text" (icon and heading in the kind's colour, as the translation below it has
  its own), taking all the room left on the screen, however short the text.
- **A conversation** (`ConversationDetail`): green light; its intro block (languages · date · phrases); each
  phrase a glass bubble on its speaker's side, the other speaker's tinted blue.

