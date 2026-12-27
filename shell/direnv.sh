#!/usr/bin/env zsh
# direnv: loads a project's .envrc on cd. For flake.nix projects, `use flake` in .envrc
# (nix-direnv, wired up in ~/.config/direnv/direnvrc) gives a cached Nix dev shell.
# SOURCED MODULE: Uses graceful error handling, never use set -e

# Called at the end of dotfiles.zsh, after activate_mise: direnv's prompt hook must run
# after mise's so that a project's flake environment wins over its mise versions.
activate_direnv() {
    (( $+commands[direnv] )) && [[ -o interactive ]] || return 0
    source_cached_init direnv direnv hook zsh
}
