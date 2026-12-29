#!/bin/bash
# Removes the desktop-icons skill. Offers to bring back the earlier icons first.
#   bash ~/.claude/skills/desktop-icons/uninstall.sh [--restore | --keep-icons]
set -euo pipefail

MANIFEST=".vhs-desktop-icons-manifest"
stop() { printf 'Error: %s\n' "$1" >&2; exit 1; }

main() {
  local choice="" here dest data
  case "${1:-}" in
    "") ;;
    --restore) choice=restore ;;
    --keep-icons) choice=keep ;;
    *) stop "unknown option $1. Use --restore or --keep-icons. Nothing was changed." ;;
  esac

  here="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" && pwd -P)"
  if [ -n "${DESKTOP_ICONS_SKILL_DIR:-}" ]; then dest="$DESKTOP_ICONS_SKILL_DIR"
  elif [ -f "$here/$MANIFEST" ]; then dest="$here"
  else dest="$HOME/.claude/skills/desktop-icons"; fi
  case "$dest" in /*) ;; *) dest="$PWD/$dest" ;; esac
  dest="${dest%/}"
  if [ -L "$dest" ] || [ ! -f "$dest/$MANIFEST" ]; then
    stop "there is no desktop-icons skill installed by install.sh in $dest. Nothing was changed."
  fi
  [ -z "$(find "$dest" -type l)" ] || stop "there are symbolic links inside $dest. Nothing was changed."
  if grep -qE '  (/|(.*/)?\.\.(/|$))' "$dest/$MANIFEST"; then
    stop "the list of installed files in $dest is damaged. Nothing was changed."
  fi

  data="${DESKTOP_ICONS_DATA:-$HOME/Library/Application Support/vhs-desktop-icons}"
  if grep -q '"path"' "$data/backups/index.json" 2>/dev/null; then
    if [ -z "$choice" ]; then
      if ! { : < /dev/tty; } 2>/dev/null; then
        stop "some items still have icons made with this skill. Run it again with --restore (bring back the earlier icons) or --keep-icons. Nothing was changed."
      fi
      printf 'Bring back the icons your items had before? [Y/n] ' > /dev/tty
      read -r choice < /dev/tty || stop "no answer. Nothing was changed."
      case "$choice" in [Nn]*) choice=keep ;; *) choice=restore ;; esac
    fi
    if [ "$choice" = restore ]; then
      "$dest/scripts/desktop-icons" --restore --all \
        || stop "some icons were not restored, so the skill was not removed. Fix the items above, or use --keep-icons."
    fi
  fi

  # Only files that install.sh put there and nobody edited
  local hash file
  while read -r hash file; do
    if [ -f "$dest/$file" ] && [ "$(shasum -a 256 "$dest/$file" | cut -d ' ' -f 1)" = "$hash" ]; then rm "$dest/$file"; fi
  done < "$dest/$MANIFEST"
  rm "$dest/$MANIFEST"
  find "$dest" -name .DS_Store -type f -delete
  find "$dest" -depth -type d -empty -delete

  if [ -d "$dest" ]; then
    echo "Removed the desktop-icons skill. These files are yours or were edited, so they stay:"
    find "$dest" -type f
  else
    echo "Removed the desktop-icons skill from $dest"
  fi
  if [ -d "$data" ]; then
    echo "Your items, downloaded symbols and saved icons stay in: $data"
  fi
}

main "$@"
