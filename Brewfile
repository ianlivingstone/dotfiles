# Homebrew packages that aren't from Nix. nix-darwin owns this list now (homebrew.*
# in nix/darwin.nix) and installs it on `darwin-rebuild switch`. This file only exists
# because `./dotfiles.sh install|update` still run `brew bundle`; it goes away when
# dotfiles.sh switches to darwin-rebuild (migration plan, Phase 3). Keep the two in sync.
#
# CLI tools: nix/packages.nix. Language runtimes: mise/.config/mise/config.toml.

brew "mise"             # from Homebrew, not Nix: see nix/mise.nix

cask "claude-code"      # Claude Code CLI (`claude`)
cask "docker-desktop"   # Docker Desktop: engine, GUI, and the docker CLI
