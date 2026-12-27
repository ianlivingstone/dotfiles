#!/usr/bin/env zsh
# Programming language environment setup
# SOURCED MODULE: Uses graceful error handling, never use set -e

# Note: SHELL_DIR is set by .zshrc before sourcing this file
# It contains the path to the shell modules directory

# Language runtimes (node, go, python, rust, ...) come from mise; direnv loads
# per-project .envrc files (flake.nix projects). Both activate at the end of dotfiles.zsh.
source "$SHELL_DIR/mise.sh"
source "$SHELL_DIR/direnv.sh"

# Machine/org-specific shell env (e.g. GOPRIVATE for private Go modules) lives outside
# the repo so org names / private hosts aren't committed to a shareable dotfiles repo.
# Put `export GOPRIVATE=...` etc. in this gitignored, machine-local file:
[[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/shell/machine.env" ]] && \
    source "${XDG_CONFIG_HOME:-$HOME/.config}/shell/machine.env"
