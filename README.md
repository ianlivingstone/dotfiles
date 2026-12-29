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

You need [Homebrew](https://brew.sh), [Nix](https://determinate.systems/nix-installer/),
and a GPG secret key: commit signing is mandatory, and `install` stops without one.

```bash
curl --proto '=https' --tlsv1.2 -sSfL https://install.determinate.systems/nix | sh -s -- install
git clone https://github.com/ianlivingstone/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./dotfiles.sh install     # Nix tools + casks (asks for sudo), configs, keys, runtimes
exec zsh                  # restart your shell
```

After that, `dotfiles <command>` works from any directory. Working on the repo
itself (checks, builds, tests) goes through `just`; see [Checks](#-checks).

CLI tools (git, gpg, neovim, tmux, …) come from Nix via
[nix-darwin](https://github.com/nix-darwin/nix-darwin) (`nix/packages.nix`); language
runtimes from [mise](https://mise.jdx.dev); GUI apps are Homebrew casks declared in
`nix/darwin.nix`. After changing anything under `nix/`, apply it with
`dotfiles update` (undo: `dotfiles rollback`). New files under `nix/` must be
staged first: Nix only sees files git tracks.

## 🛠️ Everyday commands

```bash
dotfiles status      # is everything present and linked? (exits 1 if not; flags a rollback)
dotfiles update      # re-apply this checkout: Nix tools, Homebrew apps, links, runtimes
dotfiles upgrade     # move the pins to the latest versions, then apply
dotfiles rollback    # Nix tools + Homebrew apps back one generation (links, runtimes stay)
dotfiles reinstall   # full uninstall + install (re-prompts for identity/keys)
dotfiles uninstall   # remove all symlinks
dotfiles help        # list commands
```

Edits to already-linked files take effect immediately; after adding a file or package,
run `update` to link it. `install` regenerates your `machine.config` files
and `~/.gnupg/*.conf` each time, so don't hand-edit those. Add `--non-interactive` to
skip the identity/key/hostname prompts.

`uninstall` also removes the selected SSH keys from the macOS Keychain; it leaves the
`machine.config` files, `~/.gnupg/*.conf`, and the `~/.zshrc` loader line in place. To
drop a package, `uninstall` *before* removing its line from `packages.config`.

Shell helper: `clear-caches` (try `clear-caches --help`) clears shell/completion caches
if a completion ever looks stale.

## 🧰 Language runtimes

Node, Go, Python, Rust, uv, duckdb, gopls, and the global npm tools come from
[mise](https://mise.jdx.dev), configured in `mise/.config/mise/config.toml` and pinned
exactly by `mise.lock` next to it.

- Projects can pin their own versions with `mise.toml`, `.tool-versions`, `.nvmrc`,
  `.node-version`, `.python-version`, `.go-version`, or `go.mod`; mise switches on `cd`.
  If a project pins a version you don't have, mise warns; run `mise install` there.
  Those installs don't touch this repo's `mise.lock`.
- Projects with a `flake.nix` get their dev shell via direnv: add `use flake` to an
  `.envrc` and run `direnv allow`.
- `go install` puts binaries in `~/go/bin`, on PATH in every shell (last, so they never
  shadow a runtime or Nix tool), whichever Go version a project uses. Clear it with
  `rm ~/go/bin/*` whenever you like.
- To move a whole line (say Node 24 → 26), change the prefix in `config.toml`, then
  `dotfiles upgrade` and commit the config and `mise.lock`.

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
updates `lazy-lock.json`, `upgrade` updates `mise.lock`, and `gh config set` edits
`gh/config.yml` (gh auth stays in the untracked `~/.config/gh/hosts.yml`).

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

## 🔒 Security

- **GPG-signed** commits and tags, required by default.
- **Per-machine** SSH and GPG keys; private data stays in your XDG config, never the repo.
- **HTTPS-only** network operations and secure `600`/`700` permissions on config files —
  the shell warns you on startup if anything drifts.
- GitHub HTTPS URLs are rewritten to SSH (`git/.gitconfig`), so clones (including Go
  modules) need a loaded SSH key.
- Committed a secret by accident? Revoke and rotate it first (new key, re-run
  `install`), then purge it from history with `git filter-repo`.

## 🤝 Make it yours

Add any tool's config in three steps:

```bash
mkdir mytool                  # add your config files here (mirroring their target paths)
echo "mytool" >> packages.config
dotfiles update
```

To add the tool itself:

- **A CLI program:** add it to `nix/packages.nix` (any name from
  [search.nixos.org](https://search.nixos.org/packages)), then `dotfiles update`.
- **A language runtime, or something you'd `npm i -g` / `go install`:** add it to
  `mise/.config/mise/config.toml`, then `cd ~ && mise lock --global` and
  `dotfiles update`.
- **A GUI app:** add its cask to `homebrew.casks` in `nix/darwin.nix`.

Each tool has one owner; `nix flake check` fails if one shows up in two places.

## 🧪 Checks

Run `just check` before committing; CI runs the same recipes on every PR (`just
--list` shows them all):

- `just lint`: `nix flake check` (shell syntax with `zsh -n` plus shellcheck for bash
  scripts, a dry-run `stow` of every package, a guard against `/nix/store` paths in
  configs, and a check that no tool has two owners), then the macOS system config
  evaluates (it isn't built: that would compile gnupg). Without Nix it runs the
  `nix/checks/*.sh` scripts directly.
- `just lock`: `mise.lock` is in sync with `config.toml`.

`just test-install` is the fresh-install test: install twice, check nothing tracked
changed, then `status` must pass. It changes the machine it runs on, so it runs on a
clean macOS runner (`.github/workflows/e2e-darwin.yml`): on PRs that touch the install
(Nix, mise, shell, `dotfiles.sh`, the `justfile`), on `main`, weekly, and on demand
with `just test-macos`. Each run builds gnupg 2.5 from source (it isn't in Nix's public
cache), so expect about 25 minutes.

---

How it works and the rules for changing it: [CLAUDE.md](CLAUDE.md). Where it's
heading: [the Nix + mise migration plan](docs/plans/2026-12-nix-migration.md).
