#!/usr/bin/env bash
# Dry-run `stow` for every packages.config entry into a scratch $HOME, the same
# way dotfiles.sh does. Fails on a missing package dir or a stow conflict.
# Usage: stow.sh [repo-root]
set -euo pipefail
repo="$(cd "${1:-.}" && pwd)"
home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
xdg="$home/.config"
mkdir -p "$xdg/zsh"   # dotfiles.sh pre-creates this so stow links files, not the dir

status=0
while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    package="${line%%:*}"
    target="$home"
    [[ "$line" == *:* ]] && target="${line#*:}"
    target="${target//\$HOME/$home}"
    target="${target//\$XDG_CONFIG_DIR/$xdg}"

    if [[ ! -d "$repo/$package" ]]; then
        echo "✗ missing package dir: $package"
        status=1
        continue
    fi
    mkdir -p "$target"
    (cd "$repo" && stow --no --restow --dir="$repo" --target="$target" "$package") \
        || { echo "✗ stow conflict: $package"; status=1; }
done < "$repo/packages.config"

exit "$status"
