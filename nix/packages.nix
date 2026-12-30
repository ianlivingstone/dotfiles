# CLI tools Nix installs on every machine: nix-darwin on macOS, `nix profile` on Linux
# (packages.default in flake.nix). Language runtimes belong to mise
# (mise/.config/mise/config.toml), GUI apps to casks (nix/darwin.nix), and files in
# $HOME to Stow. One owner per tool: nix/checks/owner-overlap.sh enforces it.
{ pkgs }:
[
  (pkgs.callPackage ./gnupg.nix { })
]
# macOS gets mise from Homebrew (see nix/mise.nix for why).
++ pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux (pkgs.callPackage ./mise.nix { })
++ (with pkgs; [
  cmake
  direnv
  gh
  git
  jq
  just
  luarocks
  neovim
  nix-direnv
  pinentry-curses   # gpg-agent.conf points here: prompts work in tmux and over SSH
  ripgrep
  shellcheck
  starship
  stow
  tig
  tmux
  tree-sitter       # the CLI nvim-treesitter shells out to
])
