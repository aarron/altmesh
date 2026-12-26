# AltMesh design system

References: Eron Henderson's Soundbites and Teenage Engineering hardware. The app should feel like a well-made instrument: warm, plain, and quick to read outdoors.

## Color

| Role | Dark | Light | Use |
|---|---|---|---|
| Background | `#121410` | `#E6E0D2` | Screens |
| Surface | `#1B1E18` | `#EFEADF` | Tab bar, tags, map |
| Key | `#262A22` | `#D9D2C1` | Buttons at rest |
| Line | `#383D32` | `#BFB7A3` | Dividers, key edges |
| Text | `#ECEAE0` | `#23241C` | Names, values |
| Text, secondary | `#A9AC9C` | `#5C5A4B` | Ages, distances, message previews |
| Accent (amber) | `#E59C42` | `#8A4B0C` | Selected, primary action, unread |
| Live (sage) | `#8CB86C` | `#345A1E` | Connected, online |
| Fault (brick) | `#EA7A5C` | `#98301A` | Errors, disconnected, destructive |

- Amber is the only accent. It never means "warning". Cautions use words and an icon.
- Color is never the only signal: state always has a word or a shape too.
- All text must pass WCAG AA. Soundbites' faintest greys do not, so ours are lighter.

## Type

- Monospaced for titles, names, labels and numbers.
- System font for message text, previews and explanations.
- Everything scales with Dynamic Type. Sentence case; no all-caps labels.
- Preferred face: JetBrains Mono (SIL Open Font License). Fallback: the system monospaced font.

## Parts

| Part | Description |
|---|---|
| Key | 44 pt or taller, 6 pt corners, 3 pt lower edge that flattens when pressed. Amber when selected. |
| Tag | Boxed short name, 4 pt corners. Neutral; amber outline when selected. |
| Row | Tag, name and detail, then age and signal on the right. Selected rows get an amber tint and leading edge. |
| Meter | Segments. Five for signal, twenty for gauges. Only for values with a real maximum, always beside the number. |
| Display | The lit panel on Radio for live readings. Dark in both themes. One per screen at most. |
| Status | Live dot and radio name, top right. Opens Radio. |

## Icons

Central, square, outlined, radius 0, stroke 1.5: the same set Design Better uses.

Central's license does not allow the icons to be shared publicly, and this repository is public. The icon files stay in a git-ignored asset catalog. Code asks for an icon by name and uses the matching SF Symbol when the Central file is missing, so the public source still builds.
