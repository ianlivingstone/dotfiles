# Dotfiles

Personal dotfiles for macOS (Ubuntu planned), managed with GNU Stow. Migration to
Nix + mise is in progress: see `docs/plans/2026-12-nix-migration.md`.

## Who owns what

Each tool has exactly one owner.

| Thing | Owner | Where |
|---|---|---|
| General CLI tools (git, nvim, tmux, rg, jq, jj, gh, …) | Homebrew → Nix in Phase 2 | `Brewfile` → `nix/packages.nix` |
| Language runtimes + their tools (node, go, python, rust, gopls, npm globals, uv) | nvm/gvm/uv → mise in Phase 1 | `versions.config` → `mise/config.toml` |
| GUI apps (claude-code, docker-desktop) | Homebrew casks | `Brewfile` → nix-darwin `homebrew` module |
| Every file in `$HOME` | GNU Stow | package dirs + `packages.config` |
| Personal / machine data (identity, keys, hostname) | `dotfiles.sh install` prompts | `~/.config/{git,ssh}/machine.config`, `~/.gnupg/*.conf` |

Until a phase lands, add things where they live today (left side). Tie-breaker for
anything new: a file a human edits → Stow package; a runtime or something installed
via `go install`/`npm i -g`/`cargo install`/`uv tool` → mise; any other program → Nix;
a GUI app → cask.

## Hard rules

- Never commit personal data (names, emails, keys, hostnames). It goes in
  `~/.config/*/machine.config`, written by `install`. The same applies to `.nix` files
  (the Nix store is world-readable) and `mise.toml`.
- Never run `git add` or `git commit` yourself; the settings deny them. The user
  stages; `/commit` (`claude-code/commands/commit.sh`) generates and GPG-signs the
  commit. Don't work around the deny with `git -C`, wrappers, etc.
- Stow packages must never reference `/nix/store/...`; find binaries via `PATH`.
- No home-manager: Stow owns `$HOME`.
- Quote variables. Use `curl --proto '=https' --tlsv1.2`. No `eval` on input.

## Shell code

- `dotfiles.sh` and everything in `shell/` is **zsh**, not bash: arrays are 1-indexed,
  check syntax with `zsh -n` (shellcheck can't parse zsh). Only
  `claude-code/commands/commit.sh` is bash.
- `dotfiles.sh` runs with `set -euo pipefail` + an ERR trap. Sourced `shell/*.sh`
  modules must never `set -e`/`exit` — a failure would kill the user's shell. See
  `shell/AGENTS.md`.
- Prompts in `dotfiles.sh` read from `/dev/tty` and fall back to a default when there's
  no TTY; follow the existing pattern. `--non-interactive` skips identity/key/hostname
  prompts entirely.
- Permission checks use BSD `stat -f %A` with GNU `stat -c %a` as fallback. Startup
  security checks (`shell/security.sh`) only warn; keep them non-blocking.

## How Stow is used here

- `packages.config` lines are `package[:target]`. Targets expand only `~`, `$HOME`,
  and `$XDG_CONFIG_DIR` (literal replacement); any other variable passes through as-is.
- `shell/` is not a Stow package. The stowed `~/.config/zsh/dotfiles.zsh` resolves its
  own symlink to find the repo and sources `shell/*.sh` from the checkout, so shell
  edits apply to new shells immediately — and moving the repo breaks startup until
  you re-stow.
- Stow folds a directory into a single symlink when the target dir doesn't exist yet,
  so tools then write into the repo through it (`~/.claude/commands`,
  `~/.claude/skills`, `~/.config/nvim`). `install` pre-creates `~/.config/zsh` to
  avoid this; `claude-code/skills/synced/` is gitignored for the same reason. For a
  new package whose target is runtime-writable, pre-create the dir or gitignore it.
- `.stowrc` ignores `*.md`, so `AGENTS.md`/`README.md` are never linked — except
  inside a folded dir, where everything shows up. Don't put docs in
  `claude-code/commands` (each `.md` there becomes a slash command).
- Editing an already-stowed file needs no reinstall. `reinstall` is a full
  `uninstall` + `install`: it re-prompts and regenerates machine configs.
- To retire a package, run `./dotfiles.sh uninstall` (or `stow -D`) *before* removing
  its line from `packages.config`, or its symlinks are left behind.

## Generated, not stowed

- GnuPG has no include directive, so `install` writes `~/.gnupg/gpg.conf` (the
  `gnupg/gpg.conf` template + `default-key`) and generates `~/.gnupg/gpg-agent.conf`
  (curses/tty pinentry so prompts work in tmux and over SSH — don't switch to
  `pinentry-mac` without testing tmux). `gnupg/gpg-agent.conf` is reference only.
- `install` regenerates `~/.config/git/machine.config`, `~/.config/ssh/machine.config`,
  and both GnuPG files from scratch each run; hand edits there are lost.

## Claude Code config in this repo

- `claude-code/` is stowed to `~/.claude` (global config: `settings.json`, `/commit`).
- `.claude/` is this repo's project config and is not stowed. `settings.local.json`
  is gitignored.
- Hooks receive the tool call as JSON on stdin; read paths with
  `jq -r '.tool_input.file_path'`. Matchers filter by tool name only.

## Commands and checks

```bash
./dotfiles.sh install [--non-interactive]   # link configs, prompt for identity/keys
./dotfiles.sh status                        # what's linked, what's out of date
./dotfiles.sh update | upgrade | reinstall | uninstall
nix flake check                             # all checks (needs Nix)
bash nix/checks/shell.sh .                  # same checks without Nix:
bash nix/checks/stow.sh .                   #   shell syntax, stow dry-run,
bash nix/checks/no-store-paths.sh .         #   no /nix/store paths in packages
```
