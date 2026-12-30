#!/usr/bin/env zsh
# Core shell configuration - basic settings and PATH setup
# SOURCED MODULE: Uses graceful error handling, never use set -e

# XDG Base Directory Specification
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"

# General Config
export GPG_TTY=$(tty)

# Pager: enable mouse-wheel scrolling in less (git diff, git add -p, man, etc.).
#   -F quit if it fits one screen, -R keep colors, --mouse wheel scroll (less 550+),
#   --wheel-lines=3 for smoother scrolling. (Replaces git's default LESS=FRX; we drop
#   -X because it interferes with the alt-screen that mouse reporting needs.)
export LESS="-FR --mouse --wheel-lines=3"

# Keep PATH entries unique (first occurrence wins), so nested shells that
# re-prepend directories don't accumulate duplicates.
typeset -U PATH path  # both: -U on the array alone misses scalar `PATH=` assignments

# Nix: the installer hooks /etc/zshrc on macOS, but Ubuntu's zsh never reads
# /etc/profile.d, so load the daemon profile ourselves when nix isn't on PATH yet.
if (( ! $+commands[nix] )) && [[ -r /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]]; then
    source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

# Nix's tools (nix/packages.nix): nix-darwin's profile on macOS (its own /etc/zshrc
# integration is off, see nix/darwin.nix), `nix profile` on Linux. Add the bin dir and
# zsh completions here, before compinit.
local nix_bin="$(nix_tools_bin)"
if [[ -d "$nix_bin" ]]; then
    add_to_path "$nix_bin"
    fpath=("${nix_bin:h}/share/zsh/site-functions" $fpath)
fi

# Homebrew environment — cache `brew shellenv` output instead of forking brew on
# every shell. Regenerate only when the brew binary is newer than the cache.
local brew_bin=""
local _b
for _b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [[ -x "$_b" ]] && { brew_bin="$_b"; break; }
done
if [[ -n "$brew_bin" ]]; then
    local brew_cache="${XDG_CACHE_HOME}/dotfiles/brew_shellenv.zsh"
    if [[ ! -s "$brew_cache" || "$brew_bin" -nt "$brew_cache" ]]; then
        mkdir -p "${brew_cache:h}" && chmod 700 "${brew_cache:h}"
        # Write atomically (a partial/failed shellenv must never be sourced) and as 0600
        # (umask 077) — this file is sourced at startup, so keep it owner-only.
        local brew_tmp="${brew_cache}.$$"
        if ( umask 077; "$brew_bin" shellenv > "$brew_tmp" 2>/dev/null ) && [[ -s "$brew_tmp" ]]; then
            mv -f "$brew_tmp" "$brew_cache"
        else
            rm -f "$brew_tmp"
        fi
    fi
    [[ -s "$brew_cache" ]] && source "$brew_cache"

    # PATH order is mise → Nix → Homebrew → system. `brew shellenv` prepends its
    # dirs, which would shadow Nix-installed tools, so move them to just ahead of
    # the first system directory (keeping brew's git ahead of Apple's /usr/bin/git).
    if [[ -n "$HOMEBREW_PREFIX" ]]; then
        local -a brew_dirs=("$HOMEBREW_PREFIX/bin" "$HOMEBREW_PREFIX/sbin")
        local -a non_brew=(${path:|brew_dirs})
        local -i sys_idx=${non_brew[(i)(/usr/local/bin|/usr/bin|/bin|/usr/sbin|/sbin)]}
        path=("${(@)non_brew[1,sys_idx-1]}" "${brew_dirs[@]}" "${(@)non_brew[sys_idx,-1]}")
    fi
fi

# Fix compinit security check
ZSH_DISABLE_COMPFIX=true

# Initialize completion system with caching
# Only rebuild completion dump once per day for faster startup
autoload -Uz compinit
setopt EXTENDEDGLOB
local zcompdump="${ZDOTDIR:-$HOME}/.zcompdump"
if [[ -n $zcompdump(#qNmh-20) ]]; then
    # Dump file is less than 20 hours old, skip rebuild
    compinit -C -u
else
    # Rebuild completion dump
    compinit -u
fi
unsetopt EXTENDEDGLOB

# Completion behavior + caching.
# use-cache makes expensive completers (brew, git, etc.) store their results
# instead of recomputing the list on every Tab press — this is the main fix for
# "tab completion is slow sometimes". The rest are quality-of-life: an arrow-key
# menu and case-insensitive matching.
local zcompcache="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompcache"
mkdir -p "$zcompcache" && chmod 700 "$zcompcache"
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path "$zcompcache"
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}'
# Re-scan $PATH when completing command names, so binaries installed after the
# shell started (brew/cargo/go/npm installs) show up without a manual `rehash`.
zstyle ':completion:*' rehash true