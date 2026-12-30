# Nix + mise + Stow Migration Plan

**Status**: In Progress
**Created**: 2026-12-26
**Started**: 2026-12-26
**Completed**: (when finished)
**Superseded By**: (none)

---

## Purpose

Make the dotfiles setup repeatable, tested, and less brittle on **macOS and Ubuntu**, while keeping the repository structure and GNU Stow.

The architecture splits ownership across three tools, each doing what it is best at:

- **Nix** — the stable base: general CLI tools, pinned by one `flake.lock`, identical on macOS and Ubuntu, buildable in CI, with rollback. On macOS also casks and system settings (nix-darwin).
- **mise** — language runtimes and their ecosystem tools (node, go, python, rust, gopls, npm globals, uv), global defaults and per-project versions, exact patch pins.
- **GNU Stow** — every file in `$HOME`, exactly as today, driven by `packages.config`.

Goals:
- Same tool versions on every machine and OS, from lockfiles (`flake.lock`, `mise.lock`)
- No `curl | bash` installers, lazy-load shims, or hand-rolled version parsing
- Every PR is tested, including a full fresh install on Ubuntu in CI
- Tool installs roll back with one command
- `dotfiles.sh` stops being a hand-rolled package manager

Non-goals:
- Moving secrets or identity into Nix (the Nix store is world-readable)
- Replacing GNU Stow, or adopting home-manager
- Rewriting configs (nvim Lua, tmux.conf, starship.toml) in the Nix language
- NixOS (Ubuntu is the Linux target; mise's prebuilt binaries would need `nix-ld` on NixOS)
- Linux desktop/GUI setup

## Ownership Boundary

**Rule: Nix owns general tools and the OS layer. mise owns language runtimes. Stow owns `$HOME`. Each tool is installed by exactly one owner.**

| Concern | Owner | macOS | Ubuntu |
|---|---|---|---|
| General CLI tools (git, nvim, tmux, rg, jq, gh, delta, just, starship, stow, gnupg, shellcheck, direnv, mise) | Nix | nix-darwin `environment.systemPackages` | `nix profile` install of the flake's `buildEnv` |
| Language runtimes + ecosystem tools (node, go, python, rust, gopls, npm globals, uv) + `duckdb` (nixpkgs lags a major version) | mise | `~/.config/mise/config.toml` (Stow package) | same |
| Per-project versions (version files) | mise | project `mise.toml`, `.tool-versions`, `.nvmrc`, `.node-version`, `.python-version`, `.go-version` | same |
| Per-project environments (Nix) | direnv + nix-direnv | project `flake.nix` + `.envrc` (`use flake`) | same |
| Login shell (zsh) | OS | `/bin/zsh` (built in) | apt `zsh` |
| Bootstrap prerequisites | OS | Xcode CLT, Homebrew | apt: `git curl ca-certificates xz-utils build-essential zsh` |
| GUI apps / casks (claude-code, docker-desktop) | nix-darwin `homebrew` module | Homebrew casks | n/a (Docker Engine from Docker's apt repo, documented, not automated) |
| Hostname | `dotfiles.sh` prompt | `scutil` | `hostnamectl` |
| Dotfiles and app configs | Stow | `$HOME`, `$XDG_CONFIG_HOME` via `packages.config` | same |
| Shell init (`dotfiles.zsh`, `shell/*.sh`), mise/direnv hooks | Stow | `~/.config/zsh` | same |
| Machine-specific / personal data (`machine.config`, keys, generated gnupg/ssh config) | `dotfiles.sh` prompts | `~/.config/*/machine.config`, `~/.gnupg` | same |
| Version pins | Nix + mise | `flake.lock` + `mise.lock` (both committed) | same |

Consequences:
- **No home-manager.** Stow already manages `$HOME` on both OSes.
- **Nix MUST NOT write any file under `$HOME`.** (`nix profile` on Ubuntu only manages `~/.nix-profile`, a Nix-owned symlink, not a config file.)
- **No tool is installed by two owners.** A flake check fails if a name in `nix/packages.nix` is also in the mise config (e.g. `node`, `go`, `uv`).
- **Configs MUST NOT reference `/nix/store/...`.** Resolve binaries via `PATH`; where an absolute path is unavoidable (gpg `pinentry-program`), use the stable profile path (`/run/current-system/sw/bin/...` on macOS, `~/.nix-profile/bin/...` on Ubuntu), never a store path.
- **The login shell is always the OS's zsh.** If Nix or mise breaks, you can still log in — this matters on a remote Ubuntu box.
- **Stow keeps working without Nix or mise.** Nix and mise are additive.
- **Per-project: all four styles are supported, one per project.** mise reads `mise.toml`, `.tool-versions`, and idiomatic files (`.nvmrc`, `.python-version`, …); direnv loads `flake.nix` projects via `.envrc`. The direnv hook runs after mise's, so if a project has both, the flake's environment wins.
- **Tie-breaker for new things:** a file a human edits → Stow package. A language runtime or a tool installed through a language ecosystem (`go install`, `npm i -g`, `cargo install`, `uv tool`) → mise. Any other program → Nix. A GUI app → cask (macOS only).

## Current State

What exists today (as of commit `aeafd6d`):
- `dotfiles.sh` — 1,464 lines, zsh, macOS-only: install, status, update, upgrade, uninstall, identity prompts, hostname (`scutil`), generated gnupg and SSH config (`UseKeychain`), `sed -i ''`
- `Brewfile` — ~20 formulas + 2 casks (`claude-code`, `docker-desktop`)
- `versions.config` — minimum versions for ~30 tools; read by `status` and by shell modules via `get_version_requirement` (`shell/nvm.sh`, `gvm.sh`, `uv.sh`, `functions.sh`, `utils.sh`)
- `packages.config` + GNU Stow — portable already; no Stow package content is macOS-specific
- Language toolchains via separate managers: nvm and gvm (`curl | bash`, lazy-loaded), Homebrew rustup (keg-only PATH hack in `shell/rust.sh`), uv-managed Python, `go install gopls@latest` (unpinned)
- `npm-globals/package.json` — global npm tools installed during `update`
- `shell/core.sh` prepends `/opt/homebrew/bin` via cached `brew shellenv`
- All shell code is zsh (`#!/usr/bin/env zsh`) except `claude-code/commands/commit.sh` and `git-status.sh` (bash)
- No CI; testing is manual
- ~18,000 lines of agent-facing docs, agents, commands, and hooks (see 0.1)

Problems:
- **Drift**: brew installs latest; `versions.config` only sets a floor
- **No rollback** for brew or nvm/gvm changes
- **Fragile bootstraps**: `curl | bash`, lazy-load shims, double-load guards, PATH ordering
- **Duplicated logic**: per-tool install→check→upgrade blocks in `update_environment` / `upgrade_environment` / `check_dependencies`
- **macOS-only**: no path to an Ubuntu machine
- **Untestable**: the only way to know `install` works is running it on a real machine
- **Harness overhead**: agent docs restate the code and must be hand-updated for every change

## Target Architecture

```
dotfiles/
├── flake.nix                 # NEW: inputs (nixpkgs, nix-darwin); outputs per system
├── flake.lock                # NEW: pins Nix-managed tools
├── nix/                      # NEW (not a Stow package; never listed in packages.config)
│   ├── packages.nix          # { pkgs, lib }: shared tool list + OS-specific extras
│   ├── darwin.nix            # nix-darwin: systemPackages, homebrew casks, defaults
│   └── checks.nix            # flake checks (lint, stow dry-run, boundary, overlap)
├── mise/                     # NEW Stow package → ~/.config/mise/
│   ├── config.toml           # language runtimes + ecosystem tools (replaces versions.config, npm-globals)
│   └── mise.lock             # committed lockfile
├── direnv/                   # NEW Stow package → ~/.config/direnv/direnvrc (loads nix-direnv for flake projects)
├── .github/workflows/        # NEW: ci.yml (PR), e2e-darwin.yml (weekly + manual)
├── shell/ nvim/ git/ ...     # UNCHANGED Stow packages (shell/ gains mise.sh, loses nvm.sh/gvm.sh)
├── CLAUDE.md                 # ≤ 100 lines; AGENTS.md points here
├── README.md                 # human docs
├── docs/plans/               # this plan only
├── packages.config           # UNCHANGED format; + mise:$XDG_CONFIG_DIR/mise, direnv:$XDG_CONFIG_DIR/direnv
└── dotfiles.sh               # SHRUNK + OS-aware: bootstrap → apply tools → stow → identity prompts

Removed by the end: Brewfile, versions.config, npm-globals/, shell/nvm.sh, shell/gvm.sh,
ARCHITECTURE.md, component AGENTS.md (except shell/), docs/ (except this plan), .claude/agents/, .claude/commands/
```

Key design decisions:
- **nix-darwin on macOS, plain `nix profile` on Ubuntu.** Both consume the same `nix/packages.nix` list. On Ubuntu the flake exposes `packages.<system>.default = pkgs.buildEnv { … }`, installed with `nix profile add` (named `install` in older Nix) and rolled back with `nix profile rollback`.
- **Determinate Nix installer on both OSes.** Handles macOS upgrades and Ubuntu systemd. With it, set `nix.enable = false` in nix-darwin.
- **mise installed by Nix**, so its version is pinned too; mise's self-update is unused.
- **mise shims on `PATH` for all shells, `mise activate zsh` for interactive shells.** Shims make runtimes visible to non-interactive callers (Claude Code hooks, nvim, scripts); activation gives fast, correct per-directory switching interactively.
- **PATH order (highest first):** mise (activated/shims) → Nix profile → `/opt/homebrew/bin` (casks only, macOS) → system.
- **`~/.zshrc` stays local** and sources the stowed `dotfiles.zsh`; nix-darwin's `programs.zsh` only touches `/etc/zshrc`/`/etc/zshenv`.
- **No personal data in the flake.** One generic config per platform; the only user-specific value (`system.primaryUser` on macOS) comes from `builtins.getEnv "USER"` with `--impure`.
- **Non-interactive install mode** (`./dotfiles.sh install --non-interactive`) skips identity/key prompts so CI (and later devcontainers) can run a full install.

## Proposed Changes

Phases are ordered so each delivers value on its own and can be stopped after. Phase 1 (mise) comes before Nix because it removes the most brittle code at the lowest risk and doesn't depend on Nix.

**Sequencing decision:** finish the macOS conversion to mise + Nix + Stow (Phases 0–3) before adding Ubuntu (Phase 4). Phases 0–3 still make cross-platform-friendly choices (shared `nix/packages.nix`, `forAllSystems`, portable shell helpers, `--non-interactive`, OS-dispatch seams in `dotfiles.sh`) so Phase 4 adds Linux branches rather than restructuring.

### Phase 0 — Harness diet, CI lint, portability prep

#### Recommendation 0.1: Harness diet — cut the Claude/agent scaffolding to what's needed
**Type**: Documentation / Refactoring
**Effort**: Low
**Impact**: High

**Description**: The repo carries ~18,000 lines of agent-facing docs and tooling for a dotfiles repo: `CLAUDE.md` (227), root `AGENTS.md` (72), `ARCHITECTURE.md` (229), 7 component `AGENTS.md` files (~2,480), `docs/` (~11,000 incl. ~4,700 of finished or superseded plans and the 1,279-line `AGENT-HARNESS-BEST-PRACTICES.md`), 6 repo agents in `.claude/agents/` (~2,660), 4 repo commands, and 3 PostToolUse hooks plus a hook log. Most of it restates the code, enforces the "Agent Rules" format on itself, or describes setup this plan deletes (brew, nvm, gvm, `versions.config`). Updating it phase by phase would cost more than the migration. Cut it **first**, so every later phase only has to touch a handful of files.

**Implementation Steps**:
1. **Rewrite `CLAUDE.md` to ≤ 100 lines**, plain prose and bullets (drop the RFC 2119 / Agent Rules convention). Contents:
   - What the repo is; the ownership boundary table (Nix / mise / Stow / `dotfiles.sh` prompts) and the tie-breaker
   - Hard rules: no personal data in the repo, `.nix`, or `mise.toml`; machine data in `~/.config/*/machine.config`; quote variables; `curl --proto '=https' --tlsv1.2`; never `git add`/`git commit` directly — user stages, `/commit` signs; never reference `/nix/store` in Stow packages; no home-manager
   - Shell module rules that aren't obvious from code (zsh not bash; no `set -e` in sourced modules)
   - Commands: `./dotfiles.sh install|reinstall|update|upgrade|status|rollback`, `nix flake check`
   - Transitional note "new CLI tools still go in `Brewfile` until Phase 2" (removed in Phase 2)
2. **Root `AGENTS.md`**: replace with a one-line pointer to `CLAUDE.md` (keeps other agents working)
3. **Delete `ARCHITECTURE.md`**; the design-principles that matter move into `CLAUDE.md` (agents) and `README.md` (humans)
4. **Component `AGENTS.md`**: delete `tmux/`, `ssh/`, `git/`, `nvim/`, `jj/`, `gh/` (configs are self-describing; move any genuinely non-obvious note into a comment in the config file). Keep `shell/AGENTS.md` trimmed to ≤ 50 lines: module load order, sourced-module rules, PATH order
5. **`docs/`**: delete everything except `docs/plans/2026-12-nix-migration.md` (this plan). That includes `AGENT-HARNESS-BEST-PRACTICES.md`, `architecture/`, `development/`, `quality/`, `reference/`, `security/`, and the finished/superseded plans plus `plans/README.md` and `plans/template.md`. Git history keeps them. Anything a human needs (install, commands, multi-machine/remote signing) goes in `README.md`
6. **`.claude/agents/`**: delete all six (architecture-assistant, documentation-reviewer, product-manager, security-auditor, shell-validator, README). Built-in agents plus a short `CLAUDE.md` cover this; `nix flake check` enforces the rules mechanically
7. **`.claude/commands/`**: delete `validate-agent-rules.*` (no Agent Rules format anymore), `validate-dotfiles.*` (replaced by `nix flake check` + `./dotfiles.sh status`), `show-hook-log.*` (no hook log anymore), `README.md`
8. **`.claude/settings.json` hooks**: replace the three hooks with one silent syntax hook — `zsh -n` for `*.sh`/`*.zsh`, `bash -n` for bash-shebang scripts, `nix-instantiate --parse` for `*.nix` (once Nix exists); print only on failure; no `tee` to `~/.claude/hook-output.log`. Drop the whitespace-stripper (it rewrites every edited file, including Markdown) and the Agent Rules validator
9. **`.claude/settings.json` permissions**:
   - keep the deny list (`git add`, `git commit`, force push, `sudo`, `rm -rf`, `chmod 777`, `eval`, plain-HTTP curl/wget)
   - remove allows that permit arbitrary code or writes: `python3:*`, `python:*`, `sed:*` (`-i`), `awk:*` (`system()`), `find:*` (`-exec`/`-delete`); drop allows for read-only commands Claude Code already auto-approves (`cat`, `ls`, `head`, `grep`, `wc`, …)
   - add read-only Nix/mise allows as each tool lands: `nix flake check`, `nix flake show`, `nix flake metadata`, `nix build .#*`, `nix eval .#*`, `mise ls`, `mise current`, `mise doctor`, `mise which`
   - leave to the user (prompt): `nix flake update`, `mise install`/`upgrade`, `nix profile *`; `darwin-rebuild switch` stays blocked by the `sudo` deny
10. **Global `claude-code/` package (stowed to `~/.claude`)**: keep only `commands/commit.{md,sh}` (the sanctioned signed-commit path) and `settings.json`. Delete `agents/` (harness-architect + README), `commands/git-status.*`, `commands/README.md`, `skills/pr-review/`, and `skills/README.md` (~5,700 lines). Keep the `skills/` directory itself: `skills/synced/` is gitignored and written through the `~/.claude/skills` symlink. Remove the `git-status` and `pr-review` entries from `.claude/commands`/skill listings and any `CLAUDE.md` references
11. Update `.stowrc`/`packages.config` only if a removed path was referenced (none expected)

**Expected Benefits**:
- ~24,000 → ~500 lines of agent context and tooling (repo + global); one file (`CLAUDE.md`) to keep correct
- Later phases update ~4 files instead of ~30
- Fewer, quieter hooks; no permission allows that run arbitrary code
- Rules that matter are enforced by `nix flake check`, not by prose

**Target state**:

| Keep | Size |
|---|---|
| `CLAUDE.md` | ≤ 100 lines |
| `AGENTS.md` | 1 line → `CLAUDE.md` |
| `README.md` | human docs incl. install, commands, remote box |
| `shell/AGENTS.md` | ≤ 50 lines |
| `docs/plans/2026-12-nix-migration.md` | this plan (delete when implemented) |
| `.claude/settings.json` | deny list + small allow list + 1 syntax hook |
| `claude-code/commands/commit.*`, `claude-code/settings.json` | unchanged |

#### Recommendation 0.2: Flake with checks + CI lint
**Type**: New Feature
**Effort**: Low
**Impact**: High

**Description**: Introduce a flake whose only output is `checks`, plus a GitHub Actions PR workflow. Nothing about installs changes.

**Implementation Steps**:
1. Install Determinate Nix locally (document in README)
2. `flake.nix` with `forAllSystems` over `aarch64-darwin`, `x86_64-linux`, `aarch64-linux` (checks defined for every system so the Ubuntu CI job actually runs them)
3. `nix/checks.nix` wraps scripts in `nix/checks/` (each also runs without Nix: `bash nix/checks/<name>.sh .`):
   - `shell` — every `*.sh`/`*.zsh`/`.zprofile`: `zsh -n` for zsh files; `bash -n` + `shellcheck -e SC2155` for bash files (detected by shebang; shellcheck can't parse zsh)
   - `stow` — `stow --no` for every `packages.config` entry into a temp `$HOME`; fails on conflicts or missing dirs
   - `no-store-paths` — fail if any Stow package contains `/nix/store`
   - `owner-overlap` — (Phase 1) fail if a tool appears in both `nix/packages.nix` and `mise/config.toml`
4. `.github/workflows/ci.yml` on PR: `ubuntu-latest` runs `nix flake check`; actions pinned by commit SHA

**Expected Benefits**:
- First CI for the repo; syntax/Stow regressions caught on every PR

#### Recommendation 0.3: Portability prep and non-interactive mode
**Type**: Refactoring
**Effort**: Low
**Impact**: Medium

**Implementation Steps**:
1. `shell/core.sh`: after `brew shellenv`, move Homebrew's dirs to just ahead of the first system dir (not the end — that would let Apple's `/usr/bin/git` win), giving mise → Nix → Homebrew → system
2. `shell/core.sh`: if `nix` isn't on `PATH`, source `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh` (Ubuntu zsh doesn't read `/etc/profile.d`)
3. ~~Portable `stat` helper~~ — not needed: the only BSD-only call (`get_battery_status`) is already macOS-guarded; others fall back to GNU `stat`
4. `dotfiles.sh`: `--non-interactive` flag (or `DOTFILES_NONINTERACTIVE=1`) skips identity/SSH/GPG/hostname prompts. `DOTFILES_OS` deferred to the Phase 3 OS-dispatch work

### Phase 1 — mise for language runtimes (macOS, before Nix)

#### Recommendation 1.1: Replace nvm, gvm, rustup PATH hacks, gopls, npm-globals with mise
**Type**: Refactoring
**Effort**: Medium
**Impact**: High

**Description**: Biggest brittleness win, independent of Nix. mise is temporarily installed from the Brewfile; Phase 2 moves it to Nix.

**Implementation Steps**:
1. Add `brew "mise"` to the Brewfile (temporary). Before going further, verify Homebrew's build: `mise --version` starts in ≲30 ms, and `uv` + `npm:@biomejs/biome` install (signature checks need TLS 1.3). If not, use the upstream release binary
2. New Stow package `mise/` → `packages.config`: `mise:$XDG_CONFIG_DIR/mise`; `config.toml` per the Appendix (versions copied from `versions.config` and `npm-globals/package.json`; Rust pinned exactly); generate the lock with `mise lock --global` and commit `mise.lock` + `locks/` (the folded Stow dir writes them into the repo)
3. New `shell/mise.sh`: add `~/.local/share/mise/shims` to `PATH`; in interactive shells run `mise activate zsh`
4. Enable idiomatic version files so existing project files work unchanged: `idiomatic_version_file_enable_tools = ["node", "python", "go"]` (`.nvmrc`, `.node-version`, `.python-version`, `.go-version`); `.tool-versions` and `mise.toml` work by default
5. Delete `shell/nvm.sh`, `shell/gvm.sh`; simplify `shell/rust.sh`, `shell/uv.sh`, `shell/languages.sh`
6. Remove `get_version_requirement` callers for node/go/python/gopls; remove those entries from `versions.config` (other entries stay until Phase 2)
7. `dotfiles.sh`: replace nvm/gvm/gopls/npm-globals/uv-python blocks in `install`/`update`/`upgrade`/`check_dependencies` with `mise install --locked` (update) and `mise upgrade --bump && mise lock --global` (upgrade)
8. Delete `npm-globals/`; remove `rustup`, `uv` from Brewfile; `brew uninstall rust rustup uv` (the leftover `rust` formula shadows rustup's cargo)
9. Uninstall nvm (`~/.config/nvm`) and gvm (`~/.gvm`) after verifying (document; never automatic)
10. Add the `owner-overlap` check and a `mise-lock` check (`mise lock --global --dry-run` reports no changes)
11. Docs: `CLAUDE.md` (runtimes → mise), `shell/AGENTS.md`, `README.md`

**Expected Benefits**:
- No `curl | bash`, no lazy-load wrappers, faster shell startup
- Exact pins (`go 1.26.4`) with a committed lockfile
- Per-project `mise.toml`, `.tool-versions`, `.nvmrc` all work, and teammates can use them without Nix
- `npm i -g` works (mise's node is user-writable) — but tools belong in `config.toml`

### Phase 2 — Nix for general tools on macOS

#### Recommendation 2.1: nix-darwin replaces the Brewfile
**Type**: Refactoring
**Effort**: Medium
**Impact**: High

**Implementation Steps**:
1. `nix/packages.nix`: `stow git gnupg starship tmux neovim tree-sitter luarocks tig gh delta cmake ripgrep jq just shellcheck direnv nix-direnv` + `mise` from `nix/mise.nix` (upstream release binary — nixpkgs' build is 233 MB / ~200 ms startup / no TLS 1.3); `gnupg` from `nix/gnupg.nix`. `duckdb` goes to mise (aqua backend) in Phase 1 + `pinentry-curses`
2. `nix/gnupg.nix`: `pkgs.gnupg.overrideAttrs` → 2.5.24 from upstream, `patches = [ ]` (nixpkgs' 37 patches are FreePG/Debian behavior changes written for 2.4; ship upstream as-is, like Homebrew), `postPatch = ""` (2.4's keyserver substitution doesn't apply). Not in the binary cache, so it builds locally on each gnupg bump (~37 min, mostly tests); CI needs a Nix binary cache so PRs don't rebuild it. After switching, `gpgconf --kill all` so the 2.4/brew agent doesn't linger
3. `nix/darwin.nix`: `environment.systemPackages` from the shared list; `homebrew.enable = true; homebrew.casks = [ "claude-code" "docker-desktop" ]; homebrew.onActivation.cleanup = "none";` (switch to `"uninstall"` once trusted)
4. Homebrew stays installed (the `homebrew` module requires it); `dotfiles.sh` installs it on macOS if missing
5. First activation: nix-darwin refuses to overwrite existing `/etc/zshrc`, `/etc/zshenv`, `/etc/bashrc` — rename each to `*.before-nix-darwin` (documented step, done by the user)
6. `sudo nix run nix-darwin -- switch --flake .#default --impure`
7. Verify `which -a <tool>` resolves to `/run/current-system/sw/bin` before `/opt/homebrew/bin` for each tool; then `brew uninstall` the migrated formulas
8. **Keep the Brewfile in git until Phase 2 is verified on every Mac**, then delete it and `versions.config` (remaining `status` version checks are replaced by "is it in the flake/mise lock")
9. Per-project flakes: new Stow package `direnv/` → `~/.config/direnv/direnvrc` that sources nix-direnv from the stable profile path (`/run/current-system/sw/share/nix-direnv/direnvrc` on macOS via `environment.pathsToLink = [ "/share/nix-direnv" ]`; `~/.nix-profile/share/nix-direnv/direnvrc` on Ubuntu); new `shell/direnv.sh` runs `direnv hook zsh` after the mise hook
10. Generated `gpg-agent.conf`: keep the curses/tty pinentry preference (works in tmux and over SSH), but resolve it via the stable profile path (`/run/current-system/sw/bin/…` on macOS, `~/.nix-profile/bin/…` on Ubuntu), never a store path. Add `pinentry-curses` to the shared package list
11. CI: `macos-latest` job runs `nix build .#darwinConfigurations.default.system --impure`
12. Docs: `CLAUDE.md` (drop the transitional Brewfile note; tools → `nix/packages.nix`, casks → `nix/darwin.nix`), `README.md` install flow

**Expected Benefits**:
- General tools pinned by `flake.lock`; atomic switch; `darwin-rebuild --rollback`
- CI proves the macOS system builds before any machine pulls it

### Phase 3 — Cleanup and macOS end-to-end testing

#### Recommendation 3.1: Shrink `dotfiles.sh` to a thin wrapper with OS-dispatch seams
**Type**: Refactoring
**Effort**: Medium
**Impact**: Medium

**Description**: Keep the command surface; back it with Nix + mise + Stow. Structure OS-specific work as one function per concern (`bootstrap_os`, `install_nix`, `apply_tools`, `set_hostname`, `write_ssh_machine_config`, `set_login_shell`) with only the macOS branch implemented; Phase 4 fills in the Linux branches.

| Command | Behavior |
|---|---|
| `install` | `bootstrap_os` → `install_nix` → `apply_tools` → `mise install` → stow `packages.config` → identity prompts |
| `reinstall` | Restow all packages (unchanged) |
| `update` | `apply_tools` + `mise install` (converge to lockfiles) → restow |
| `upgrade` | `nix flake update` + `mise upgrade --bump` → `update`; show `nix store diff-closures` and mise diff; user commits via `/commit` |
| `status` | Stow status (unchanged) + current Nix generation and lockfile age + `mise ls --missing` + security/permission checks (unchanged). Fast: never builds |
| `rollback` | NEW: `sudo darwin-rebuild --rollback`. Covers Nix tools only; mise keeps prior versions installed (revert `config.toml`/`mise.lock` via git); casks are not rolled back |
| `uninstall` | `stow -D` (unchanged); document nix-darwin uninstaller separately |

Keep: all Stow logic, `detect_ssh_keys`, `configure_git_user`, `detect_gpg_keys`, `configure_machine_keys`. Remove `set_version_pin` (and its `sed -i ''`). Target ≤ 400 lines. Docs: commands in `CLAUDE.md` and `README.md`.

Lockfile updates stay manual: `./dotfiles.sh upgrade` locally, then `/commit` (the repo requires GPG-signed commits, so no bot commits).

#### Recommendation 3.2: macOS fresh-install e2e
**Type**: New Feature
**Effort**: Low
**Impact**: Medium

**Description**: Until Ubuntu lands, this is the only full fresh-machine test, so it runs on PRs that touch install-relevant paths, not just weekly.

**Implementation Steps**:
1. `e2e-darwin.yml` on `macos-latest` (passwordless sudo on runners): triggered by PRs touching `dotfiles.sh`, `flake.*`, `nix/**`, `mise/**`, `shell/**`, `packages.config`, plus weekly + manual. Runs `./dotfiles.sh install --non-interactive`, then asserts:
   - `zsh -i -c 'command -v nvim rg gh node go gopls cargo uv duckdb'` succeeds
   - `node --version` / `go version` match `mise/config.toml`
   - `./dotfiles.sh status` exits 0
   - `zsh -i -c exit` emits no stderr and finishes within a time budget
   - re-running `install` is a no-op (idempotence)
   - per-project fixtures switch versions on `cd`: a `mise.toml`, a `.tool-versions`, an `.nvmrc`, and a `flake.nix` + `.envrc` project each resolve the expected `node` version

### Phase 4 — Ubuntu support (remote box, x86_64 + aarch64)

Starts only after Phases 0–3 are complete and verified on every Mac.

#### Recommendation 4.1: Linux install path
**Type**: New Feature
**Effort**: Medium
**Impact**: High

**Implementation Steps**:
1. `flake.nix`: `packages.{x86_64,aarch64}-linux.default = pkgs.buildEnv { name = "dotfiles-env"; paths = import ./nix/packages.nix { … }; }` (already sketched via `forAllSystems`)
2. Fill in the Linux branches of the Phase 3 dispatch functions:
   - `bootstrap_os` — `sudo apt-get install -y git curl ca-certificates xz-utils build-essential zsh`
   - `install_nix` — Determinate installer (`--no-confirm` when non-interactive)
   - `apply_tools` — `nix profile add .#default` first time, `nix profile upgrade dotfiles-env` after
   - `set_hostname` — `hostnamectl` (skipped by default on a remote box; hostnames are usually set by the provider)
   - `write_ssh_machine_config` — no `UseKeychain` on Linux
   - `set_login_shell` — `chsh -s /usr/bin/zsh` (user-confirmed); never a Nix zsh, so a broken Nix can't lock you out over SSH
   - `rollback` — `nix profile rollback`
3. Generated `gpg-agent.conf`: `pinentry-curses` (headless) via the stable `~/.nix-profile/bin` path
4. Remote bootstrap documented: `ssh <box>` → `git clone` → `./dotfiles.sh install` (interactive prompts work over SSH; `--non-interactive` for re-provisioning)
5. Docs: `README.md` "Ubuntu (remote)" section, `CLAUDE.md` Linux notes, `shell/AGENTS.md` (nix-daemon sourcing)

#### Recommendation 4.2: Commit signing and keys on the remote box

> **Superseded (2026-12-30):** the box gets its own GPG and SSH keys, generated there and added to GitHub; `install` picks them up as on macOS. The forwarding design below is kept for reference only.

**Type**: New Feature
**Effort**: Medium
**Impact**: High

**Description**: The repo requires GPG-signed commits, and the Ubuntu box is remote. Use **GPG agent forwarding**: the Mac's `ssh` config `RemoteForward`s the local `S.gpg-agent.extra` socket to the box (remote `sshd` needs `StreamLocalBindUnlink yes`); the box holds only the public key. The private key never leaves the Mac; signing works only while connected. Fallback if something must sign while you're disconnected: a signing-only subkey on the box.

**Implementation Steps**:
1. Machine-specific SSH host block for the box with the `RemoteForward` line goes in `~/.config/ssh/machine.config` (written by `dotfiles.sh`, never committed)
2. Remote: import public key; `gpg-agent` disabled from autostarting a local agent that would shadow the forwarded socket
3. SSH agent forwarding (`ForwardAgent`) only for that host, for git over SSH
4. `shell/security.sh` checks on Linux: forwarded socket present when `SSH_CONNECTION` is set; warn otherwise
5. Docs: `README.md` remote-signing section (forwarding setup; threat model: root on the box can use the forwarded agent while you're connected)

#### Recommendation 4.3: Ubuntu CI on both architectures
**Type**: New Feature
**Effort**: Low
**Impact**: High

**Implementation Steps**:
1. `linux-e2e` job, matrix `ubuntu-24.04` (x86_64) and `ubuntu-24.04-arm` (aarch64) runners (VMs with sudo; avoids container init issues)
2. Same assertions as the macOS e2e (3.2), plus `--non-interactive` install and idempotence
3. Runs on every PR (Linux runners are cheap); macOS e2e can then drop to install-path PRs + weekly

## Progress

### Phase 0 — done (2026-12-26)

Commits on branch `nix`: `b9bcec9` (harness diet, flake + checks + CI, portability prep, this plan), `ec7beea` (`flake.lock`). `nix flake check` passes on aarch64-darwin; Linux systems are checked by CI.

What landed:
- **Harness diet (0.1):** 65 files / ~23,700 lines removed (`ARCHITECTURE.md`, `docs/` except this plan, 6 component `AGENTS.md`, repo agents + commands, global `harness-architect`, `git-status`, `pr-review`, READMEs). Before deleting, two agents extracted ~20 verified facts into `CLAUDE.md` (97 lines), `README.md`, `shell/AGENTS.md` (50 lines), and config comments. Many deleted docs were wrong about the code (e.g. claimed HTTPS-only git while `.gitconfig` rewrites GitHub to SSH).
- **Settings:** three logging hooks → one silent syntax hook (`zsh -n` / `bash -n` / `nix-instantiate --parse`); removed `python`, `sed`, `awk`, `find` and read-only allows; added `nix flake check|show|metadata` and `bash nix/checks/` allows.
- **Flake + CI (0.2):** `flake.nix` (checks only), `nix/checks.nix`, `nix/checks/{shell,stow,no-store-paths}.sh`, `.github/workflows/ci.yml` (actions pinned by SHA).
- **Portability (0.3):** PATH order fix and Nix daemon sourcing in `shell/core.sh`; `--non-interactive` in `dotfiles.sh`; fixed `help` printing `show_help` instead of the script name.

Deviations from the plan:
- Homebrew moves ahead of system dirs, not to the end of PATH (see 0.3 step 1)
- `zsh-syntax` + `shellcheck` checks merged into one `shell` check; the `agent-rules` check was dropped with the Agent Rules format
- Portable `stat` helper and `DOTFILES_OS` not needed yet
- Removed the dangling `~/.claude/agents` symlink. On a fresh clone `claude-code/skills/` no longer exists (no tracked files), so `~/.claude/skills` becomes a real dir and synced skills stay out of the repo

Found during Phase 0, deferred:
- [x] `install` links `starship.toml` twice (`ln -sf` + stowing `misc` to `~`), leaving a stray `~/starship.toml` → fix in 3.1
- [x] `shell/agents.sh` `start_gpg_agent` still replaces `~/.gnupg/gpg.conf` with a symlink to `~/.config/gpg/machine.config` if that file exists (legacy; nothing writes it now) → delete in 3.1
- [x] `status` version parsing truncates versions (`jq 1.8.2` → `1.8`) and reports false "version issues" → goes away when `versions.config` is removed (Phases 1–2)
- [x] jj removed entirely (2026-12-26): package, `shell/jj.sh`, Brewfile/versions/packages entries; unstowed

### Phase 1 pre-flight spike — done (2026-12-26)

Ran mise from nixpkgs (pinned to `flake.lock`'s rev) with all state in a throwaway dir, using Appendix B's config.

| Assumption | Result |
|---|---|
| mise installs the planned tools | ✅ 11/13: node, go, python, rust, gopls, typespec, eslint, nodemon, ncu, prettier, typescript. ❌ `uv` and `npm:@biomejs/biome` — signature/provenance verification failed (see TLS below) |
| Lockfile | ✅ `mise lock --global` writes `mise.lock` next to the global config, with checksums + URLs for macOS **and Linux x64/arm64**, plus a `locks/` dir pinning each npm tool's dependency tree. ⚠️ `mise install` does *not* write it — must run `mise lock --global` explicitly. No experimental flag needed |
| Python | ✅ `python = "3.14"` locks to 3.14.11 |
| Rust | ⚠️ installs via rustup into `RUSTUP_HOME`/`CARGO_HOME`, but `rust = "stable"` is locked as just `stable` — not reproducible. Pin an exact version. A leftover Homebrew `rust` formula (no dependents) conflicts with rustup; the `cargo` shim fell through to it |
| Version files | ✅ `.nvmrc`, `.node-version`, `.python-version`, `.go-version`, `.tool-versions`, `mise.toml` all switch versions |
| Shims in non-interactive shells | ✅ node, go, python3, gopls, tsc resolve via shims in `zsh -f` |
| nixpkgs mise binary | ❌ **233 MB**, ~200 ms startup for *every* invocation (`--version`, `hook-env`) — that's per prompt with `activate` and per call with shims. ❌ Its HTTP client fails TLS to `tuf-repo-cdn.sigstore.dev`, which is TLS 1.3-only (curl capped at 1.2 fails the same way) — the cause of the uv/biome failures. Version 2026.11.6 vs upstream 2026.12.18 |
| nixpkgs coverage | ✅ all 22 Phase 2 packages exist on aarch64-darwin, x86_64-linux, aarch64-linux |
| nixpkgs versions vs brew | Same or close for most. Notable lags: **gnupg 2.4.9 vs 2.5.24** (your key is RSA 3072 on keyboxd, which 2.4 supports; restart gpg-agent when switching), **duckdb 1.5.5 vs 2.0.1** (major), shellcheck 0.11.0 vs 0.12.0, git 2.56.1 vs 2.98.0, cmake 4.5.1 vs 4.5.2 |

| gnupg 2.5.24 override | ✅ Builds unpatched against nixpkgs' libgcrypt 1.12.5 etc. (only change needed: `postPatch = ""`). Test suite: 87 pass, 1 skip, 0 fail. Reads the existing keyboxd keyring and RSA 3072 signing key. ⚠️ **37 min** local build, almost all of it the test suite |

Consequences for the plan:
1. **Don't use nixpkgs' mise.** Phase 1 installs mise from Homebrew (as already planned) and step 1 now *measures* it: `mise --version` must start in ≲30 ms and `uv`/biome must install. If Homebrew's build also fails, use the upstream release binary. Phase 2 packages the upstream release binary in the flake (`nix/mise.nix`: `fetchurl` of the GitHub release + sha256, per platform) instead of `pkgs.mise`, unless nixpkgs is fixed by then. Not tested yet: downloading and running the upstream binary needs your approval.
2. **Lockfile workflow:** `update` = `mise install --locked`; `upgrade` = `mise upgrade --bump && mise lock --global`. Commit `mise.lock` **and** `locks/`. Add a check that the lock is in sync (`mise lock --global --dry-run` reports no changes).
3. **Pin Rust exactly** (`rust = "1.101.0"`, current stable) and `brew uninstall rust rustup` in Phase 1.
5. **gnupg build cost:** keep tests on locally (it's the signing tool). CI must not rebuild it on every PR: cache the build (Determinate's FlakeHub Cache / magic-nix-cache, or Cachix) before the macOS darwin-build job lands in 2.1.
4. **Per-tool exceptions to "general tools → Nix"** where nixpkgs lags meaningfully: `duckdb` → mise; `gnupg` → Nix with a 2.5.24 override (`nix/gnupg.nix`, see 2.1).

### Phase 1 — mise for runtimes (2026-12-26)

Homebrew's mise 2026.12.17 passed the gate: `--version` 30–50 ms, `hook-env` ~40 ms warm, and uv / biome / duckdb install (its HTTP client handles the TLS 1.3-only Sigstore host).

What landed:
- **`mise/` Stow package** at `mise/.config/mise/` (target `$HOME`, so `~/.config/mise` folds into the repo and `mise.lock` + `locks/` are written there and committed). 14 tools: node, go, python, rust, uv, duckdb, gopls, and the 7 npm tools.
- **Prefixes in config, exact versions in the lock** (`node = "24"` → 24.24.0). Exceptions: `rust = "1.101.0"` (rustup can't resolve prefixes) and `npm:eslint = "9.39.2"` (every 9.x is deprecated on npm, so a prefix stays unresolved). Resolving the prefixes moved several tools to newer patch/minor releases (node 24.18→24.24, go 1.26.4→1.26.12, uv, biome, typespec, prettier, nodemon, ncu).
- **Shell:** `shell/mise.sh` puts shims on PATH for every shell; `activate_mise` runs *last* in `dotfiles.zsh`. Activating earlier made startup ~1 s: mise's chpwd hook (~60 ms) fired on every `cd` the modules make while loading. Deleted `nvm.sh`, `gvm.sh`, `rust.sh`, `uv.sh`; `languages.sh` is 2 lines. mise's rust bin path is `~/.cargo/bin`, so `cargo install`ed tools still resolve.
- **`dotfiles.sh`:** nvm/gvm/gopls/uv-Python/npm-globals and just/duckdb blocks → `mise install --locked` (update) and `mise upgrade && mise lock --global` (upgrade); `check_dependencies` checks `mise` instead of nvm/gvm/rustup/uv/duckdb; 1,464 → ~1,150 lines. `status` lists every mise tool with ✅/❌.
- **Removed:** `npm-globals/`, `get_version_requirement` + `install_npm_globals`, runtime entries in `versions.config`, `uv`/`rustup`/`duckdb` from the Brewfile (+ `mise`).
- **Checks:** `owner-overlap` (mise vs Brewfile formulas; extend to `nix/packages.nix` in Phase 2); CI job `mise-lock` (`mise lock --global --dry-run` must report 0 changes — needs network, so it's not a flake check). Read-only `mise ls|current|doctor|which|where` allowed in `.claude/settings.json`.

Not yet verified:
- [x] Shell startup: 0.14 s on power vs the 0.24 s baseline (nvm/gvm/uv modules gone; mise activates last). Earlier readings of 0.37 s were taken while the laptop was throttled at 7% battery
- [x] User cleanup after a few days on mise (2026-12-27): `brew uninstall rust rustup uv duckdb`; `rm -r ~/.config/nvm ~/.gvm ~/.local/share/uv/python`

### Phase 2 — Nix for CLI tools on macOS (2026-12-26; activated 2026-12-27)

What landed (system built with `nix build`, not yet activated):
- `flake.nix` + nix-darwin input (`darwinConfigurations.default`); `nix/darwin.nix`, `nix/packages.nix` (17 tools + gnupg), `nix/gnupg.nix` (2.5.24; reused the earlier 37-min build), `nix/mise.nix` (Linux only).
- **nix-darwin doesn't manage shell files** (`programs.zsh/bash.enable = false`). Its `/etc/zshrc` would drop Apple's Home/End/Delete key bindings and turn on `SHARE_HISTORY`; instead `shell/core.sh` adds `/run/current-system/sw/bin` + its zsh completions. Bonus: no `/etc/*.before-nix-darwin` renames needed. nix-darwin still writes `/etc/ssh/ssh(d)_config.d/*`, `pam.d/sudo_local` (empty), `sudoers.d`, `ssl/certs`, `terminfo`.
- **mise stays a Homebrew formula on macOS**, declared in `homebrew.brews`. Large binaries launched from the read-only `/nix/store` re-run macOS's launch security check every time: mise (180 MB) costs ~150 ms per launch from the store vs ~10 ms from Homebrew; re-signing ad-hoc didn't help (0 user / 0 sys time — it's all pre-exec). Small Nix binaries pay this once after each update.
- **`source_cached_init`** (`shell/utils.sh`) replaces starship's mtime-based init cache: Nix store files are dated 1970, so updates show up only as a new resolved path. Also used for direnv's hook.
- **direnv + nix-direnv:** `direnv/` Stow package (`direnvrc` loads nix-direnv from a profile path), `shell/direnv.sh`, activated after mise.
- **Brewfile** shrunk to mise + 2 casks, mirroring `homebrew.*` until Phase 3 drops `brew bundle` from `dotfiles.sh`. `owner-overlap` now checks Nix vs mise vs Homebrew (Brewfile + `homebrew.brews`).
- **CI:** evaluates (doesn't build) the macOS system on Ubuntu. Building on PRs would rebuild gnupg (~40 min) without a binary cache; full builds move to the weekly macOS install test (3.2). Cachix/FlakeHub cache: not set up (needs an account).
- Dropped from the planned list: `delta` (not installed/used), `zsh` (login shell is `/bin/zsh`).

Remaining (user):
- [x] Activate (generation 1, 2026-12-27): git/gpg 2.5.24/nvim/tmux/starship resolve from `/run/current-system/sw/bin`, mise from Homebrew; startup 0.16 s
- [x] Point gpg-agent at Nix's pinentry and restart GnuPG's daemons on 2.5.24 from Nix (2026-12-27; signing verified)
- [x] `brew uninstall` the formulas Nix now provides (and `jj`, `rust`, `rustup`, `uv`, `duckdb`, `zsh` from Phase 1)

### Phase 3 — `dotfiles.sh` on Nix + mise + Stow (2026-12-27)

What landed:
- **`dotfiles.sh`** (1,147 → 955 lines): `bootstrap_os` (checks Homebrew + Nix, prints their installers rather than piping them into a shell), `apply_tools` (`sudo darwin-rebuild switch`; first run builds the system from `flake.lock` and uses its own darwin-rebuild, so nothing unpinned runs), `rollback_tools`, `check_dependencies` (one loop, after apply), `stow_all --restow|--delete` (replaces two copies of the package loop and uninstall's buggy manual symlink sweep), `link_dotfiles`, `install_runtimes`. `install` = bootstrap → apply → check → link → identity → tmux → runtimes; `update` = apply → link → runtimes → tmux; `upgrade` = `nix flake update` → apply → `nix store diff-closures` → mise upgrade + relock → `brew upgrade` → `:Lazy update`; new `rollback`. Linux branches print "Phase 4" and fail. The identity/SSH/GPG/hostname code (~450 lines) is unchanged — the ≤ 400-line target assumed it would shrink; it didn't need to.
- **Removed:** `Brewfile`, `versions.config`, `install_brew_packages`, `set_version_pin`, `validate_tool_versions` (and its false "version issues"). `status` shows the Nix generation and how old the nixpkgs pin is.
- **Bug fixes:** starship config moved to `misc/.config/starship.toml` so Stow places it (no more `ln -sf` + stray `~/starship.toml`); `start_gpg_agent` no longer can replace `~/.gnupg/gpg.conf` with a symlink to the unused `~/.config/gpg/machine.config`; `configure_machine_keys` no longer creates that dir.
- **`status` exits 1 when anything an install puts in place is missing:** a package not linked, a tool, a runtime, mise, or the Nix system. It also starts a fresh `zsh -i` and fails if startup writes to stderr or if Nix's `git` is shadowed on PATH (covers gpg 2.5 too: same profile). Keys, agents, GitHub, and permissions are still reported but don't fail it (they're session-dependent, and a `--non-interactive` install doesn't set up keys). Fixed along the way: link checks used a dry-run `--restow`, which re-plans every existing link and hid a missing one among them; a plain `stow --no` dry run plans actions only for missing links.
- **macOS install test:** `.github/workflows/e2e-darwin.yml` runs `install --non-interactive` twice, `git diff --exit-code`, then `./dotfiles.sh status` on a fresh runner, weekly and on demand (not per PR: it builds gnupg, ~40 min, until there's a binary cache). A separate e2e script was tried and folded into `status` instead.

Verified 2026-12-27: `./dotfiles.sh update`. Not yet verified: `upgrade`, `rollback` (need sudo, so run by the user); first run of the macOS install workflow (`workflow_dispatch` only works once the workflow is on `main`).

## Implementation Checklist

- [x] 0.1: Harness diet — `CLAUDE.md` ≤ 100 lines with the boundary; delete `ARCHITECTURE.md`, component `AGENTS.md` (except shell), `docs/` (except this plan), repo agents and commands; one syntax hook; tighten allows
- [x] 0.2: Flake with checks for all systems; `ci.yml` on PRs
- [x] 0.3: `core.sh` PATH order + nix-daemon sourcing, `--non-interactive` (portable `stat` not needed: the only BSD-only call is already macOS-guarded)
- [x] 1.1: mise Stow package + `mise.lock`; idiomatic version files; `shell/mise.sh`; delete nvm/gvm/npm-globals; overlap check (user cleanup pending)
- [x] 2.1: nix-darwin + shared `nix/packages.nix`; casks via `homebrew`; direnv + nix-direnv for flake projects (user: pinentry switch + `brew uninstall` pending)
- [x] 3.1: `dotfiles.sh` on darwin-rebuild with OS-dispatch seams; `rollback`; Brewfile + `versions.config` removed
- [x] 3.2: macOS fresh-install test (`status` is the assertion) — workflow not yet run
- [ ] **Gate:** Phases 0–3 verified on every Mac
- [ ] 4.1: Ubuntu `buildEnv` + Linux branches in `dotfiles.sh`
- [ ] 4.2: Remote commit signing (GPG agent forwarding)
- [ ] 4.3: `linux-e2e` CI on x86_64 + aarch64

## Risks and Mitigations

| Risk | Mitigation |
|---|---|
| macOS upgrade breaks `/nix` volume or `_nixbld` users | Determinate installer; document `/nix/nix-installer repair`; login shell is `/bin/zsh`, so you can always get a shell |
| Nix/mise breakage locks you out of a remote Ubuntu box | Login shell is apt `zsh`; `dotfiles.zsh` modules degrade gracefully when Nix/mise are missing (existing "never `set -e` in sourced modules" rule) |
| Secrets leaking into world-readable `/nix/store` or committed `mise.toml` | Rule in `CLAUDE.md`; `machine.config` includes unchanged; existing `.gitignore` secret patterns |
| Same tool from two owners, or a project with both a flake and a mise file | `owner-overlap` flake check; documented PATH/hook order (direnv after mise) |
| nixpkgs lags on fast-moving tools (neovim, duckdb, gnupg) | nixpkgs-unstable; per-package overlay or move to mise (aqua backend) if needed; `claude-code` stays a cask |
| mise lockfile feature maturity | Verify in pinned mise version during Phase 1; fall back to exact versions in `config.toml` |
| Breaking the shell between phases | Phase 1 keeps non-language `versions.config` entries; Brewfile kept until Phase 2 verified on all Macs |
| Backing out the migration | Each phase is a separate signed commit; revert + `brew bundle` (Brewfile still in history) + nix-darwin uninstaller; nvm/gvm dirs deleted only manually after verification |
| Docs drift back to old patterns | Only ~4 context files left; each phase updates them in the same commit; mechanical rules live in `nix flake check` |
| Deleting docs loses something useful | Git history keeps everything; skim each file for non-obvious facts and move them into `CLAUDE.md`, `README.md`, or a config comment before deleting |

## Documentation Impact

After 0.1, only these files carry context, and each phase updates them in the same commit:

| File | P0 | P1 mise | P2 Nix macOS | P3 cleanup | P4 Ubuntu |
|---|---|---|---|---|---|
| `CLAUDE.md` | **rewrite** (≤ 100 lines, boundary, transitional note) | runtimes → mise | tools → Nix, casks; drop transitional note | commands | Linux notes |
| `README.md` | absorb human docs from `docs/` | runtimes, per-project files | install flow | commands, `rollback` | Ubuntu (remote) section, remote signing |
| `shell/AGENTS.md` | **trim** (≤ 50 lines), PATH order | nvm/gvm → mise | | | nix-daemon sourcing |
| `.claude/settings.json` | **trim** hooks + allows | mise allows | Nix allows, `.nix` in syntax hook | | |

**Update Order** (per phase): implement → update the files above → user stages → `/commit`.

## Success Criteria

*macOS conversion (Phases 0–3):*
- [ ] Fresh Mac: `./dotfiles.sh install --non-interactive` passes in the macOS e2e job
- [x] No `curl | bash` steps except the Nix and Homebrew installers
- [ ] `./dotfiles.sh rollback` restores the previous Nix generation
- [x] `dotfiles.sh` cut to 955 lines; the rest is identity/key setup (target of 400 dropped)
- [x] Nix writes nothing under `$HOME`; every dotfile is a Stow symlink; no tool has two owners
- [x] No personal data in the repo, `/nix/store`, or `mise.toml`
- [x] No context file mentions Brewfile (formulas), nvm, gvm, or `versions.config`
- [x] Agent context ≤ ~500 lines total (`CLAUDE.md`, `AGENTS.md`, `shell/AGENTS.md`); one PostToolUse hook; no allow rules that run arbitrary code (179 lines)
- [x] Projects with `mise.toml`, `.tool-versions`, `.nvmrc`, or `flake.nix` + `.envrc` all get their pinned versions on `cd` (`go.mod`/`.go-version` too; not written to the global lock, see `lockfile_idiomatic_version_files`)
- [x] Shell startup is no slower than today (`shell/profile-startup.sh`): 0.15 s vs 0.24 s

*Ubuntu (Phase 4):*
- [ ] Fresh Ubuntu 24.04 on x86_64 and aarch64: `./dotfiles.sh install --non-interactive` passes in CI on every PR
- [ ] Every Nix-managed tool and mise-managed runtime reports the same version on the Mac and the Ubuntu box at the same commit (casks excluded)
- [ ] Signed commits work on the remote box over SSH without its private key living there
- [ ] `./dotfiles.sh rollback` works on Ubuntu (`nix profile rollback`)

## Questions for Feedback

- [x] Ubuntu architecture: **both** x86_64 and aarch64 (CI matrix in 4.3)
- [x] Ubuntu machine: **remote** over SSH; added **after** the macOS conversion (Phase 4)
- [x] Remote signing: **the box gets its own GPG and SSH keys** (decided 2026-12-30), not agent forwarding, so it can sign while you're disconnected. `install` finds a local key the same way on both OSes; 4.2's forwarding steps are dropped
- [x] Rust: mise `rust` (wraps rustup), pinned to an exact version — works in the spike
- [x] Python: mise owns interpreters (3.14 → 3.14.11 in the lock); uv from mise uses them
- [x] duckdb: from mise (aqua backend) — nixpkgs has 1.5.5 vs 2.0.1
- [x] gnupg: Nix, overridden to 2.5.24 (`nix/gnupg.nix`) — nixpkgs only packages the 2.4 LTS branch
- [x] Global Claude config: only `/commit` is used → keep `commit.*` and `settings.json`, delete the rest (0.1 step 10)
- [ ] Should Claude be allowed to run `mise install` / `nix flake update` without prompting, or keep all state changes user-initiated? (default: prompt)

## Appendix A: `flake.nix` sketch

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    # Intentionally no home-manager: Stow owns $HOME.
  };

  outputs = { self, nixpkgs, nix-darwin, ... }:
    let
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      toolsFor = pkgs: import ./nix/packages.nix { inherit pkgs; inherit (pkgs) lib; };
    in {
      # Ubuntu (and a fallback on macOS): `nix profile add .#default`
      packages = forAllSystems (pkgs: {
        default = pkgs.buildEnv { name = "dotfiles-env"; paths = toolsFor pkgs; };
      });

      # macOS: `sudo darwin-rebuild switch --flake .#default --impure`
      darwinConfigurations.default = nix-darwin.lib.darwinSystem {
        system = "aarch64-darwin";
        modules = [
          ./nix/darwin.nix          # imports nix/packages.nix into environment.systemPackages
          {
            nix.enable = false;     # Determinate Nix manages the daemon
            system.primaryUser = builtins.getEnv "USER";  # --impure; keeps usernames out of the repo
          }
        ];
      };

      checks = forAllSystems (pkgs: import ./nix/checks.nix { inherit pkgs; src = self; });
    };
}
```

## Appendix B: `mise/config.toml` sketch

Versions copied from today's `versions.config` and `npm-globals/package.json`.

```toml
[tools]
node = "24.18.0"
go = "1.26.4"
python = "3.14"
rust = "1.101.0"           # exact, so the lock pins it ("stable" locks as just "stable")
uv = "0.11.25"
"go:golang.org/x/tools/gopls" = "0.22.0"
"npm:@biomejs/biome" = "2.3.11"
"npm:@typespec/compiler" = "1.7.1"
"npm:eslint" = "9.39.2"
"npm:nodemon" = "3.1.11"
"npm:npm-check-updates" = "19.3.1"
"npm:prettier" = "3.7.4"
"npm:typescript" = "5.9.3"
duckdb = "2.0.1"           # aqua backend; nixpkgs lags (1.5.5)

[settings]
lockfile = true          # `mise lock --global` writes mise.lock + locks/ next to this file (committed via the Stow package)
idiomatic_version_file_enable_tools = ["node", "python", "go"]   # .nvmrc, .node-version, .python-version, .go-version
```

---

**Document Status**: Draft - Awaiting Feedback
**Next Review**: After answers to Questions for Feedback
