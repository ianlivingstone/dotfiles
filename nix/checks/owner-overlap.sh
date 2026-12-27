#!/usr/bin/env bash
# Each tool has exactly one owner: Nix (nix/packages.nix), mise (its config.toml), or
# Homebrew (Brewfile / homebrew.brews in nix/darwin.nix). Fail if a tool shows up under
# two owners: whichever comes first on PATH silently wins, which is confusing to debug.
# Usage: owner-overlap.sh [repo-root]
set -euo pipefail
cd "${1:-.}"

# mise [tools] keys, reduced to the binary-ish name: "npm:@biomejs/biome" -> biome,
# "go:golang.org/x/tools/gopls" -> gopls. Rust also owns rustup.
mise_tools=$(
    sed -n '/^\[tools\]/,/^\[/p' mise/.config/mise/config.toml \
        | grep -oE '^"?[^"= ]+"?[[:space:]]*=' \
        | tr -d '"= ' | sed -E 's|.*[:/]||' | sort -u
)
if grep -qx rust <<<"$mise_tools"; then
    mise_tools=$(printf '%s\nrustup\n' "$mise_tools" | sort -u)
fi

# nix/packages.nix: names in the `with pkgs; [ ... ]` list, plus local packages added
# unconditionally on every platform (`(pkgs.callPackage ./gnupg.nix { })` -> gnupg).
nix_tools=$(
    {
        sed -n '/with pkgs; \[/,/\]/p' nix/packages.nix | sed 's/#.*//' \
            | grep -oE '^[[:space:]]+[A-Za-z][A-Za-z0-9_-]*' | tr -d ' '
        grep -oE '^[[:space:]]*\(pkgs\.callPackage \./[A-Za-z0-9_-]+\.nix' nix/packages.nix \
            | sed -E 's|.*\./||; s|\.nix$||'
    } | sort -u
)

brew_formulas=$(
    {
        grep -oE '^brew "[^"]+"' Brewfile | cut -d'"' -f2
        sed -n '/brews = \[/,/\]/p' nix/darwin.nix | grep -oE '"[^"]+"' | tr -d '"'
    } | sort -u
)

status=0
report() {
    local a="$1" b="$2" overlap
    overlap=$(comm -12 <(echo "$3") <(echo "$4"))
    if [[ -n "$overlap" ]]; then
        echo "✗ Managed by both $a and $b (pick one owner):"
        while read -r tool; do echo "    $tool"; done <<<"$overlap"
        status=1
    fi
}
report mise Homebrew "$mise_tools" "$brew_formulas"
report Nix Homebrew "$nix_tools" "$brew_formulas"
report Nix mise "$nix_tools" "$mise_tools"
exit "$status"
