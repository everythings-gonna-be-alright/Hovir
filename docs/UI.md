# Hovir UI system

How Hovir looks, and the rules new screens follow. Code: `Shared/Theme.swift` (colours, spacing, radii, type),
`Shared/Glass.swift` (Liquid Glass and its fallbacks), `App/Settings/SettingsHome.swift` (the settings parts).

## Foundations

- **Colours.** `Color.brand` (blue) for actions and anything chosen; `Color.accent` (yellow) for highlights and the
  Beta badge; `Color.live` (red) for recording and destructive actions; History's kind colours
  (`HistoryView.color`: blue voice note, amber keyboard, green conversation, violet article). Nothing else: no system
  `.orange`, `.pink`, `.teal`, `.purple` and so on.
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

- **Prefer the filled variant** (`keyboard.fill`, `speaker.wave.2.fill`) where there is one. Newer symbols beat older
  near-duplicates (`arrow.trianglehead.swap`, `clock.arrow.trianglehead.counterclockwise.rotate.90`).
- **Hierarchical rendering** (`.symbolRenderingMode(.hierarchical)`): the symbol's layers in shades of one colour,
  which gives depth without extra colours.
- **Row glyphs** (`SettingsGlyph`): 14 pt semibold symbol on a flat 30 pt circle of its colour (one solid tint,
  13 % light / 22 % dark; no gradient, edge or glass). They are round and pale on purpose. **Never** draw a white symbol on a solid
  coloured rounded square: that is iOS Settings' look, and App Review rejected it under guideline 5.2.5.
- **Symbol changes animate** (`.contentTransition(.symbolEffect(.replace))`). Decorative glyphs are hidden from
  VoiceOver; the row's text says what it is.
- The tip card's heart uses the same style, larger (42 pt).

## Settings pages

Every Settings page, the main one and each sub-page, is built from the same parts in `SettingsHome.swift`. Use
these, not `Form` or `List`:

| Part | Use |
|---|---|
| `SettingsPage(title) { … }` | a sub-page: scroll view, page colour, readable column, inline title |
| `SettingsSection(header, beta:) { rows } footer: { Text }` | a small-capitals heading (when it adds meaning), a flat card of rows, a one-sentence footer (only when needed) |
| `SettingsRow(title, detail, symbol, color) { value }` | glyph, name, optional ~6-word detail, current value, chevron when it opens a page |
| `SettingsToggle`, `SettingsPicker`, `SettingsChoice` | a switch (brand-tinted), a choice in a menu, one of a few (blue tick) |
| `SettingsAction(…, destructive:)` | does something; destructive rows are red with a bin and are always confirmed first |
| `SettingsProgressRow`, `SettingsShowMore` | a download in progress; Show More under a list cut to three |
| `SettingsDivider()` / `SettingsDivider(inset: 16)` | between rows: under the text, or full width where rows have no glyph |
| `SettingsTint` | the glyph colours: blue, green, amber, violet, red, grey |

Rules:

- **Main page.** One compact card: a row per area, with its name and what it's set to, and no detail lines (the
  page itself explains). Then Support, then About. About's first row is the setup status (`SetupStatusRow`), one row
  only: ready (a green seal), or what's left with the next step's button.
- **Names.** The tab is "Settings"; the main page's title is "Hovir Settings" (whose settings these are). Above all, the
  look must differ from iOS Settings.
- **Delete list items** with a visible bin on the row (confirmed first), not by swiping (cards aren't lists).
- **Every new string** gets all its translations in `Localizable.xcstrings`.

## Human-optimised settings

A settings page is read at a glance, not studied. Every page follows these rules:

1. **Name, value, control.** Each row is a glyph, a short name and its current value or switch. You can read a page
   by scanning down its left edge.
2. **Text only where it changes the decision.** Add words only when the row's name isn't enough to choose. If removing
   a sentence wouldn't change what someone picks, remove it. No paragraphs, no marketing, no credits (those go in
   Acknowledgements), no explaining the obvious ("Puts the text on the clipboard" under Copy When Finished).
3. **Short and in place.** A clarification is a `detail` line of about six words under the row's name ("Apple
   Intelligence, on this iPhone"), not a footer. A footer is one short sentence, and only for something you can't
   see on the page: a gesture ("To record a memo, hold the record button on the main screen"), a state ("Nothing you
   dictate is saved"), or what a download is ("Downloaded once, then works offline").
4. **Warnings appear only when they apply.** Something wrong (Fix Mistakes unavailable, a failed download) shows in
   red under its row while it's wrong, and is silent otherwise.
5. **Group by task, fewest cards possible.** The most-used settings come first, in one unheaded card. Then named
   groups (Corrections, More Languages). A card has a heading only when it adds meaning.
6. **One row per thing.** A download is one row: Get with its size, a bar while downloading, then ✓ with a bin.
   Not a row and a separate Delete row.
7. **Destructive actions come last,** red with a bin, and are always confirmed first.
8. **Compact rhythm.** Rows are at least 48 pt with 10 pt vertical padding, glyphs 30 pt, 16 pt between groups.
   Nothing is hidden to save space: compactness comes from cutting words, not features.
