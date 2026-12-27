# shell/

Zsh modules sourced at startup. The entry point is `zsh/.config/zsh/dotfiles.zsh`
(stowed to `~/.config/zsh/`), which finds the repo from its own real path and sources
these files from the checkout. `~/.zshrc` is a real, untracked file: `install`
prepends one line that sources `dotfiles.zsh`, so anything appended later (installers,
personal exports) overrides these modules. Machine/org env vars (e.g. `GOPRIVATE`) go
in `~/.config/shell/machine.env`, sourced from `languages.sh`. No personal data here.

## Load order (`dotfiles.zsh`)

1. `utils.sh` – helpers everything else uses (`add_to_path`, battery, key helpers).
2. `core.sh` – XDG vars, `typeset -U PATH path`, Nix daemon profile, nix-darwin's
   bin dir + completions, cached `brew shellenv`, compinit.
3. `aliases.sh` – after core: `alias vim=$(which nvim)` resolves at load time.
4. `languages.sh` – `mise.sh` (mise's shims on PATH), `direnv.sh`, `machine.env`.
5. `functions.sh` – defines `fix_security_permissions`, `security_status`,
   `clear-caches`; must come before the security block and `prompt.sh`.
6. `security.sh` + `validate_key_security` – warns only, never aborts startup.
7. `agents.sh` – ssh-agent synchronously (loads keys listed in
   `~/.config/ssh/machine.config` from the Keychain); gpg-agent in the background, so
   the first signing op in a brand-new shell can race it.
8. `prompt.sh` – starship, throttled security check (prints only on problems).
9. `activate_mise`, then `activate_direnv` – last, interactive only: their hooks fire
   on every `cd` (mise's ~60 ms), including `cd`s the modules above make while loading.

Not sourced at startup: `tmux.sh` (TPM, used by `dotfiles.sh`), `profile-startup.sh`
(zprof report). `~/tmux.sh` sources `utils.sh` + `functions.sh` for the tmux status
line, so they must work with only `SHELL_DIR` set.

## PATH

- Target order: mise → Nix → Homebrew → system. `core.sh` moves Homebrew's dirs to
  just ahead of the first system dir after `brew shellenv` prepends them.
- `add_to_path` moves an existing entry to the front (later calls win), so nested
  shells that inherit PATH keep the right order. `typeset -U` keeps first occurrences.

## Rules for sourced modules

- No `set -e`, `set -u`, or `exit`: a failure would kill the user's shell. Use
  `return` and degrade with a warning. (`dotfiles.sh` is the opposite: strict mode.)
- zsh, not bash: arrays are 1-based; split with `${(s:,:)var}`; no `readarray`.
- Keep startup free of forks: cache tool init output and prefer builtins.

## Startup caches (`$XDG_CACHE_HOME/dotfiles`, 0700/0600)

- `brew_shellenv.zsh`, `starship_init.zsh`: regenerated when the binary is newer.
- `~/.zcompdump`: rebuilt only when older than 20h.
- `security_check.stamp`: rerun on key/config change or after 24h.
- `clear-caches [completion|dotfiles|all]` resets them.
