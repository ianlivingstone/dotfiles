#!/usr/bin/env zsh
# Language runtimes and their tools via mise (config: mise/.config/mise/config.toml)
# SOURCED MODULE: Uses graceful error handling, never use set -e

if (( ! $+commands[mise] )); then
    show_warning "mise not installed"
    return 0
fi

# Shims make the runtimes visible to every process, including non-interactive ones
# (scripts, editors, Claude Code hooks) that never run mise's prompt hook.
add_to_path "${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"

# `go install` target (GOBIN in mise's config.toml). Last on PATH, so something you
# `go install` never shadows a runtime or a Nix tool.
[[ -d "$HOME/go/bin" ]] || mkdir -p "$HOME/go/bin"
(( ${path[(Ie)$HOME/go/bin]} )) || path+=("$HOME/go/bin")

# Interactive shells also activate mise (see the end of dotfiles.zsh): on each prompt
# and cd it puts the real tool dirs ahead of the shims and switches versions per
# directory (mise.toml, .nvmrc, ...). It runs last because those hooks fire on every
# `cd`, including the ones modules make while loading. Not cached like starship's
# init: the output embeds the current PATH.
activate_mise() {
    (( $+commands[mise] )) && [[ -o interactive ]] && eval "$(mise activate zsh)"
}
