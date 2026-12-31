# SoulStream Color System

## Palette overview

| Token | Light | Dark | WCAG | Permitted uses |
|-------|-------|------|------|----------------|
| `soulStreamAccent` | `#0B7E8C` | `#5CE1E6` | ~4.8:1 on white, ~10.8:1 on dark (AA) | Play button, scrubber progress, active shuffle/repeat toggle, tappable artist name |
| `soulStreamAccentSecondary` | `#6CCFD9` | `#8BE6EC` | decorative only | Gradient stop alongside `soulStreamAccent`, tinted backgrounds |
| `soulStreamAccentText` | white | white | — | Text/icons placed on an accent-filled surface |
| `soulStreamCoverShadow` | rgba(0,0,0,0.15) | transparent | — | Shadow on cover art in light mode |
| `soulStreamCoverBorder` | — | white 8% | — | Thin border on cover art in dark mode (replaces invisible shadow) |

## Rules

1. **`soulStreamAccent` is strictly for primary interactive elements.** It must never appear on body copy, captions, metadata labels, section headers, or timestamps.
2. **Accent contrast meets AA on both light and dark surfaces** (~4.8:1 against white; ~10.8:1 against dark). The teal comes from the left wave of the brand gradient; still reserve the accent for primary interactive elements per rule 1.
3. **Text and backgrounds use SwiftUI semantic colors** (`Color.primary`, `Color.secondary`, `Color(.systemBackground)`, etc.). Do not add custom colors for text or backgrounds unless there is a concrete, justified need.
4. **Do not add new custom colors without updating this document.**

## Dark mode behavior

- Shadows on cover art are invisible against dark backgrounds. Use `.soulStreamCoverStyle()` on all cover art views — it automatically switches to a 1pt border in dark mode.
- `soulStreamAccentSecondary` is lighter in dark mode to maintain perceived brightness.

## Adding a new color

1. Add the color set to `Assets.xcassets` with both Any and Dark Appearance variants.
2. Add a usage rule to this table.
3. Do not add a manual `Color` extension — Xcode generates `Color.<assetName>` automatically.

## Playlist artwork backgrounds

Immersive playlist pages use an image-derived background instead of a fixed asset colour.
PlaylistArtworkPalette preserves the sampled bottom-edge hue and limits its largest sRGB component
to 0.22. Missing artwork starts with a neutral 0.06 background. This keeps white titles and 65–70%
white secondary text readable even when the original cover is bright. At the brightest permitted
neutral background, contrast is about 11.7:1 for white and 6:1 for the 65% secondary text.

The original cover remains unmodified in the cache; a view gradient handles the transition into the
page. Manual theme overrides provide the source hue and receive the same dark treatment.
