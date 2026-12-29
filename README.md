# VHS Desktop Icons

![Folder and alias icons made with the kit, shown large](media/1-what-it-is.png)

Custom icons for folders and aliases on macOS, installed as a Claude Code skill. Each icon is a tabbed
folder or a rounded square, with a two-tone gradient, a glass effect, a white symbol and, on aliases,
a badge. You can preview the icons before applying them, and bring the earlier ones back. It also
works from the terminal without Claude.

![Layers of an icon: gradient, glass highlight, rim, symbol, color bar and alias badge](media/2-anatomy.png)

The exact measures are in [`icon-style/estilo.md`](icon-style/estilo.md).

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/Vicentehersant/vhs-desktop-icons/main/install.sh | bash
```

It is a good idea to [read the script](install.sh) before you run it. You can also clone the
repository and run `bash install.sh` inside it.

It needs macOS 14 or later and Swift, which comes with Xcode or the Command Line Tools
(`xcode-select --install`). The skill goes to `~/.claude/skills/desktop-icons`. Installing changes no
icon.

## Use with Claude Code

Type `/desktop-icons`, or ask for it:

> Give my Desktop folders new icons

Claude lists the names and kinds of your items, proposes a symbol and color for each, and shows you a
preview. It applies the icons only after you agree. You can ask it to undo them later.

## Use without Claude

Run these from the installed folder or from a clone. First make your own list of items. The one in
`icon-style/items.json` holds example names.

```bash
cd ~/.claude/skills/desktop-icons
mkdir -p ~/Library/Application\ Support/vhs-desktop-icons
cp -n icon-style/items.json ~/Library/Application\ Support/vhs-desktop-icons/
open -e ~/Library/Application\ Support/vhs-desktop-icons/items.json
```

Replace the examples with the names of your items. Then:

```bash
ITEMS=~/Library/Application\ Support/vhs-desktop-icons/items.json

# Preview every icon on one sheet. No icon changes
scripts/desktop-icons --items "$ITEMS" --preview ~/Downloads/icons-preview.png

# Dry run: list what would change
scripts/desktop-icons --items "$ITEMS" --dry-run

# Apply to the Desktop
scripts/desktop-icons --items "$ITEMS"

# Apply to another folder
scripts/desktop-icons ~/Documents/Projects --items "$ITEMS"
```

**Without a folder, the script works on your Desktop (`~/Desktop`).** A matching item gets the new
icon, even if it already had a custom one. The earlier icon is saved first. Nothing is moved, renamed
or deleted.

| Option | What it does |
| --- | --- |
| `--originals` | Puts the icons, without the badge, on the original folders that your aliases point to. **They can be anywhere on your disk.** Run it with `--dry-run` first to see the paths |
| `--fetch-glyphs` | Downloads missing symbols from the official [Phosphor](https://github.com/phosphor-icons/core) repository |
| `--only <name>` | Works on one item. Can be repeated |
| `--force` | Replaces an existing preview file |
| `--help` | Lists every option |

![The same items before and after running the script](media/4-before-and-after.png)

## Undo

```bash
~/.claude/skills/desktop-icons/scripts/desktop-icons --restore
```

This brings back the icon each Desktop item had before, or the standard one if it had none. For
another folder, add its path. Add `--originals` for original folders, or `--dry-run` to look first.
To restore everything changed so far, in any folder:

```bash
~/.claude/skills/desktop-icons/scripts/desktop-icons --restore --all
```

If an item got a different icon after this script changed it, restore leaves it alone unless you add
`--force`.

You can also remove an icon by hand: select the item in Finder, choose File > Get Info, click the
small icon at the top left and press Delete. This gives the standard icon, not an earlier custom one.

## Update and uninstall

To update, run the install command again. If you edited an installed file and the new version differs,
your copy is kept next to it with `.yours-` in its name.

```bash
bash ~/.claude/skills/desktop-icons/uninstall.sh
```

The uninstaller asks whether to bring the earlier icons back. `--restore` or `--keep-icons` answers in
advance. Your item lists, downloaded symbols and any saved icons not yet restored stay in
`~/Library/Application Support/vhs-desktop-icons`.

## Add a symbol or palette

An entry in your items file looks like this:

```json
{ "name": "Projects", "glyph": "star", "preset": "ocean" }
```

`name` is the name of the item and `preset` is a palette. `glyph` is a
[Phosphor](https://phosphoricons.com) symbol name such as `book-open`. If it is not in the kit, add
`--fetch-glyphs` to your command. The optional `shape` is `folder` (the default) or `squircle`.
Aliases get the badge automatically; `"alias": "true"` or `"false"` forces it.

For new palettes, write a file like [`icon-style/presets.json`](icon-style/presets.json), with `top`,
`bottom`, `glow` and `bar` as hex colors, and pass it with `--presets <file>`.

![The color palettes included in the kit](media/3-palettes.png)

## Contents

| Path | What it is |
| --- | --- |
| `SKILL.md` | Instructions that Claude Code follows |
| `install.sh`, `uninstall.sh` | Install and remove the skill |
| `scripts/desktop-icons` | Checks macOS and Swift, then runs the script below |
| `scripts/set_desktop_icons.swift` | Draws, previews, applies and restores icons |
| `icon-style/items.json` | Example list of items |
| `icon-style/presets.json` | Color palettes |
| `icon-style/estilo.md` | Style specification |
| `assets/icons/phosphor-duotone/` | Phosphor symbols included, duotone weight |

## Known limits

- Apps, packages and symbolic links are skipped.
- Each run handles one folder and does not search its subfolders.
- Restore finds an item renamed in the same folder, but not one moved elsewhere.
- `--originals` works only when the original is a folder that can be found. It does not mount disks.
- Saved icons stay on the Mac where you applied them.
- A custom icon on a folder is stored in a hidden file inside it, named `Icon` plus a carriage return.

## License

The code is [MIT](LICENSE), Copyright (c) 2026 Vicente Hernaiz. The Phosphor icons are also MIT, with
their notice in [`assets/icons/phosphor-duotone/LICENSE`](assets/icons/phosphor-duotone/LICENSE).
