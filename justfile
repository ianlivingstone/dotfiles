# Working on this repo: build, check, test. CI runs these same recipes. Managing
# the machine is the `dotfiles` command (./dotfiles.sh), available in every shell.
#
# Bash, not zsh like the rest of the repo: CI's Ubuntu runners have no zsh.

set shell := ["bash", "-euo", "pipefail", "-c"]

# List recipes
default:
    @just --list

# --- Build and check ---------------------------------------------------------

# Build the macOS system without applying it
[group('dev')]
build:
    nix build --impure --no-link --print-out-paths .#darwinConfigurations.default.system

# Before committing: exactly what CI's check job runs
[group('dev')]
check: lint lock

# nix/checks (shell syntax, stow, store paths, owners) + macOS config evaluates
[group('dev')]
lint:
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{ justfile_directory() }}"
    if ! command -v nix >/dev/null; then
        for c in shell stow no-store-paths owner-overlap; do bash "nix/checks/$c.sh" .; done
        exit 0
    fi
    nix flake check --print-build-logs
    # Evaluate, don't build: building rebuilds gnupg (see nix/gnupg.nix). The macOS
    # install test does the full build.
    nix eval --impure --raw .#darwinConfigurations.default.system.drvPath >/dev/null
    echo "macOS system evaluates"

# mise.lock is in sync with mise's config.toml (needs the network)
[group('dev')]
lock:
    #!/usr/bin/env bash
    set -euo pipefail
    out="$(cd ~ && MISE_CONFIG_DIR="{{ justfile_directory() }}/mise/.config/mise" mise lock --global --dry-run 2>&1)"
    # Out of date if anything would change, or if a version no longer in the config
    # would be pruned (it can still be installed from the lock).
    if ! grep -q '→ 0 of [0-9]* platform entries would change' <<<"$out" \
        || grep -q 'would prune' <<<"$out"; then
        echo "$out" | tail -5
        echo "mise.lock is out of date: cd ~ && mise lock --global"
        exit 1
    fi
    echo "mise.lock is in sync"

# --- Fresh-install test --------------------------------------------------------

# Install twice, nothing tracked changes, status passes. Changes this machine: CI only
[group('test')]
test-install:
    ./dotfiles.sh install --non-interactive
    ./dotfiles.sh install --non-interactive
    git diff --exit-code
    ./dotfiles.sh status

# Prints true if base...head changes anything the macOS install test covers
[group('test')]
install-affected base="origin/main" head="HEAD":
    #!/usr/bin/env bash
    set -euo pipefail
    cd "{{ justfile_directory() }}"
    changed="$(git diff --name-only "{{ base }}...{{ head }}")"
    covered="$(grep -E '^(\.github/workflows/e2e-darwin\.yml|justfile|dotfiles\.sh|flake\.(nix|lock)|packages\.config|(nix|mise|shell)/)' <<<"$changed" || true)"
    if [[ -n "$covered" ]]; then
        echo "$covered" >&2
        echo true
    else
        echo false
    fi

# Run the macOS fresh-install test on GitHub (default: the current branch)
[group('test')]
test-macos branch="":
    #!/usr/bin/env bash
    set -euo pipefail
    ref="{{ branch }}"
    ref="${ref:-$(git branch --show-current)}"
    if [[ -z "$ref" ]]; then
        echo "Not on a branch (detached HEAD): just test-macos <branch>" >&2
        exit 1
    fi
    gh workflow run "macOS install" --ref "$ref"
    echo "Started on $ref. Watch: gh run watch \$(gh run list --workflow 'macOS install' --limit 1 --json databaseId -q '.[0].databaseId')"
