# Ian Livingstone's Dotfiles

My personal development setup — Zsh, Neovim, Tmux, and Git — built to work cleanly
across multiple machines with different identities and keys. Secure by default, quick
to set up, and easy to share without leaking anything personal.

## ✨ What you get

- **Zsh + Starship** — a fast shell with a prompt that shows git status, language
  versions, and context (Docker/Kubernetes/AWS) only when it's relevant.
- **Neovim** — LSP, autocompletion, fuzzy finding, and treesitter highlighting, with
  plugins pinned for reproducible installs.
- **Tmux** — terminal multiplexing with sessions that auto-save and survive restarts.
- **Git** — handy aliases and GPG-signed commits out of the box.
- **Multi-machine by design** — your name, email, SSH keys, and signing key are set
  per machine and kept out of the repo, so you can safely share your fork.

## 🚀 Quick start

You need a GPG secret key first: commit signing is mandatory, and `install` stops
without one (`brew install gnupg && gpg --full-generate-key`).

```bash
git clone https://github.com/ianlivingstone/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./dotfiles.sh install     # installs Homebrew packages, links configs, sets up keys
exec zsh                  # restart your shell
```

The installer checks your dependencies, installs everything in the [`Brewfile`](Brewfile),
and walks you through choosing your Git identity, SSH keys, and GPG signing key for this
machine. If a version manager it doesn't manage (nvm, gvm) is missing, it prints
the exact command to install it.

## 🛠️ Everyday commands

```bash
./dotfiles.sh status      # is everything installed and up to date?
./dotfiles.sh update      # converge tools to PINNED versions (versions.config + Brewfile)
./dotfiles.sh upgrade     # upgrade everything to LATEST + rewrite versions.config pins
./dotfiles.sh reinstall   # full uninstall + install (re-prompts for identity/keys)
./dotfiles.sh uninstall   # remove all symlinks
./dotfiles.sh help        # list commands
```

Edits to already-linked files take effect immediately; you only need `reinstall` after
adding or removing files in a package. `install` regenerates your `machine.config` files
and `~/.gnupg/*.conf` each time, so don't hand-edit those. Add `--non-interactive` to
skip the identity/key/hostname prompts.

`uninstall` also removes the selected SSH keys from the macOS Keychain; it leaves the
`machine.config` files, `~/.gnupg/*.conf`, and the `~/.zshrc` loader line in place. To
drop a package, `uninstall` *before* removing its line from `packages.config`.

Shell helper: `clear-caches` (try `clear-caches --help`) clears shell/completion caches
if a completion ever looks stale.

## ⌨️ Editor & terminal

- **Neovim plugins** are managed by [lazy.nvim](https://lazy.folke.io/) and pinned in
  `lazy-lock.json` — update on your terms with `:Lazy sync`; nothing auto-updates.
- **Tmux sessions** auto-save every 15 minutes and restore on launch (resurrect +
  continuum), keeping pane contents across restarts.

Handy keys: `<Space>ff` find files · `<Space>fg` grep · `<Space>e` file explorer ·
`Ctrl-a Ctrl-s` / `Ctrl-a Ctrl-r` save/restore a tmux session.

To reset Neovim completely: `rm -rf ~/.local/share/nvim` and start `nvim`; it
reinstalls plugins from `lazy-lock.json`.

Some tools write back into the repo because their config is a symlink: `:Lazy sync`
updates `lazy-lock.json`, and `gh config set` edits `gh/config.yml` (gh auth stays in
the untracked `~/.config/gh/hosts.yml`).

## 📁 What gets linked

| Config | Location |
|--------|----------|
| Shell | `~/.config/zsh/dotfiles.zsh`, `~/.zprofile` (`~/.zshrc` stays a local file that sources `dotfiles.zsh`; put machine-specific exports there) |
| Git | `~/.gitconfig` (+ machine-specific include) |
| SSH | `~/.ssh/config` (+ machine-specific include) |
| Tmux | `~/.tmux.conf` |
| Neovim | `~/.config/nvim/` |
| Starship | `~/.config/starship.toml` |

Personal, machine-specific settings live in `~/.config/git/` and `~/.config/ssh/` and
are **never** committed to the repo.

Every new shell greets you with a one-line summary:

```
🏠 user@host ~/directory | 📦 main ✓ | 🔋 100% | 🕐 14:32
```

## 🔒 Security

- **GPG-signed** commits and tags, required by default.
- **Per-machine** SSH and GPG keys; private data stays in your XDG config, never the repo.
- **HTTPS-only** network operations and secure `600`/`700` permissions on config files —
  the shell warns you on startup if anything drifts.
- GitHub HTTPS URLs are rewritten to SSH (`git/.gitconfig`), so clones (including Go
  modules) need a loaded SSH key.
- jj commits are **not** signed; only git signs.
- Committed a secret by accident? Revoke and rotate it first (new key, re-run
  `install`), then purge it from history with `git filter-repo`.

## 🤝 Make it yours

Add any tool's config in three steps:

```bash
mkdir mytool                  # add your config files here (mirroring their target paths)
echo "mytool" >> packages.config
./dotfiles.sh reinstall
```

That's it — your configs are now managed alongside everything else.

## 🧪 Checks

CI runs `nix flake check` on every PR: shell syntax (`zsh -n`, plus shellcheck for bash
scripts), a dry-run `stow` of every package, and a guard against `/nix/store` paths in
configs. Run them locally with `nix flake check`, or without Nix:

```bash
for c in shell stow no-store-paths; do bash nix/checks/$c.sh .; done
```

---

How it works and the rules for changing it: [CLAUDE.md](CLAUDE.md). Where it's
heading: [the Nix + mise migration plan](docs/plans/2026-12-nix-migration.md).
