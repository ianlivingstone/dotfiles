# Neovim + Claude Code Config Cleanup Plan

**Status**: In progress: Phase 0 step 1 done (shims repaired 2027-01-02); Phase 1
done on branch `nvim-bug-fixes`, awaiting commit

**Changes from the plan during Phase 1:**
- The terminal `<Esc>` map was removed, not doubled. `<Esc><Esc>` would have delayed every
  single Esc by `timeoutlen` (1 s) before Claude Code saw it.
- Non-biome JS/TS saves also run ts_ls's `source.removeUnusedImports.ts`:
  `source.organizeImports.ts` only sorts, and the old save hook removed unused imports.
- The post-save diagnostics loclist was dropped (decision 5 default). `<leader>dl` moved
  to `<leader>xl`.

**Created**: 2027-01-02
**Completed**: (when finished)

---

## Purpose

Fix the bugs found in a review of `nvim/`, `claude-code/`, `.claude/settings.json`, and
`gopls/`, and remove config that Neovim 0.13 now does for us. Startup time (~24 ms) is
not a problem; correctness and dead weight are.

Goals:
- Saving a file formats and organizes imports *before* the write, every time
- No keymap that makes a built-in map wait for `timeoutlen`
- Every tool has one owner (Mason goes away)
- Each plugin file is short enough to read at a glance
- Claude Code denies block what they mean to, everywhere, and nothing else

Non-goals:
- Switching plugin manager (lazy.nvim stays) or colorscheme
- Redesigning keymaps beyond fixing clashes
- Changing the `/commit` contract (user stages, script commits and signs)

## Phases

Each phase is one PR. Phase 0 is mostly a local repair (no PR unless you do the
optional CI pin) and should go first. Phases 1–3 touch nvim and should land in order. Phase 4 can land any
time.

| Phase | What | Risk | Effort |
|---|---|---|---|
| 0 | Repair mise shims (point into another session's temp folder); optional version pinning | Low | 10 min |
| 1 | Nvim bugs: format-on-save, keymaps, LSP loading | Medium | 1–2 h |
| 2 | Tool ownership: remove Mason | Medium | 1 h |
| 3 | Nvim simplification: built-ins, boilerplate, options | Low | 1–2 h |
| 4 | Claude Code settings and `/commit` | Low | 1 h |

---

## Phase 0: mise shims and version drift

**What happened (corrected 2027-01-02).** The original review saw `unsupported
lockfile version 5; this mise supports up to version 4` and concluded Homebrew's mise
was too old. That was wrong. Tested directly:

| mise | Reads `mise.lock` + `config.toml`? |
|---|---|
| 2026.11.6 (old build left in the Nix store, no longer referenced) | **No**: the warnings above |
| 2026.12.18 (Linux pin, `nix/mise.nix`) | Yes |
| 2026.12.20 (Homebrew, macOS) | Yes |
| 2027.1.1 (latest) | Yes |

The stray 2026.11.6 emitted the warning. An earlier claim here, that
`mise install --locked` exits 0 on an unreadable lock, was also wrong: with 2026.11.6
it **exits 1**. So `install`, `update`, and CI's Ubuntu install test already fail
loudly if a lock is written in a format the pinned mise can't read. No status check
is needed.

**The real problem found on the way.** All 59 mise shims in `~/.local/share/mise/shims`
(node, go, npm, gopls, …) were rewritten at 09:49 on 2027-01-02 to point at
`/private/tmp/claude-501/s/711584303382/scratchpad/setup-e2e/bin/mise`, a symlink in
another Claude session's temporary scratchpad that links back to Homebrew's mise. It
works today; when that temp folder is cleared (reboot or cleanup), every shim breaks.
Something in that session's e2e setup ran `mise reshim` against your real `$HOME`.

**Steps.**
1. `mise reshim` (with the normal Homebrew mise on PATH), then
   `readlink ~/.local/share/mise/shims/node` points at `/opt/homebrew/bin/mise`.
2. Find the e2e setup that did it (the `setup-e2e` scratchpad has `aws-config`, `bin`,
   `docker`, `localdev`; likely a work repo's dev-environment script) and make it use
   its own `MISE_DATA_DIR`, so a test can't rewrite your shims again. That's outside
   this repo.
3. Optional: `nix store gc` to drop the old 2026.11.6 build so it can't be picked up
   again.
4. Optional, low priority: keep the three mise versions close. Pin `version:` on
   `jdx/mise-action` in `ci.yml` to `nix/mise.nix`'s version, and bump `nix/mise.nix`
   when Homebrew moves far ahead. CI's install test already catches a real
   incompatibility, so this is about fewer surprises, not safety.

**Done when.** The shims point at Homebrew's mise, and nothing under `/private/tmp`
shows up in `ls -la ~/.local/share/mise/shims`.

---

## Phase 1: Neovim bugs

### 1.1 Replace `autocmds.lua` formatting with conform.nvim

**Problem.** `config/autocmds.lua` runs async work from `BufWritePre`:
- Go: `code_action{apply=true}` is async and `format` runs 100 ms later in
  `defer_fn`. Both land *after* the write, so the buffer is left modified and the two
  can race.
- TS: `vim.lsp.buf.execute_command` (deprecated) is async, so imports are organized
  after the write.
- Biome: the comment says it organizes imports; `format()` doesn't.

**Steps.**
1. Add `stevearc/conform.nvim` in a new `plugins/formatting.lua` (add it to
   `plugins/init.lua`'s module list), `event = "BufWritePre"`, `cmd = "ConformInfo"`.
2. `formatters_by_ft`:
   - **Go: leave it to gopls (recommended).** Neither `goimports` nor `gofumpt` is
     installed, and gopls already has `gofumpt = true` and the `local` import-grouping
     setting, so separate binaries would be a second source of truth for the same
     rules. Don't list Go in `formatters_by_ft`; `lsp_format = "fallback"` formats
     through gopls. For imports, make `format_on_save` a function that, for `go`
     buffers, first runs `source.organizeImports` **synchronously**
     (`client:request_sync("textDocument/codeAction", …, 1000, bufnr)`, then
     `vim.lsp.util.apply_workspace_edit` on the result, about 15 lines), then returns
     the format options. One hook, in order, before the write.
     *Alternative:* add `go:golang.org/x/tools/cmd/goimports` and `go:mvdan.cc/gofumpt`
     to mise and use `{ "goimports", "gofumpt" }`, with `-local github.com/keycardlabs`
     in goimports' `prepend_args` to match gopls.
   - `typescript`, `typescriptreact`, `javascript`, `javascriptreact`, `json`:
     `{ "biome", "biome-organize-imports", "prettier" }`, running prettier only when
     biome didn't apply (decided: format + imports, no lint fixes; see Decisions). conform's
     biome formatters find the project root from `biome.json`, but it **still runs when
     there's no biome config**, so override it with `require_cwd = true`. Otherwise
     prettier-only projects get biome's default formatting.
     Note that `biome-check` runs `biome check --write`: it formats, organizes imports,
     *and* applies biome's safe lint fixes. If you want formatting and imports only,
     use `{ "biome", "biome-organize-imports" }` instead.
3. `format_on_save = { timeout_ms = 3000, lsp_format = "fallback" }` (or the function
   form above, for Go).
4. Point `<leader>f` at `require("conform").format({ async = true, lsp_format = "fallback" })`.
5. Delete both `BufWritePre` autocmds from `autocmds.lua`.
6. The `BufWritePost` loclist autocmd: keep or drop (taste). If kept, put it in an
   augroup. If `autocmds.lua` ends up empty, delete it and its `require` in `init.lua`.

**Verify.** In a Go file, add an unused import and misformat a line, `:w`. The file is
clean and `:set modified?` says `nomodified`. Repeat in a biome project and a
prettier-only project; `:ConformInfo` shows the formatter it picked.

### 1.2 Fix keymap clashes

**Problem.**
- Buffer-local `gr` → references (`lsp.lua:174`) shadows the built-in `grn`, `gra`,
  `grr`, `gri`, `grt`, `grx`, so every `gr` waits `timeoutlen`.
- `<leader>d` waits because `<leader>dl` exists.
- Terminal `<Esc>` → normal mode (`keymaps.lua:17`) takes Esc away from Claude Code
  running inside `claude-code.nvim`, where Esc interrupts.

**Steps.**
1. Delete the `gr` map. Use the built-in `grr` for references.
2. Keep `<leader>d` for the diagnostic float and move the loclist map off the
   `<leader>d` prefix (e.g. `<leader>xl`), or drop `<leader>dl` entirely.
3. Change the terminal escape to `<Esc><Esc>` (or `<C-\><C-n>` only). Esc reaches the
   program; a double Esc leaves terminal mode.

**Verify.** `:verbose nmap gr` lists only built-ins. In a Claude Code terminal, Esc
interrupts Claude.

### 1.3 LSP doesn't start in `.tsx`/`.jsx`

**Problem.** `lsp.lua:17` lazy-loads lspconfig on `ft = { typescript, javascript, ... }`,
missing `typescriptreact` and `javascriptreact`. Opening a `.tsx` first gives no LSP.

**Steps.** Remove `ft` and set `lazy = false`. lspconfig is now just `lsp/*.lua` data
files; `vim.lsp.enable` attaches by filetype on its own.

**Verify.** `nvim some.tsx` in a fresh instance; `:checkhealth vim.lsp` shows ts_ls
attached.

### 1.3b Deprecated diagnostic-jump option

**Problem.** The `[d`/`]d` maps call `vim.diagnostic.jump({ count = ±1, float = true })`.
In 0.13 `float` is deprecated (`deprecated.txt`: use `on_jump`), and
`:checkhealth vim.deprecated` reports it.

**Steps.** Delete both maps (the built-in `[d`/`]d` do the jump) and set once:
```lua
vim.diagnostic.config({
  jump = {
    on_jump = function(_, bufnr)
      vim.diagnostic.open_float({ bufnr = bufnr, scope = "cursor", focus = false })
    end,
  },
})
```

**Verify.** `:checkhealth vim.deprecated` has no diagnostic entries.

### 1.4 Delete LSP overrides that do nothing

**Problem.** lspconfig's `ts_ls` and `biome` define `root_dir`, which takes precedence
over our `root_markers`. `single_file_support` is a key from the old lspconfig framework
and is ignored. The biome `on_attach` forcing formatting capabilities is unnecessary
(and moot once conform formats).

**Steps.** In `lsp.lua`, remove `root_markers` from `ts_ls` and `biome`, remove
`single_file_support` and the biome `on_attach`. If the biome block is then empty,
drop its `vim.lsp.config("biome", …)` call; keep `"biome"` in `vim.lsp.enable` (lint
diagnostics).

### 1.5 Reconcile gopls settings

**Problem.** `gopls/settings.json` (stowed to `~/.config/gopls/`) and the gopls block in
`lsp.lua` disagree: `local` (`""` vs `github.com/keycardlabs`), `gc_details`, `shadow`,
`fieldalignment`, `allExperiments`.

**Confirmed: gopls never reads this file.** In the gopls v0.22.0 source, the only uses
of `os.UserConfigDir()` are the telemetry prompt (`internal/server/prompt.go`) and
vulncheck state (`internal/server/vulncheck_prompt.go`), both written by gopls itself.
On macOS that directory is `~/Library/Application Support/gopls`, not `~/.config/gopls`.
Settings come only from the editor, so today nvim isn't using `local =
github.com/keycardlabs`, and Keycard imports aren't grouped separately.

**Steps.**
1. Decide which of the `settings.json` values you actually want (at least
   `["local"] = "github.com/keycardlabs"`, the org's import grouping, not personal data;
   maybe `shadow`). Move them into the gopls block in `lsp.lua`. `fieldalignment` still
   exists but is off by default because it's noisy (struct field order for padding);
   only move it if you want those hints. Leave out `allExperiments`: gopls accepts it
   but treats it as a no-op (`settings.go`, golang/go#65548).
2. Retire the package: `./dotfiles.sh uninstall` (or `stow -D gopls`) **before**
   removing the `gopls:` line from `packages.config` and deleting `gopls/`. Then
   `./dotfiles.sh install` to re-link everything else.

**Verify.** In a Keycard Go repo, add a `github.com/keycardlabs/...` import and save:
it lands in its own group after third-party imports.

---

## Phase 2: Tool ownership — remove Mason

**Problem.** Mason installs `biome` (also owned by mise), `typescript-language-server`,
and `lua-language-server`. Mason is a second package manager that
`nix/checks/owner-overlap.sh` can't see, and its `bin` is prepended to PATH inside nvim,
so nvim's biome can differ from the shell's.

**Steps.**
1. mise (`mise/.config/mise/config.toml`): add `"npm:typescript-language-server" = "6"`
   (6.1.0 is current on npm). Then `cd ~ && mise lock --global` and commit the lock.
   lspconfig's `ts_ls` still prefers a project's own `node_modules/.bin` copy when
   there is one.
2. Nix (`nix/packages.nix`): add `lua-language-server` (3.19.4 in the pinned
   nixpkgs). Because this touches `nix/`, `just install-affected` will say the PR
   needs the fresh-install test. Check the package builds on aarch64-linux before
   waiting on CI.
3. `lsp.lua`: remove the `mason` / `mason-lspconfig` dependencies and setup calls.
4. Remove `~/.local/share/nvim/mason` after confirming each server resolves from PATH
   (`which typescript-language-server biome lua-language-server tsp-server gopls`).
5. Run `nix/checks/owner-overlap.sh`.
6. Update the ownership table in CLAUDE.md if it needs an "editor language servers"
   line (npm-based → mise, anything else → Nix).

**Verify.** `just check`; open a `.ts`, `.go`, `.lua`, `.tsp` file and
`:checkhealth vim.lsp` shows each server running from a mise or Nix path.

---

## Phase 3: Neovim simplification

### 3.1 Use what 0.13 provides

| Remove | Because |
|---|---|
| `numToStr/Comment.nvim` | `gc`/`gcc` built in since 0.10 |
| LSP maps for `K`, rename, code action, implementation | Built in (`K`, `grn`, `gra`, `gri`; insert-mode `<C-s>` for signature help). Keep `gd`, `gD`, `<leader>f`, `<leader>d`, and `<C-k>` only if you use them. (`[d`/`]d` are handled in 1.3b.) |

If you're used to `<leader>rn` / `<leader>ca`, keep those two — muscle memory is a fine
reason. Just don't also shadow `gr`.

### 3.2 Completion — decision needed

`cmp-path` and `cmp-cmdline` are installed but never configured; LuaSnip has no
snippets (only LSP expansion, which `vim.snippet` handles).

- **Recommended: switch to `saghen/blink.cmp`.** One plugin replaces nvim-cmp,
  cmp-nvim-lsp, cmp-buffer, cmp-path, cmp-cmdline, LuaSnip, and cmp_luasnip. Use
  `blink.cmp`'s `get_lsp_capabilities()` in the `vim.lsp.config("*", …)` call.
  Pin a release tag (`version = "1.*"`) so its prebuilt fuzzy-matcher library
  downloads; lazy-lock.json pins it. That library is a plugin artifact in nvim's data
  dir, not a tool on PATH, in the same category as compiled treesitter parsers, so it
  doesn't need a Nix/mise owner (see Close-out). Building it yourself would need
  nightly Rust, which mise's pinned stable toolchain can't provide. To avoid the
  download, set `fuzzy = { implementation = "lua" }`.
- Minimal alternative: keep nvim-cmp, remove `cmp-cmdline`, `LuaSnip`, `cmp_luasnip`,
  use `vim.snippet.expand`, add `{ name = "path" }` to sources.

Either way, if autopairs stays, nothing extra is needed for blink; for nvim-cmp add the
autopairs `confirm_done` hook.

### 3.3 Cut the boilerplate

Every plugin file repeats `local lazy_available = pcall(require, "lazy")` and wraps
`require` in `pcall` + `vim.notify`. `plugins/init.lua` already guards lazy, and lazy
already reports plugin load errors.

**Steps.**
1. Each `plugins/*.lua` returns the spec list directly (`return { … }`), no `M` table.
2. Replace `config = function() pcall(require…) setup({…}) end` with `opts = { … }`.
3. Simplest of all: replace the module list in `plugins/init.lua` with
   `require("lazy").setup({ spec = { { import = "plugins" } }, … })`, and move the
   lazy setup call into `config/lazy.lua`. Then `plugins/init.lua` goes away.
4. Colorscheme fallback: keep `colorscheme default` only in the no-lazy path.

### 3.4 lazy.nvim options

- `rocks.enabled = false` (nothing uses luarocks; enabling it makes lazy try to set up
  hererocks). Then `luarocks` has no user left, but Nix still installs it
  (`nix/packages.nix`), and `dotfiles.sh` (line ~176) and `shell/functions.sh`
  (line ~104) list it as a required tool. Remove it from all three **in the same PR**:
  `check_dependencies` in `dotfiles.sh` exits 1 if a listed tool is missing, so dropping
  it from Nix alone would break `install`. (Checked: nothing uses it today. The
  `lazy-rocks` dir has never been created, and the only rockspec with a real dependency
  is plenary's `luassert`, which is for plenary's own tests.)
- Check whether anything still needs `cmake` (in `packages.nix` and the same
  `dotfiles.sh` list); `telescope-fzf-native` builds with `make`, not cmake.
- `plugins/treesitter.lua` says "Requires the tree-sitter CLI (`brew install
  tree-sitter`)". Nix owns `tree-sitter` now (`nix/packages.nix`), so fix the comment.
- Drop `cache.enabled = true` and `reset_packpath = true` (defaults).
- Decide on `matchparen` in `disabled_plugins`. It's the "highlight matching bracket"
  plugin; remove it from the list unless you turned it off on purpose.
- `lazy-bootstrap.lua`: `vim.loop` → `vim.uv`, and check `vim.v.shell_error` after the
  clone so a failed clone says so instead of failing on `require("lazy")`.

### 3.5 Options (`config/options.lua`)

- `updatetime = 250` (50 fires CursorHold constantly).
- `undofile = true` (swap files are off; currently undo history dies with the buffer).
- `hlsearch`: either turn it on and keep the `<Esc>` → `:nohlsearch` map, or keep it off
  and delete the map.
- Set `vim.g.maplocalleader` alongside `mapleader`.
- Optional: `splitright`, `splitbelow`, `clipboard = "unnamedplus"`.
- Keymaps: use `<cmd>w<cr>` instead of `:w<CR>`.

### 3.6 Plugins

- **Claude Code in nvim — decision needed.** Today: `greggh/claude-code.nvim`, loaded
  at startup with no trigger.
  - Minimum: add `cmd = { "ClaudeCode" }` and a `keys` entry.
  - Recommended: switch to `coder/claudecode.nvim`, which speaks Claude Code's `/ide`
    protocol (selection as context, diffs proposed in nvim buffers). Its terminal has
    the same Esc concern as 1.2, so recheck that fix after switching.
- **lua_ls**: replace `workspace.library = nvim_get_runtime_file("", true)` with
  `folke/lazydev.nvim` (`ft = "lua"`), which only loads the libraries you `require`.
- **gitsigns**: add `on_attach` maps — `]h`/`[h` next/prev hunk, `<leader>hs` stage,
  `<leader>hr` reset, `<leader>hb` blame line.
- **telescope**: add `telescope-fzf-native.nvim` (`build = "make"`) for faster
  sorting, and `<leader>fr` → `Telescope resume`.

### 3.7 Apply `lazy-lock.json` from `install` and `update`

**Problem.** `nvim/lazy-lock.json` pins every plugin to a commit, and lazy.nvim writes
it through the Stow symlink, so changes show up in git. But only `dotfiles upgrade` runs
lazy.nvim (`Lazy! update`, which moves to the newest commits and rewrites the lock).
`install` and `update` never touch plugins:
- On a fresh machine, plugins install on the first interactive `nvim` launch (at the
  locked commits: lazy's startup install passes `lockfile = true`). So install doesn't
  finish the job, and CI never launches nvim.
- After you pull a lock changed on another machine, plugins already installed stay at
  their old commits until you run `:Lazy restore` by hand.

**Steps.**
1. In `dotfiles.sh`, have `install` and `update` run
   `nvim --headless "+Lazy! restore" +qa` (restore = check out exactly what the lock
   says, installing missing plugins), next to `mise install --locked`.
2. Then `nvim --headless "+TSUpdate" +qa`, so treesitter parsers match the pinned
   nvim-treesitter. Its spec comment says you must do this after bumping it.
3. This runs in the fresh-install test, which means CI now catches a plugin that fails
   to install or a config that errors at startup. Make the step fail on errors (check
   nvim's exit code, or grep for `Error` in the output), following how the `mise` step
   handles it.
4. Remove the `commit = "4916d65…"` pin from the nvim-treesitter spec, and add
   `pin = true` if you still want `Lazy! update` to skip it. The lock already records
   the commit, so the spec pin is a second source of truth. (Keep `branch = "main"`.)

**Verify.** On a machine with plugins installed, hand-edit one commit in
`lazy-lock.json`, run `dotfiles update`, and `:Lazy` shows the plugin at that commit.

**Verify (whole phase).** `nvim --headless "+Lazy! restore" +qa` exits clean (not
`sync`, which also updates and rewrites the lock);
`:checkhealth lazy` and `:checkhealth vim.lsp` have no errors; `nvim --startuptime`
is still ~25 ms or better; `lazy-lock.json` diff only removes/adds what you expected.

---

## Phase 4: Claude Code

### 4.1 Fix the force-push deny

**Problem.** `Bash(git push*-f*)` in `.claude/settings.json` matches any push whose
text contains `-f`: `git push origin fix-foo`, `git push --follow-tags`.

**Steps.** Replace both force-push entries with:
```
"Bash(git push --force*)",
"Bash(git push * --force*)",
"Bash(git push -f *)",
"Bash(git push * -f)",
"Bash(git push * -f *)",
"Bash(git push * +*)"
```
`--force*` also blocks `--force-with-lease`. That's probably what you want from an
agent, but it's a choice. Treat these denies as a speed bump (`rm -r -f` and
`git -c … push --force` still get through), not a guarantee.

**Verify.** Ask Claude to run `git push --dry-run origin some-fix-branch` (allowed) and
`git push --dry-run --force origin x` (denied).

### 4.2 Make the safety denies global

**Problem.** `rm -rf`, `sudo`, force push, `chmod 777`, `eval`, plain-HTTP
`curl`/`wget` are denied only in this repo.

**Steps.** Move them from `.claude/settings.json` to `claude-code/settings.json`
(stowed to `~/.claude/settings.json`). Leave repo-specific allows where they are.

### 4.3 Slim `/commit`

**Steps.**
1. Add `allowed-tools: Bash(~/.claude/commands/commit.sh:*)` to `commit.md`'s
   frontmatter so it never prompts.
2. Cut `commit.md` to the rule and the command. The "for reference only" guidelines
   live in `commit.sh`'s prompt already. Optionally make the body a single
   `` !`~/.claude/commands/commit.sh ai` `` line so the script runs when the command
   expands. The `allowed-tools` entry from step 1 is required for `!` to run at all.
   The model then only sees the output; it doesn't choose what to run.
3. If you use the `!` form, also add `disable-model-invocation: true`. Otherwise
   Claude could invoke `/commit` on its own initiative, and the commit would run as
   soon as the command expanded, with no review step.

### 4.4 Fix `commit.sh`

1. **Interactive GPG**: `ai_commit` calls `check_gpg_status`, which fails on a locked
   key even in a terminal where pinentry could prompt. Only fail when not interactive
   (same rule `create_commit` already uses).
2. **Truncated diff**: `head -100` means big commits get messages from part of the
   diff. Send context on stdin (`printf … | claude -p "$prompt"`) with a larger cap
   (e.g. 800 lines) and always include the full `--stat`.
3. **Speed**: `claude -p --model haiku`.
4. **Dead code**: delete `main`, `display_commit_context`, `get_commit_context`, the
   "legacy" wrappers, and the `generate-filename` / `recent-commits` / `staged-*` /
   `gpg-status` / `validate` subcommands. A repo-wide grep finds no callers; the
   `gpg-status` in `shell/security.sh` is its own shell function. Keep `ai` and
   `commit`.
5. **Hidden failures**: split `local x=$(…)` into `local x; x=$(…)` (SC2155).
6. `shellcheck claude-code/commands/commit.sh` is clean.

**Verify.** Stage a change and run `/commit` in Claude Code (auto-commits, signed), and
`~/.claude/commands/commit.sh ai` in a terminal with the GPG key locked (prompts instead
of exiting).

### 4.5 Optional

- A TypeScript LSP plugin for Claude Code alongside gopls and rust-analyzer, if one is
  in `claude-plugins-official` (`/plugin` to browse).

---

## Decisions

Made 2027-01-02:

1. Completion: **blink.cmp** with the prebuilt matcher (3.2)
2. Claude in nvim: **switch to `coder/claudecode.nvim`** (3.6)
3. Go formatting: **gopls only**, with a synchronous organize-imports step in the save hook (1.1)
4. JS/TS on save in biome projects: **format + organize imports only**
   (`{ "biome", "biome-organize-imports" }`, both with `require_cwd = true`), not
   `biome-check` (1.1)

Still open (smaller; defaults used if not decided):

5. Keep the post-save diagnostics loclist? Default: drop it (1.1)
6. `hlsearch` on or off? Default: keep it off, delete the `<Esc>` map (3.5)
7. Block `--force-with-lease` too? Default: yes, block every force push (4.1)
8. Re-enable `matchparen`? Default: yes (3.4)
9. Which `gopls/settings.json` extras move to `lsp.lua`? Default: `local` and
    `shadow` only (1.5)

## Close-out

When every phase has landed, delete this file (as with the Nix migration plan) and
carry the lasting rules into CLAUDE.md:

- **A new row in the ownership table:** "Neovim plugins and what they build (treesitter
  parsers, fzf-native, blink's fuzzy library) → lazy.nvim, pinned by
  `nvim/lazy-lock.json`; they live in nvim's data dir, never on PATH." Today the table
  doesn't mention lazy.nvim at all, which is how Mason crept in as a fifth owner.
- **An addition to the tie-breaker:** "Editor tooling follows the same rule: a language
  server or formatter installed by npm/go goes to mise, any other to Nix. No Mason."
- **A note under mise** (only if you did Phase 0 step 4): "`nix/mise.nix` is the
  reference mise version; CI's `mise-action` pins the same one."
