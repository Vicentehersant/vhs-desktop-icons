# Icon style

How every icon in this kit is built. Colors are in `presets.json`, and `items.json` says which symbol
and palette each item gets. The generator is `scripts/set_desktop_icons.swift`. Sizes below are in
pixels on the 512 px canvas.

## Specification

- **Canvas:** 512 × 512.
- **Background:** vertical gradient from `top` (at the top) to `bottom` (at the bottom).
- **Glass effect:**
  - Radial glow in the `glow` color (alpha 0.25) from the upper left, radius 380.
  - Translucent white layer over the upper half: alpha 0.18 at its top fading to 0 at 230 px above the
    bottom of the canvas. Its top is at 470 px on `folder` and 484 px on `squircle`.
  - 3 px inner rim: white (alpha 0.55 at the top to 0.05 at the bottom), then a darkening toward the
    bottom (black, alpha 0 to 0.30).
- **Symbol:** Phosphor icon in duotone weight (MIT license), painted white at 96% opacity, with a
  soft shadow (offset 6 px down, blur 14 px, alpha 0.35). It is 230 px on `folder` and 260 px on
  `squircle`.
- **Color bar:** 80 × 6 px, radius 3, color `bar`, centered. Its lower edge is 46 px above the bottom
  of the canvas on `folder` and 88 px on `squircle`.

## Shapes

- **`folder` (default):** a body 456 px wide and 340 px tall with 90 px corners, 28 px from the sides
  and bottom of the canvas. On the top left it has a tab 172 px wide and 40 px tall, with elliptical
  corners (60 × 30) and a concave join to the body (40 × 10).
- **`squircle`:** a 456 px rounded square, 28 px from each edge, with 110 px corners and no tab.

Corners follow a superellipse curve with exponent 4.2, close to the continuous corners of macOS.

## Alias badge

Drawn on items that are aliases. `"alias": "true"` or `"false"` in the items file forces it on or
off. It is a white circle, 96 px across, in the lower left corner and slightly outside the folder body,
with a soft shadow. Inside is a dark arrow pointing up and to the right. With `--originals` the badge
is left out.

## Palettes (`presets.json`)

| Preset | Tone | Suggested use |
| --- | --- | --- |
| `ocean` | cyan blue to deeper blue | Main item |
| `red` | red | Portfolio and main work |
| `orange` | orange | Work in progress |
| `gold` | gold | Season or events |
| `lime` | lime to olive green | Study |
| `emerald` | emerald to teal | Submissions and applications |
| `navy` | navy | Documents |
| `iris` | violet to blue | Inspiration and creative resources |
| `graphite` | gray | Tools and utilities |

A palette has four fields: `top`, `bottom`, `glow` and `bar`, in hex. Avoid black in the
gradient, which causes banding and muddy grays. When you add a palette, check that it does not look
like an existing one.

## Make a new icon

1. Find the symbol in Phosphor (duotone) and save the SVG as
   `assets/icons/phosphor-duotone/<name>.svg`.
2. Add an entry to your items file with `name`, `glyph` (the SVG name without extension) and
   `preset`. Add `shape` if you want `squircle`.
3. From the kit folder, run `scripts/desktop-icons [folder] --items <file> [--originals]`. Add
   `--preview <path>` to see the icons first.

The folder defaults to `~/Desktop`. The script replaces the custom icon of each matching item and
saves the earlier one first. See [how to undo it](https://github.com/Vicentehersant/vhs-desktop-icons#undo).
