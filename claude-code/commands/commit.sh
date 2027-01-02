#!/usr/bin/env bash
# /commit: write a commit message for the staged changes with Claude, then commit.
#
# In a terminal, your git editor opens with the generated message: save to commit,
# clear it to abort. Without a terminal (run by Claude Code), it commits directly. If
# the commit must be GPG-signed and the passphrase isn't cached, it stops before
# calling Claude instead of failing inside `git commit`.
#
# Usage: commit.sh     (`commit.sh ai`, the old spelling, still works)
set -euo pipefail

MAX_DIFF_LINES=1500
TRAILER=$'🤖 Generated with [Claude Code](https://claude.com/claude-code)\n\nCo-Authored-By: Claude <noreply@anthropic.com>'
# The system prompt for the message: edit commit-prompt.txt, next to this script.
# (Not a .md file: every .md in ~/.claude/commands becomes a slash command.)
PROMPT_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/commit-prompt.txt"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    red=$'\033[0;31m' green=$'\033[0;32m' cyan=$'\033[0;36m' reset=$'\033[0m'
else
    red='' green='' cyan='' reset=''
fi

info() { printf '%s%s%s\n' "$cyan" "$1" "$reset"; }

# die <problem> [detail lines...]
die() {
    printf '%s❌ %s%s\n' "$red" "$1" "$reset" >&2
    shift
    if (( $# )); then printf '%s\n' "$@" | sed 's/^./   &/' >&2; fi
    exit 1
}

interactive=false
[[ -t 0 && -t 1 ]] && interactive=true

check_staged() {
    git rev-parse --git-dir >/dev/null 2>&1 || die "Not a git repository"
    git diff --cached --quiet || return 0

    local details=("Stage what you want to commit first: git add <files>")
    local unstaged untracked
    unstaged=$(git diff --name-status)
    untracked=$(git ls-files --others --exclude-standard)
    [[ -n "$unstaged" ]] && details+=("" "Unstaged changes:" "$unstaged")
    [[ -n "$untracked" ]] && details+=("" "Untracked files:" "$untracked")
    die "No staged changes" "${details[@]}"
}

# Without a terminal, gpg can't ask for a passphrase, so a locked key makes
# `git commit` fail. Find out first with a test signature that can't prompt.
# Skipped in a terminal (gpg prompts as usual) and for non-GPG signing formats.
check_signing() {
    [[ "$(git config --bool --get commit.gpgsign || true)" == true ]] || return 0
    [[ "$(git config --get gpg.format || echo openpgp)" == openpgp ]] || return 0
    $interactive && return 0

    local program key
    program=$(git config --get gpg.program || echo gpg)
    # Like git: the signing key, or else the committer's email.
    key=$(git config --get user.signingkey || git config --get user.email || true)
    local args=(--batch --no-tty --pinentry-mode loopback --sign --output /dev/null)
    [[ -n "$key" ]] && args+=(--local-user "$key")

    if ! echo test | "$program" "${args[@]}" >/dev/null 2>&1; then
        die "The GPG key is locked, and there's no terminal to ask for the passphrase" \
            "Unlock it in a terminal, then run /commit again:" \
            "  echo test | gpg --sign ${key:+--local-user $key }--output /dev/null"
    fi
}

# What Claude sees: recent subjects, the complete file list, and the diff (capped).
build_context() {
    local diff total
    diff=$(git diff --cached)
    total=$(wc -l <<<"$diff" | tr -d ' ')

    echo "Recent commit subjects:"
    git log -10 --no-merges --pretty=format:'  %s' 2>/dev/null || true
    printf '\n\nFiles changed:\n'
    git diff --cached --stat
    printf '\nDiff:\n'
    head -n "$MAX_DIFF_LINES" <<<"$diff"
    if (( total > MAX_DIFF_LINES )); then
        printf '\n[Diff truncated: %s of %s lines shown. The file list above is complete.]\n' \
            "$MAX_DIFF_LINES" "$total"
    fi
}

# One short, tool-less turn: no MCP servers, no tools, no saved session.
generate_message() {
    local out
    out=$(build_context | claude -p \
        --model haiku \
        --tools "" \
        --strict-mcp-config \
        --no-session-persistence \
        --system-prompt "$(cat "$PROMPT_FILE")" \
        --output-format json \
        "Write the commit message for this staged change." 2>/dev/null) || return 1
    jq -r 'select(.is_error != true) | .result // empty' <<<"$out"
}

# Drop code fences and any trailer the model wrote anyway, and trim blank edges.
clean_message() {
    awk '
        /^[[:space:]]*```/ { next }
        /Generated with \[Claude Code\]/ { next }
        tolower($0) ~ /^co-authored-by:/ { next }
        { sub(/[[:space:]]+$/, ""); line[++n] = $0 }
        END {
            s = 1; while (s <= n && line[s] == "") s++
            e = n; while (e >= s && line[e] == "") e--
            for (i = s; i <= e; i++) print line[i]
        }'
}

case "${1:-}" in
    "" | ai) ;;
    *) die "Unknown argument: $1" "Usage: commit.sh" ;;
esac

check_staged
check_signing
[[ -r "$PROMPT_FILE" ]] || die "Missing the commit-message prompt: $PROMPT_FILE"

info "Staged:"
git diff --cached --name-status | sed 's/^/  /'
info "📝 Writing a commit message with Claude..."

message=$(generate_message | clean_message) || true
if [[ -z "$(head -n 1 <<<"$message" | tr -d '[:space:]')" ]]; then
    die "Claude returned no commit message" \
        "Check that \`claude -p\` works here, then run /commit again."
fi

msgfile=$(mktemp "${TMPDIR:-/tmp}/commit-msg.XXXXXX")
trap 'rm -f "$msgfile"' EXIT
printf '%s\n\n%s\n' "$message" "$TRAILER" >"$msgfile"

if $interactive; then
    # Your git editor opens with the message; an empty message aborts the commit.
    git commit --edit --file "$msgfile"
else
    printf '\n%s\n\n' "$(cat "$msgfile")"
    git commit --quiet --file "$msgfile"
fi
printf '%s✅ Committed:%s %s\n' "$green" "$reset" "$(git log -1 --pretty=format:'%h %s')"
