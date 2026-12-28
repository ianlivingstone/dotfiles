#!/usr/bin/env bash
# Syntax-check every shell file in the repo. Most are zsh, which shellcheck can't
# parse, so zsh files get `zsh -n` and bash files get `bash -n` + shellcheck.
# Usage: shell.sh [repo-root]
set -euo pipefail
cd "${1:-.}"

status=0
while IFS= read -r -d '' f; do
    case "$(head -n1 "$f")" in
        *bash*) { bash -n "$f" && shellcheck -e SC2155 "$f"; } || { echo "✗ $f"; status=1; } ;;
        *)      zsh -n "$f" || { echo "✗ $f"; status=1; } ;;
    esac
done < <(find . \( -path ./.git -o -path ./claude-code/skills/synced \) -prune \
    -o -type f \( -name '*.sh' -o -name '*.zsh' -o -name '.zprofile' \) -print0)

exit "$status"
