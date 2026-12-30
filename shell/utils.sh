#!/usr/bin/env zsh
# Shared utility functions for dotfiles shell modules
# SOURCED MODULE: Uses graceful error handling, never use set -e


# Get XDG config directory with consistent fallback
# Usage: get_xdg_config_dir
get_xdg_config_dir() {
    echo "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# Get the directory containing shell modules, resolving symlinks properly
# Usage: get_shell_dir [script_path]
# If script_path is not provided, uses the calling script's path
get_shell_dir() {
    local script_path="${1:-${(%):-%N}}"

    # If SHELL_DIR is already set (from .zshrc), use it
    if [[ -n "$SHELL_DIR" ]]; then
        echo "$SHELL_DIR"
        return 0
    fi

    # Resolve symlinks to get the real path
    if [[ -L "$script_path" ]]; then
        local target="$(readlink "$script_path")"
        # Handle relative symlinks by making them absolute
        if [[ "$target" != /* ]]; then
            script_path="$(cd "$(dirname "$script_path")" && pwd)/$target"
        else
            script_path="$target"
        fi
    fi

    # Get the directory containing the script
    cd "$(dirname "$script_path")" && pwd
}

# Load a config file with fallback value
# Usage: load_config config_file variable_name fallback_value
load_config() {
    local config_file="$1"
    local var_name="$2"
    local fallback="$3"

    if [[ -f "$config_file" ]]; then
        source "$config_file"
    else
        # Assign by name without eval (no code-injection vector if inputs are ever external).
        printf -v "$var_name" '%s' "$fallback"
    fi
}

# Prepend directory to PATH, moving it to the front if already present.
# Moving (not skipping) matters in nested shells (tmux panes, subshells): they
# inherit PATH, then `brew shellenv` re-prepends /opt/homebrew/bin, which would
# otherwise shadow version-managed tools (mise's node, go, python, cargo).
# Usage: add_to_path /path/to/directory
# The Nix profile holding nix/packages.nix's tools: nix-darwin's system profile on
# macOS; on Linux, a profile of their own (`nix profile --profile`), so `upgrade --all`
# and `rollback` never touch anything you `nix profile add` yourself. Rollback moves
# between its numbered generations (<profile>-<N>-link next to it).
nix_tools_profile() {
    if [[ "$OSTYPE" == darwin* ]]; then
        echo /nix/var/nix/profiles/system
    else
        echo "$HOME/.local/state/nix/profiles/dotfiles"
    fi
}

# Its bin dir: a stable path for PATH and config files, never /nix/store.
nix_tools_bin() {
    if [[ "$OSTYPE" == darwin* ]]; then
        echo /run/current-system/sw/bin
    else
        echo "$(nix_tools_profile)/bin"
    fi
}

# Octal permission bits of a file or dir (e.g. 600). GNU stat first: on Linux, BSD's
# `stat -f` means "filesystem info" and succeeds with the wrong output.
file_mode() {
    stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1" 2>/dev/null || echo unknown
}

add_to_path() {
    local dir_path="$1"
    [[ -d "$dir_path" ]] || return 0
    local rest=":$PATH:"
    rest="${rest//:"$dir_path":/:}"
    rest="${rest#:}"
    rest="${rest%:}"
    export PATH="$dir_path${rest:+:$rest}"
}

# Source a tool's shell init script (`starship init zsh`, `direnv hook zsh`), cached so
# startup doesn't fork the tool every time. The cache is keyed on the tool's resolved
# binary path as well as its mtime: everything in /nix/store has a 1970 mtime, so for
# Nix-installed tools an update shows up only as a new path.
# Usage: source_cached_init <name> <command> [args...]
source_cached_init() {
    local name="$1"; shift
    local bin="${commands[$1]:A}"
    [[ -n "$bin" ]] || return 1
    local cache="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/${name}_init.zsh"
    local first_line=""
    [[ -s "$cache" ]] && read -r first_line < "$cache"
    if [[ "$first_line" != "# $bin" || "$bin" -nt "$cache" ]]; then
        mkdir -p "${cache:h}" && chmod 700 "${cache:h}"
        # Write atomically (never source a partial init script) and as 0600 (umask 077)
        # since this file is sourced at startup.
        local tmp="${cache}.$$"
        if ( umask 077; { print -r -- "# $bin"; "$@"; } > "$tmp" 2>/dev/null ) && [[ -s "$tmp" ]]; then
            mv -f "$tmp" "$cache"
        else
            rm -f "$tmp"
            return 1
        fi
    fi
    source "$cache"
}

# Show warning message with consistent format
# Usage: show_warning "Message text"
show_warning() {
    echo "⚠️  $1. Run: dotfiles update"
}

# Check if system is a macOS laptop (has battery)
# Usage: is_macos_laptop
is_macos_laptop() {
    # Check if we're on macOS
    [[ "$(uname -s)" != "Darwin" ]] && return 1

    # Check if system has battery using pmset
    local battery_info
    battery_info=$(pmset -g batt 2>/dev/null) || return 1

    # Look for "InternalBattery" or "Battery" in output
    [[ "$battery_info" =~ (InternalBattery|Battery) ]] && return 0

    return 1
}

# Get battery status with caching (30 second cache)
# Usage: get_battery_status
get_battery_status() {
    # Only run on macOS laptops
    is_macos_laptop || return 1

    # Cache variables
    local cache_file="$HOME/.cache/dotfiles_battery_cache"
    local cache_duration=30

    # Create cache directory if it doesn't exist
    mkdir -p "$(dirname "$cache_file")"

    # Check if cache is valid (less than 30 seconds old)
    if [[ -f "$cache_file" ]]; then
        local cache_age=$(($(date +%s) - $(stat -f %m "$cache_file" 2>/dev/null || echo 0)))
        if [[ $cache_age -lt $cache_duration ]]; then
            cat "$cache_file"
            return 0
        fi
    fi

    # Get fresh battery info
    local battery_info
    battery_info=$(pmset -g batt 2>/dev/null) || return 1

    # Parse battery percentage and status
    local percentage
    local battery_status
    local time_remaining

    # Extract percentage
    if [[ "$battery_info" =~ ([0-9]+)% ]]; then
        percentage="${match[1]}"
    else
        return 1
    fi

    # Extract status
    if [[ "$battery_info" =~ (charging|discharging|charged|AC\ attached) ]]; then
        battery_status="${match[1]}"
    else
        battery_status="unknown"
    fi

    # Extract time remaining (optional)
    time_remaining=""
    if [[ "$battery_info" =~ ([0-9]+:[0-9]+)\ remaining ]]; then
        time_remaining="${match[1]}"
    fi

    # Format output with appropriate emoji
    local battery_display
    if [[ "$battery_status" =~ ^(charging|AC\ attached)$ ]]; then
        battery_display="⚡ ${percentage}%"
    elif [[ $percentage -le 15 ]]; then
        battery_display="🪫 ${percentage}%"
    elif [[ $percentage -le 30 ]]; then
        battery_display="🔋 ${percentage}%"
    else
        battery_display="🔋 ${percentage}%"
    fi

    # Add time remaining if available and not "0:00"
    if [[ -n "$time_remaining" && "$time_remaining" != "0:00" ]]; then
        battery_display="${battery_display} (${time_remaining})"
    fi

    # Cache the result
    echo "$battery_display" > "$cache_file"
    echo "$battery_display"
}

# Detect if SSH key is encrypted without triggering password prompt
# Usage: is_ssh_key_encrypted /path/to/key
is_ssh_key_encrypted() {
    local key_path="$1"

    [[ ! -f "$key_path" ]] && return 1
    [[ "$key_path" == *.pub ]] && return 1  # Skip public keys

    # Check if key file contains encryption headers
    if grep -q "ENCRYPTED\|Proc-Type.*ENCRYPTED" "$key_path" 2>/dev/null; then
        return 0  # Encrypted
    fi

    # For OpenSSH format, check if it contains bcrypt/aes markers
    if grep -q "openssh-key-v1" "$key_path" 2>/dev/null; then
        # Try to detect encryption by looking for key material patterns
        # Non-encrypted OpenSSH keys have predictable patterns
        if [[ $(wc -l < "$key_path") -gt 10 ]] && grep -q "bcrypt\|aes" "$key_path" 2>/dev/null; then
            return 0  # Likely encrypted
        fi
    fi

    return 1  # Not encrypted
}

# Check if SSH key is already loaded in SSH agent
# Usage: is_ssh_key_loaded /path/to/key
is_ssh_key_loaded() {
    local key_path="$1"

    # Check if SSH agent is running
    [[ -z "$SSH_AUTH_SOCK" ]] && return 1

    # Get public key fingerprint
    local fingerprint
    fingerprint=$(ssh-keygen -lf "$key_path" 2>/dev/null | awk '{print $2}') || return 1

    # Check if fingerprint is in loaded keys
    ssh-add -l 2>/dev/null | grep -q "$fingerprint"
}

# Add SSH key to macOS Keychain (one-time setup)
# Usage: add_ssh_key_to_keychain /path/to/key
add_ssh_key_to_keychain() {
    local key_path="$1"

    [[ ! -f "$key_path" ]] && return 1
    [[ "$key_path" == *.pub ]] && return 1  # Skip public keys

    # Only add if key is encrypted
    if ! is_ssh_key_encrypted "$key_path"; then
        echo "⚠️  Key $key_path is not encrypted, skipping keychain integration"
        return 1
    fi

    echo "🔐 Adding SSH key to macOS Keychain: $(basename "$key_path")"
    echo "💡 You'll be prompted for your SSH key passphrase once to save it to Keychain"

    # Add to agent and keychain
    if ssh-add --apple-use-keychain "$key_path"; then
        echo "✅ SSH key added to Keychain successfully"
        return 0
    else
        echo "❌ Failed to add SSH key to Keychain"
        return 1
    fi
}

# Remove SSH key from macOS Keychain
# Usage: remove_ssh_key_from_keychain /path/to/key
remove_ssh_key_from_keychain() {
    local key_path="$1"

    [[ ! -f "$key_path" ]] && return 1
    [[ "$key_path" == *.pub ]] && return 1  # Skip public keys

    echo "🗑️  Removing SSH key from Keychain: $(basename "$key_path")"

    # Remove from agent (also removes from keychain)
    if ssh-add -d "$key_path" 2>/dev/null; then
        echo "✅ SSH key removed from Keychain successfully"
        return 0
    else
        echo "⚠️  SSH key may not have been in agent/keychain"
        return 0  # Not necessarily an error
    fi
}

# Lazy load SSH key (checks if needed, loads from keychain if available)
# Usage: lazy_load_ssh_key /path/to/key [--quiet]
lazy_load_ssh_key() {
    local key_path="$1"
    local quiet="${2:-}"

    [[ ! -f "$key_path" ]] && return 1
    [[ "$key_path" == *.pub ]] && return 1  # Skip public keys

    # Skip if already loaded
    if is_ssh_key_loaded "$key_path"; then
        return 0
    fi

    # If key is encrypted, try loading from keychain
    if is_ssh_key_encrypted "$key_path"; then
        # macOS: load from the Keychain silently (no password prompt). The
        # --apple-load-keychain flag loads ALL keys from keychain without prompting
        if [[ "$OSTYPE" == darwin* ]] && ssh-add --apple-load-keychain 2>/dev/null; then
            # Check if our key is now loaded
            if is_ssh_key_loaded "$key_path"; then
                return 0
            fi
        fi

        # Not loaded - only show message if not quiet mode
        # During shell startup, we run in quiet mode to avoid cluttering output
        if [[ "$quiet" != "--quiet" ]]; then
            if [[ "$OSTYPE" == darwin* ]]; then
                echo "💡 SSH key $(basename "$key_path") requires setup - run: ssh-add --apple-use-keychain $key_path"
            else
                echo "💡 SSH key $(basename "$key_path") isn't loaded - run: ssh-add $key_path"
            fi
        fi
        return 1
    else
        # Key is not encrypted, add directly (no password needed)
        if ssh-add "$key_path" 2>/dev/null; then
            return 0
        else
            echo "❌ Failed to load unencrypted SSH key: $(basename "$key_path")"
            return 1
        fi
    fi
}
