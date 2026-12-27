#!/usr/bin/env bash
# Stow packages must find binaries via PATH, never by /nix/store path: store paths
# change on every update and break once garbage-collected.
# Usage: no-store-paths.sh [repo-root]
set -euo pipefail
cd "${1:-.}"

packages=()
while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    packages+=("${line%%:*}")
done < packages.config

if grep -rn --exclude-dir=synced '/nix/store' "${packages[@]}"; then
    echo "✗ Stow packages reference /nix/store (use PATH or a profile path instead)"
    exit 1
fi
