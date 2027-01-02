# Dotfiles

Personal dotfiles for macOS and Ubuntu (x86_64, aarch64): Nix for tools, mise for
runtimes, GNU Stow for every file in `$HOME`.

## Who owns what

Each tool has exactly one owner.

| Thing | Owner | Where |
|---|---|---|
| General CLI tools (git, gpg, nvim, tmux, rg, jq, gh, direnv, …) | Nix | `nix/packages.nix` (gnupg 2.5: `nix/gnupg.nix`) |
| Language runtimes + their tools (node, go, python, rust, gopls, uv, duckdb, npm tools) | mise | `mise/.config/mise/config.toml` (prefixes) + `mise.lock` (exact) |
| GUI apps (claude-code, docker-desktop) + mise's binary on macOS | Homebrew, declared in nix-darwin | `homebrew.*` in `nix/darwin.nix` |
| Every file in `$HOME` | GNU Stow | package dirs + `packages.config` |
| Personal / machine data (identity, keys, hostname) | `dotfiles.sh install` prompts | `~/.config/{git,ssh}/machine.config`, `~/.gnupg/*.conf` |

Tie-breaker for anything new: a file a human edits → Stow package; a runtime or
something installed via `go install`/`npm i -g`/`cargo install`/`uv tool` → mise; any
other program → Nix; a GUI app → cask. `nix/checks/owner-overlap.sh` fails if a tool
has two owners. Formulas you `brew install` by hand outside these lists are yours.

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
  `claude-code/commands/commit.sh`, `nix/checks/*.sh`, and `justfile` recipes are
  bash.
- `dotfiles.sh` runs with `set -euo pipefail` + an ERR trap. Sourced `shell/*.sh`
  modules must never `set -e`/`exit` — a failure would kill the user's shell. See
  `shell/AGENTS.md`.
- Prompts in `dotfiles.sh` read from `/dev/tty` and fall back to a default when there's
  no TTY; follow the existing pattern. `--non-interactive` skips identity/key/hostname
  prompts entirely.
- Permission checks go through `file_mode` (shell/utils.sh): GNU `stat -c %a` first,
  since on Linux BSD's `stat -f` succeeds with filesystem info. Startup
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
  `~/.claude/skills`, `~/.config/nvim`, `~/.config/mise` — on purpose, so
  `mise.lock` and `locks/` get committed). `install` pre-creates `~/.config/zsh` to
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

Two entry points: `dotfiles` manages the machine from any directory (an alias for
`./dotfiles.sh`, defined in `shell/functions.sh`); `just` is for working on this repo
(`just --list`), and CI runs the same recipes.

```bash
dotfiles install [--non-interactive]   # Nix tools, links, identity/keys, runtimes
dotfiles status                        # exits 1 if a link/tool/runtime is missing
dotfiles update | upgrade | rollback | reinstall | uninstall
just check                             # before committing: lint + lock (= CI's check job)
just lint | lock                       # flake checks + macOS eval | mise.lock in sync
just build                             # build the macOS system without applying it
just test-install                      # CI's fresh-install test; changes this machine
just test-ci [branch]                  # run that test on GitHub (macOS + Ubuntu)
just install-affected [base] [head]    # does this diff need that test? (CI decides with it)
```

- The alias exists once the shell config is linked; before that (a brand-new
  machine), run `./dotfiles.sh install`.
- Machine logic lives in `dotfiles.sh`; recipes only call it (`test-install`).
- Workflows call recipes, never inline commands, always via the pinned just:
  `nix run --inputs-from . nixpkgs#just -- <recipe>`.
- Recipes are bash: CI's Ubuntu runners have no zsh.
- `check` and `install` are required checks on `main`: don't rename those jobs, and
  don't put `paths:` on a workflow that has one (if it never starts, the PR can't merge).
  `install` summarizes the `fresh-install` matrix (macOS, Ubuntu x86_64, aarch64): add
  an OS to the matrix, not a new job.
- A bug that CI or a fresh install could have caught gets a check: in
  `nix/checks/` for repo content, in `status` for an installed machine.

## Nix

- `nix_tools_profile` / `nix_tools_bin` (`shell/utils.sh`) say where the tools live;
  use them, never a hard-coded profile path. macOS: nix-darwin's system profile.
  Linux: a profile of its own, `~/.local/state/nix/profiles/dotfiles`, holding only
  `packages.default` (flake.nix), so `nix profile upgrade --all` and `rollback` never
  touch what you `nix profile add` yourself. An upgrade that changes nothing adds no
  generation.
- macOS apply: `./dotfiles.sh update` (runs `sudo darwin-rebuild switch --flake .#default
  --impure`; `--impure` reads `SUDO_USER`/`USER` so no username is committed). Build without
  applying: `nix build --impure .#darwinConfigurations.default.system`. Undo:
  `./dotfiles.sh rollback`. Flakes only see files git tracks: stage new files first.
- nix-darwin does **not** manage `/etc/zshrc`/`zshenv`/`bashrc` (Apple's key bindings
  and history settings stay); `shell/core.sh` adds the bin dir and its zsh completions
  instead (on both OSes).
- Linux: zsh, the login shell, is the system's (`apt install zsh`), never Nix's, so a
  broken Nix can't lock you out over SSH. No sudo: `update` is `nix profile`. The
  hostname is left alone. Ubuntu's `/etc/zsh/zshrc` runs its own `compinit`, which
  aborts on group-writable fpath dirs, so `install` puts `skip_global_compinit=1` in
  `~/.zshenv`. Test changes in Docker (`ubuntu:24.04`, Determinate installer with
  `--init none`) before waiting on CI; Docker runs as root, so it misses permission
  problems a CI runner's user hits.
- When nixpkgs lags behind a tool, override the package (`nix/gnupg.nix` does this
  for gnupg 2.5) or move the tool to mise's aqua backend (duckdb lives there).
- Large binaries in `/nix/store` start slowly on macOS (the launch security check is
  re-run every time; ~150 ms for mise's 180 MB), which is why mise comes from Homebrew.
  Every Nix binary pays a one-time check after an update.
- Shell-init caches can't use mtimes for Nix tools (store files are dated 1970); use
  `source_cached_init` in `shell/utils.sh`, which keys on the resolved path.

## mise

- Config holds version *prefixes* (`node = "24"`); `mise.lock` pins exact versions
  for macOS and Linux. `update` runs `mise install --locked`; `upgrade` runs
  `mise upgrade` + `mise lock --global`. Bump a major line by editing the prefix.
- Exact pins are needed where a prefix can't resolve: `rust` (rustup toolchains) and
  `npm:eslint` (every 9.x is marked deprecated on npm).
- Run mise commands from `$HOME` (or with `-C ~`) so a project's `mise.toml` doesn't
  change what gets locked. CI checks the lock is in sync (`mise lock --global --dry-run`).
- `GOBIN` is `~/go/bin` (mise `[env]`), appended to PATH in `shell/mise.sh`. mise's
  default (the Go version's own dir) hides tools from projects pinned to another Go
  version and is wiped when mise reinstalls that version.
- Projects' version files (`.nvmrc`, `.go-version`, `go.mod`, …) are honored but not
  locked (`lockfile_idiomatic_version_files = false`); otherwise installing one under
  `$HOME` writes its version into the global `mise.lock`.
- Shims are on PATH for every shell; interactive shells also `mise activate`, which
  `dotfiles.zsh` does *last* — its hooks fire on every `cd`, and modules `cd` while
  loading.
