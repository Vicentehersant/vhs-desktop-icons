#!/bin/bash
# Installs the desktop-icons skill for Claude Code. It does not change any icon.
#   curl -fsSL https://raw.githubusercontent.com/Vicentehersant/vhs-desktop-icons/main/install.sh | bash
# or, from a clone: bash install.sh
#
# DESKTOP_ICONS_SKILL_DIR   where to install (default: ~/.claude/skills/desktop-icons)
# DESKTOP_ICONS_TARBALL     archive to download instead of the main branch
set -euo pipefail

REPO="Vicentehersant/vhs-desktop-icons"
MANIFEST=".vhs-desktop-icons-manifest"   # marks a folder as this skill and lists what was installed
work="" stage=""

stop() { printf 'Error: %s\n' "$1" >&2; exit 1; }
cleanup() {
  if [ -n "$work" ]; then rm -rf "$work"; fi
  if [ -n "$stage" ]; then rm -rf "$stage"; fi
}
sum() { shasum -a 256 "$1" | cut -d ' ' -f 1; }

# Everything is inside main, called on the last line: a cut download runs nothing.
main() {
  [ "$(uname -s)" = Darwin ] || stop "this skill only works on macOS."
  local version
  version="$(sw_vers -productVersion)"
  [ "${version%%.*}" -ge 14 ] || stop "macOS 14 or later is needed; this Mac has $version."

  local dest="${DESKTOP_ICONS_SKILL_DIR:-$HOME/.claude/skills/desktop-icons}"
  case "$dest" in /*) ;; *) dest="$PWD/$dest" ;; esac
  dest="${dest%/}"

  local updating=no
  if [ -L "$dest" ]; then
    stop "$dest is a symbolic link. Nothing was changed."
  elif [ -f "$dest/$MANIFEST" ]; then
    updating=yes
    [ -z "$(find "$dest" -type l)" ] || stop "there are symbolic links inside $dest. Nothing was changed."
    if grep -qE '  (/|(.*/)?\.\.(/|$))' "$dest/$MANIFEST"; then
      stop "the list of installed files in $dest is damaged. Nothing was changed."
    fi
  elif [ -e "$dest" ] && { [ ! -d "$dest" ] || [ -n "$(ls -A "$dest")" ]; }; then
    stop "$dest already exists and was not installed by this script. Nothing was changed. Move it, or choose another place with DESKTOP_ICONS_SKILL_DIR."
  fi

  trap cleanup EXIT
  work="$(mktemp -d)"

  # From a clone, use its files. Through curl there is no script file, so download the repo.
  local src="" self="${BASH_SOURCE[0]:-}"
  if [ -n "$self" ] && [ -f "$self" ]; then src="$(cd "$(dirname "$self")" && pwd -P)"; fi
  if [ -z "$src" ] || [ ! -f "$src/SKILL.md" ]; then
    echo "Downloading $REPO"
    curl -fsSL --proto '=https,file' --proto-redir '=https' -o "$work/repo.tar.gz" \
      "${DESKTOP_ICONS_TARBALL:-https://github.com/$REPO/archive/refs/heads/main.tar.gz}" \
      || stop "the download failed. Nothing was changed."
    mkdir "$work/repo"
    tar -xzf "$work/repo.tar.gz" -C "$work/repo" --strip-components 1 || stop "the download is damaged. Nothing was changed."
    src="$work/repo"
  fi

  local part
  mkdir -p "$(dirname "$dest")"
  stage="$(mktemp -d "$(dirname "$dest")/.desktop-icons.XXXXXX")"
  for part in SKILL.md LICENSE uninstall.sh scripts icon-style assets; do
    [ -e "$src/$part" ] || stop "the source is incomplete: $part is missing. Nothing was changed."
    cp -R "$src/$part" "$stage/"
  done
  grep -q '^name: desktop-icons$' "$stage/SKILL.md" || stop "the source is not this skill. Nothing was changed."
  [ -z "$(find "$stage" -type l)" ] || stop "the source has symbolic links. Nothing was changed."
  find "$stage" -name .DS_Store -delete
  chmod 755 "$stage" "$stage/uninstall.sh" "$stage/scripts/desktop-icons"
  (cd "$stage" && find . -type f -exec shasum -a 256 {} + | sed 's|  \./|  |' | sort -k 2) > "$work/manifest"
  mv "$work/manifest" "$stage/$MANIFEST"

  if [ "$updating" = yes ]; then
    update "$dest"
    echo "Updated the desktop-icons skill in $dest"
  else
    if [ -d "$dest" ]; then rmdir "$dest"; fi
    mv "$stage" "$dest"
    stage=""
    echo "Installed the desktop-icons skill in $dest"
  fi

  if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swift >/dev/null 2>&1; then
    echo
    echo "One thing is missing: Swift, which draws the icons. Install Apple's Command Line Tools with:"
    echo "  xcode-select --install"
  fi
  echo
  echo "No icon was changed. Open Claude Code and type /desktop-icons, or ask for new icons for your Desktop."
}

# Replaces only files this script installed. Files you edited are kept next to the new ones.
update() {
  local dest="$1" hash file stamp
  stamp="$(date +%Y%m%d%H%M%S)"
  while read -r hash file; do
    [ -f "$dest/$file" ] || continue
    if [ "$(sum "$dest/$file")" != "$hash" ]; then
      keep "$dest" "$file" "$stamp"
    elif [ ! -e "$stage/$file" ]; then
      rm "$dest/$file"
    fi
  done < "$dest/$MANIFEST"
  while read -r hash file; do
    if [ -f "$dest/$file" ] && ! cut -c 67- "$dest/$MANIFEST" | grep -qxF "$file"; then
      keep "$dest" "$file" "$stamp"
    fi
    mkdir -p "$(dirname "$dest/$file")"
    mv -f "$stage/$file" "$dest/$file"
  done < "$stage/$MANIFEST"
  mv -f "$stage/$MANIFEST" "$dest/$MANIFEST"
}

keep() {
  if [ -f "$stage/$2" ] && [ "$(sum "$1/$2")" = "$(sum "$stage/$2")" ]; then return; fi
  mv "$1/$2" "$1/$2.yours-$3"
  echo "Kept your version of $2 as $2.yours-$3"
}

main "$@"
