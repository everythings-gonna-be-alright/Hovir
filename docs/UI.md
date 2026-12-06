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
- **Row glyphs** (`SettingsGlyph`): 15 pt semibold symbol on a flat 32 pt circle of its colour (one solid tint,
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
| `SettingsSection(header, beta:) { rows } footer: { Text }` | a small-capitals heading, a flat card of rows, an explaining line under it |
| `SettingsRow(title, detail, symbol, color) { value }` | glyph, name, a line on what it holds, current value, chevron when it opens a page |
| `SettingsToggle`, `SettingsPicker`, `SettingsChoice` | a switch (brand-tinted), a choice in a menu, one of a few (blue tick) |
| `SettingsAction(…, destructive:)` | does something; destructive rows are red with a bin and are always confirmed first |
| `SettingsProgressRow`, `SettingsShowMore` | a download in progress; Show More under a list cut to three |
| `SettingsDivider()` / `SettingsDivider(inset: 16)` | between rows: under the text, or full width where rows have no glyph |
| `SettingsTint` | the glyph colours: blue, green, amber, violet, red, grey |

Rules:

- **Main page.** One row per area, each with a `detail` line saying what it holds and its current value. Then
  Support, then About. About's first row is the setup status (`SetupStatusRow`): one row only. It shows ready (a
  green seal), or what's left with the next step's button.
- **Names.** The tab is "Settings"; the main page's title is "Hovir Settings" (whose settings these are). Above all, the
  look must differ from iOS Settings.
- **Every row explains itself.** Use the `detail` line or the section footer, not a separate help screen.
- **List items are deleted** with a visible bin on the row (confirmed first), not by swiping (cards aren't lists).
- **Every new string** gets all its translations in `Localizable.xcstrings`.
