# Hovir UI system

How Hovir looks, and the rules new screens follow. Code: `Shared/Theme.swift` (colours, spacing, radii, type),
`Shared/Glass.swift` (Liquid Glass and its fallbacks), `App/Settings/SettingsHome.swift` (the settings parts).

## Foundations

- **Colours.** `Color.brand` (blue) for actions and anything chosen; `Color.accent` (yellow) for highlights and the
  Beta badge; `Color.live` (red) for recording and destructive actions; History's kind colours
  (`HistoryView.color`: blue voice note, amber keyboard, green conversation, violet article). Text, values and
  controls use only these. Settings' icons have their own bright set (`SettingsTint`, below).
- **Spacing** from `Space` (4, 8, 12, 16, 24, 32), **corners** from `Radius` (chip 10, card 20; settings cards
  `Radius.card + 4`).
- **Type.** System face; rounded only for the user's own words (`Font.transcript`) and the wordmark.
- **Surfaces.** Content sits on flat surfaces: a soft solid fill on the page colour (`Color.page`), no glass, shadow
  or gradient (`settingsSurface()`, History's flat bubbles). Liquid Glass (`.glass(in:)`) is only for controls
  floating above content: the tab bar, the player's and Dictate's controls. Floating controls go in a `bottomBar`,
  with `softScrollEdge` under them. Buttons inside content are plain bordered capsules, not glass. Plain boxes: no red badges, nothing hidden behind an icon where
  scrolling works.
- **Large screens.** Every screen's scroll view gets `.readableColumn()`; screens that split use `Panes`
  (`App/ReadableLayout.swift`).

## Icons

Hovir uses SF Symbols only, following Apple's [icon guidelines](https://developer.apple.com/design/human-interface-guidelines/icons):
simple, recognisable shapes, one consistent weight and size per context, and meaning that matches the system's.
Icons are **bright and clear**: you can tell them apart at a glance, by colour and by shape.

- **Row icons** (`SettingsGlyph`): a white symbol (14 pt semibold, monochrome) on a bright, solid 30 pt **circle**
  of its colour. Flat: no gradient, edge, shadow or glass.
- **Always a circle.** Never a rounded square: white-on-coloured-square tiles are iOS Settings' look, and App Review
  rejected that under guideline 5.2.5.
- **Colours** (`SettingsTint`): bright and opaque, each tested with white on it in light and dark mode.

  | Tint | Light / dark | Used for |
  |---|---|---|
  | blue | `#1677FF` / `#2F8CFF` | Dictation, Language, Languages, Privacy |
  | red | `#F0443A` / `#FF5147` | Recordings, destructive actions |
  | green | `#1FAD4F` / `#2BC25B` | Translation, Preview, Predictive Text, ready |
  | violet | `#8B5CF6` / `#9B6CFF` | Voice, Fix Mistakes, Autocorrect |
  | amber | `#FF8A00` / `#FF9500` | Keyboard, Stop After Silence, Haptics, Welcome Tour |
  | teal | `#0EA5B7` / `#1CB5C7` | History, Copy When Finished, the voice pickers |
  | pink | `#EC4899` / `#F25AA5` | Acknowledgements, Mic Key Color, the tip heart |
  | grey | `#8E8E93` / `#7C7C82` | neutral facts only: Storage Used, Source Code |

  An area keeps its colour on every page (the keyboard is amber everywhere). Neighbouring rows should differ in
  colour where possible.
- **Prefer the filled variant** (`keyboard.fill`, `speaker.wave.2.fill`) with simple, bold shapes that read in white
  at 14 pt. Newer symbols beat older near-duplicates (`arrow.trianglehead.swap`,
  `clock.arrow.trianglehead.counterclockwise.rotate.90`).
- **Symbol changes animate** (`.contentTransition(.symbolEffect(.replace))`). Icons are hidden from VoiceOver; the
  row's text says what it is.
- The tip card's heart uses the same style, larger (42 pt, pink).

## Settings pages

Every Settings page, the main one and each sub-page, is built from the same parts in `SettingsHome.swift`. Use
these, not `Form` or `List`:

| Part | Use |
|---|---|
| `SettingsPage(title) { … }` | a sub-page: scroll view, page colour, readable column, inline title |
| `SettingsSection(header, beta:) { rows } footer: { Text }` | a small-capitals heading (when it adds meaning), a flat card of rows, a one-sentence footer (only when needed) |
| `SettingsRow(title, detail, symbol, color) { value }` | icon, name, a 2–6 word detail (every sub-page row), current value, chevron when it opens a page |
| `SettingsToggle`, `SettingsPicker`, `SettingsChoice` | a switch (brand-tinted), a choice in a menu, one of a few (blue tick) |
| `SettingsAction(…, destructive:)` | does something; destructive rows are red with a bin and are always confirmed first |
| `SettingsProgressRow`, `SettingsShowMore` | a download in progress; Show More under a list cut to three |
| `SettingsDivider()` / `SettingsDivider(inset: 16)` | between rows: under the text, or full width where rows have no glyph |
| `SettingsTint` | the glyph colours: blue, green, amber, violet, red, grey |

Rules:

- **Main page.** One compact card: a row per area, with its name and what it's set to, and no detail lines (the
  page itself explains). Then Support, then About.
- **The setup status is special** (`SetupStatusRow`), the one card in Settings that looks unlike the rest: it sits
  first under About, as a card of its own in a solid colour with white text and a white circle icon. **Green** with a
  seal: "Ready to dictate". **Amber** with "!": "Almost ready – Still to do: …", plus the next step as a white capsule
  button in the card's colour (Set Up, Allow, Get), or the download's percentage. No other card is solid colour, so
  the state stands out at a glance.
- **Names.** The tab is "Settings"; the main page's title is "Hovir Settings" (whose settings these are). Above all, the
  look must differ from iOS Settings.
- **Delete list items** with a visible bin on the row (confirmed first), not by swiping (cards aren't lists).
- **Every new string** gets all its translations in `Localizable.xcstrings`.

## Human-optimised settings

A settings page is read at a glance, not studied. Every page follows these rules:

1. **Name, value, control.** Each row is an icon, a short name and its current value or switch. You can read a page
   by scanning down its left edge.
2. **Every row on a sub-page explains itself in one short line.** That's a `detail` of two to six words under the
   name, saying what it does or why you'd want it, not repeating the name: Stop After Silence, "Stops when you go
   quiet"; Key Haptics, "A light tap on each key". Short and sharp: no full sentences, no "This setting…". The main
   page has no detail lines; it stays a compact index, and each page explains its own rows.
3. **No paragraphs.** Nothing beyond the detail lines: no marketing, no credits (those go in Acknowledgements), no
   restating what the details say. A footer is one short sentence, and only for something you can't see on the
   page: a gesture ("To record a memo, hold the record button on the main screen") or a state ("Nothing you
   dictate is saved").
4. **Warnings appear only when they apply.** Something wrong (Fix Mistakes unavailable, a failed download) shows in
   red under its row while it's wrong, and is silent otherwise.
5. **Group by task, fewest cards possible.** The most-used settings come first, in one unheaded card. Then named
   groups (Corrections, More Languages). A card has a heading only when it adds meaning.
6. **One row per thing.** A download is one row: Get with its size, a bar while downloading, then ✓ with a bin.
   Not a row and a separate Delete row.
7. **Destructive actions come last,** red with a bin, and are always confirmed first.
8. **Compact rhythm.** Rows are at least 48 pt with 10 pt vertical padding, glyphs 30 pt, 16 pt between groups.
   Nothing is hidden to save space: compactness comes from cutting words, not features.
