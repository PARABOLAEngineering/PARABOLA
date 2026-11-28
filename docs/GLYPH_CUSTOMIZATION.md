# Planet Glyph Customisation

PARABOLA ships exactly **two glyph packs**, both built from text so there is no
icon artwork to maintain:

| Pack | Look | Default |
| :--- | :--- | :--- |
| **Classic Symbols** | Unicode astrological glyphs (☉ ☽ ☿ ♀ ♂ ♃ ♄ …) | yes |
| **Emoji Pack** | Colour emoji bodies with live Sun/Moon phases | optional |

Either pack can be overridden per body with a typed symbol, imported artwork or
a custom colour, and the Sun/Moon can be live in both packs.

### Emoji pack

| Body | Emoji |
| :--- | :--- |
| Sun | ☀️ default, 🌅 sunrise, 🌄 sunset, 🏜️ noon, 🌇 late afternoon (dynamic) |
| Moon | 🌙 default; dynamic phases 🌑 🌒 🌓 🌔 🌕 🌖 🌗 🌘 |
| Mercury | 🦜 |
| Venus | 💜 |
| Mars | 🔪 |
| Jupiter | 🙏 |
| Saturn | 🪐 |
| Rahu / North Node / Mean & True Node | 🐲 |
| Ketu / South Node | 🐍 |

Uranus, Neptune, Pluto and the asteroids keep their classic glyphs in the emoji
pack. Emoji render through the platform colour-emoji font; the per-body colour is
still stored and applied to text/artwork overrides.

## Kawaii Blossom theme

The **Kawaii Blossom** built-in palette (Appearance → Themes) is the gentle
pink companions to the emoji pack: Material 3 pink surfaces (`#FFF1F6`
background, white cards, `#D81B60` primary), soft plum type, 24 px rounded
corners and sakura-pink borders. It is a light theme, passes the same WCAG AA
audit as every built-in palette, and works with either glyph pack.

## What users can change

| Control | Where | Result |
| :--- | :--- | :--- |
| Dynamic Sun & Moon | Appearance → Planet Glyphs & Colors | Moon renders its true phase; Sun renders day/night plus sunrise/sunset near the horizon |
| Per-body symbol | Row → text button | Any Unicode character, emoji or short text (up to 8 characters) |
| Per-body artwork | Row → image button | PNG, JPG, WebP or SVG copied into `PARABOLA_VAULT/glyphs/` |
| Per-body colour | Row → palette button | `#RRGGBB` applied to text, raster art and SVG art |
| Reset one / all | Row undo / sheet Reset all | Restores the theme glyph |

Overrides live in `ui_preferences.json` under
`chartAppearance.glyphs` (`pack`, `dynamicSunMoon`, `overrides`) and travel with
Vault backups (`glyphs/` is included in backup scope). The Rust intent bus
exposes them as:

- `SetGlyphPreferences` — replace the whole glyph configuration.
- `ImportGlyphImage` — copy/validate artwork for one body.
- `theme glyphs --pack emoji` — switch packs.
- `theme glyphs --body Sun --text 🌞 --color '#FFD60A'` — CLI parity.
- `theme glyphs --body Moon --image ~/moon.svg` — CLI import.

## Resolution order

For each body the wheel resolves:

1. `asset` (imported artwork), then
2. `text` (typed symbol), then
3. the theme's classic glyph.
4. `color` applies to any of the three.
5. If dynamic Sun/Moon is on and the body has no `asset`/`text` override,
   the Sun and Moon use their live vector rendering.

The classic pack uses the Icons8 sunrise/sunset glyphs
([icons8.com](https://icons8.com)) near the horizon — the only full-colour
bundled artwork, used under the Icons8 free licence with attribution in Open
Source Licenses and `THIRD_PARTY_NOTICES.md`. The emoji pack uses its own
`🌅`/`🌄` emoji instead. Imported raster and SVG artwork is tinted to the
selected body colour.

## Dynamic Sun and Moon

- **Moon** uses the true Sun–Moon elongation (the same longitudes already in the
  chart payload), so the illuminated fraction and waxing/waning limb match the
  chart moment. Southern-hemisphere charts mirror the lit limb.
- **Sun** derives altitude and hour angle from the chart's ARMC, latitude, true
  obliquity and solar longitude; no extra ephemeris call is made. Within ±6° of
  the horizon and east of the meridian it is sunrise; west of the meridian it is
  sunset. Above +6° it is noon within ±25° of the meridian, late afternoon west
  of that, and morning/day east of it; below −6° it is night. The classic pack
  paints vectors and the Icons8 icons; the emoji pack picks the matching emoji.

## Artwork pipeline

Raster imports are decoded in Rust (`image`), converted to square 256 px RGBA
with white ink and alpha coverage, then cropped/padded/centred so different
source framings share one optical size. This makes flat screenshots tint
correctly instead of painting an opaque block. SVG imports are validated (no
scripts, entities, remote references) and stored as vector; the UI decodes them
with `flutter_svg` and paints them as a cached `Picture`, so zooming stays crisp.

Limits: 4 MiB per file, 40 overrides, 96-character asset names. Files are
content-hashed, so re-importing the same artwork does not overwrite a glyph
still referenced by an older backup.

## Interactivity guarantee

Custom glyphs are painted at the **same centre** as the classic glyph and only
the visual is substituted. Planet hit-testing, drag selection, tap targets,
degree labels, leader lines, retrograde/OOB badges and the semantic focus nodes
are unchanged. Artwork decode happens off the paint path; the cache bumps a
`ValueNotifier` that repaints the wheel in place, never rebuilding or replacing
the gesture layer.
