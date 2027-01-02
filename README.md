# Ian Livingstone's Dotfiles

My setup for macOS and Ubuntu: zsh with Starship, Neovim, tmux, and Git with signed
commits. Nix installs the CLI tools, mise installs language runtimes, and Stow links
every config file into `$HOME`.

Your name, email, and keys never go in the repo. Install asks for them and writes them
to `~/.config/git/`, `~/.config/ssh/`, and `~/.gnupg/`, so the same checkout works on
machines with different identities.

## Install

You need a GPG secret key on either OS. Commits are signed, so install stops if it
can't find one.

On macOS you also need Homebrew:

```bash
curl --proto '=https' --tlsv1.2 -sSfL https://install.determinate.systems/nix | sh -s -- install
git clone https://github.com/ianlivingstone/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./dotfiles.sh install     # asks for sudo, then your name, email, SSH and GPG keys
exec zsh
```

On Ubuntu (x86_64 or aarch64), install zsh first, since the script is zsh and it
stays your login shell. No sudo after that: the tools go in a Nix profile of their own.
The box gets its own keys rather than borrowing your laptop's, so it can sign commits
while you're disconnected. Make them with `gpg --full-generate-key` and
`ssh-keygen -t ed25519`, and add both to GitHub (`gh gpg-key add`, `gh ssh-key add`).

```bash
sudo apt-get install -y zsh git curl build-essential
curl --proto '=https' --tlsv1.2 -sSfL https://install.determinate.systems/nix | sh -s -- install
git clone https://github.com/ianlivingstone/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./dotfiles.sh install
chsh -s "$(command -v zsh)"
exec zsh
```

After that, `dotfiles` works from any directory.

## Day to day

```bash
dotfiles status      # anything missing? exits 1 if so, and warns if you're rolled back
dotfiles update      # apply this checkout: tools, apps, links, runtimes
dotfiles upgrade     # bump flake.lock and mise.lock to the latest, then apply
dotfiles rollback    # previous Nix generation (tools and apps only)
dotfiles reinstall   # uninstall + install, asks for identity and keys again
dotfiles uninstall   # remove the links
```

`update` never pulls or bumps anything; it makes the machine match what's checked
out. After `rollback`, the next `update` puts the newer tools right back, so revert
the change in git first if you want to stay rolled back. Rollback doesn't touch links
or runtimes.

Editing a file that's already linked takes effect immediately. Adding a new file
needs `dotfiles update` to link it.

Install rewrites `~/.config/{git,ssh}/machine.config` and `~/.gnupg/*.conf` every
time, so hand edits there get lost. Machine-specific shell exports go in `~/.zshrc`,
which is a local file that just sources the repo's config. Add `--non-interactive` to
skip the identity and key prompts.

`uninstall` also removes your SSH keys from the macOS Keychain. It leaves
`machine.config`, the GnuPG files, and the line in `~/.zshrc` alone.

If completions ever look stale, `clear-caches` wipes the shell caches.

If a macOS update breaks Nix (`nix` missing, or the `/nix` volume not mounted), run
`sudo /nix/nix-installer repair`. Your login shell is Apple's `/bin/zsh`, so a
terminal still opens.

## What gets linked

| Config | Where |
|---|---|
| zsh | `~/.config/zsh/dotfiles.zsh`, `~/.zprofile` |
| Git | `~/.gitconfig`, plus `~/.config/git/machine.config` |
| SSH | `~/.ssh/config`, plus `~/.config/ssh/machine.config` |
| tmux | `~/.tmux.conf` |
| Neovim | `~/.config/nvim/` |
| Starship, dircolors | `~/.config/starship.toml`, `~/.dircolors` |
| mise | `~/.config/mise/` |
| direnv, gh, gopls | `~/.config/direnv/`, `~/.config/gh/config.yml`, `~/.config/gopls/` |
| Claude Code | `~/.claude/` (settings, `/commit`, skills) |

If a real file is already sitting where a link needs to go (a fresh Mac usually has a
`~/.gitconfig`), install moves it to `<file>.pre-dotfiles` first.

Some tools write back into the repo through these links: `:Lazy sync` updates
`lazy-lock.json`, `dotfiles upgrade` updates `mise.lock`, and `gh config set` edits
`gh/config.yml`. Commit those like any other change.

## Adding a config or a tool

A config goes in a package directory laid out like `$HOME`:

```bash
mkdir -p mytool/.config/mytool    # put the files in here
echo "mytool" >> packages.config
dotfiles update
```

To drop a package, run `dotfiles uninstall` before deleting its line from
`packages.config`, or its links get left behind.

The tool itself goes in exactly one place (`just check` fails if it's in two):

- CLI tool: `nix/packages.nix`, by its name on
  [search.nixos.org](https://search.nixos.org/packages)
- Runtime, or anything you'd `npm i -g` or `go install`: `mise/.config/mise/config.toml`,
  then `cd ~ && mise lock --global`
- GUI app: `homebrew.casks` in `nix/darwin.nix`

Then `dotfiles update`. A brand-new file under `nix/` has to be `git add`ed first, or
Nix won't see it.

## Language runtimes

Node, Go, Python, Rust, uv, duckdb, gopls, and the global npm tools come from
[mise](https://mise.jdx.dev). `config.toml` holds version prefixes (`node = "24"`) and
`mise.lock` pins the exact versions.

In a project, mise picks up `.nvmrc`, `.node-version`, `.go-version`, `go.mod`,
`.python-version`, `.tool-versions`, and `mise.toml` when you `cd` in. If it wants a
version you don't have, mise warns; run `mise install` there. Those installs don't
touch the repo's `mise.lock`.

`go install` puts binaries in `~/go/bin`, which is on PATH no matter which Go version
a project uses. It's last on PATH, so nothing in there can shadow a real tool. Empty it
whenever you like.

For a project with a `flake.nix`, `echo "use flake" > .envrc && direnv allow` gets you
its dev shell.

To jump a major version (Node 24 to 26, say), change the prefix in `config.toml`, run
`dotfiles upgrade`, and commit both files.

## Neovim and tmux

Plugins are pinned in `lazy-lock.json` and only change when you run `:Lazy sync`. To
start Neovim over from scratch, `rm -rf ~/.local/share/nvim` and open it again; it
reinstalls from the lockfile.

tmux saves sessions every 15 minutes and restores them when it starts, pane contents
included.

| Keys | Does |
|---|---|
| `<Space>ff` | find files |
| `<Space>fg` | grep |
| `<Space>e` | file explorer |
| `Ctrl-a Ctrl-s` | save tmux session |
| `Ctrl-a Ctrl-r` | restore tmux session |

## Security

Commits and tags are GPG-signed. The shell checks key and config permissions at
startup and warns (it never blocks) if something's too open.

Git rewrites GitHub HTTPS URLs to SSH, so any clone, Go modules included, needs an SSH
key loaded.

If you commit a secret, rotate it first (new key, rerun `install`), then scrub it from
history with `git filter-repo`.

## Working on the repo

Run `just check` before committing; `just --list` shows the rest. CI runs the same
check on every PR. If a PR changes anything the install uses, CI also does a full
install on a fresh Mac and on fresh Ubuntu x86_64 and aarch64 machines. Ubuntu takes
about 4 minutes; the Mac takes about 20, mostly building gnupg.

[CLAUDE.md](CLAUDE.md) covers how it all fits together and the rules for changing it.
