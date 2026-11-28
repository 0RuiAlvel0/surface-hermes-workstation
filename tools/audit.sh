#!/usr/bin/env bash
# tools/audit.sh — refuse to publish a repo that identifies its author or machine.
#
# Scans the tracked working tree AND the git history, because they are different
# problems: a file cleaned in a later commit still sits in the earlier one.
#
# Two layers, deliberately separated:
#
#   1. STRUCTURAL rules, shipped with the repo. They name no one: home paths,
#      tailnet suffixes, CGNAT ranges, MACs, token shapes, key material.
#   2. A local wordlist, `.forbidden-words`, which is git-ignored and holds the
#      things that are specific to you: account name, real name, email, device
#      part numbers. This script must never embed those strings — otherwise the
#      audit publishes what it is meant to catch.
#
#   tools/audit.sh        human-readable report
#   tools/audit.sh -q     failures only
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

quiet=0; [ "${1:-}" = "-q" ] && quiet=1
fail=0

# name|regex|why
STRUCTURAL=(
  "home-path|/home/[a-z][a-z0-9._-]+/|absolute per-user path (use %h in units, \$HOME in scripts)"
  "macos-path|/Users/[A-Za-z0-9._-]+/|absolute per-user path"
  "tailnet|\\.ts\\.net|Tailscale tailnet name"
  "cgnat|\\b100\\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\\.[0-9]+\\.[0-9]+\\b|Tailscale 100.64/10 address"
  "tailscale-v6|fd7a:115c:a1e0:[0-9a-f]{4,}|Tailscale node IPv6 address"
  "mac|([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}|hardware MAC address"
  "openai-key|sk-[A-Za-z0-9]{20,}|API key"
  "github-token|gh[pousr]_[A-Za-z0-9]{20,}|GitHub token"
  "github-pat|github_pat_[A-Za-z0-9_]{20,}|GitHub fine-grained token"
  "slack-token|xox[baprs]-[A-Za-z0-9-]{10,}|Slack token"
  "aws-key|AKIA[0-9A-Z]{16}|AWS access key"
  "private-key|BEGIN [A-Z ]*PRIVATE KEY|private key material"
  "long-hex|[0-9a-fA-F]{32,}|hash or id that is usually a credential"
  "rclone-blob|RCLONE_ENCRYPT_V0:[A-Za-z0-9+/=]{40,}|an encrypted rclone config (ship *.example instead)"
)

WORDS_FILE=".forbidden-words"
[ -f "$WORDS_FILE" ] || echo "  note  no $WORDS_FILE — your name/email/device ids are NOT being checked" >&2

check_rules() { # check_rules <label> <text>
  local label="$1" text="$2" hits name rx why
  for rule in "${STRUCTURAL[@]}"; do
    IFS='|' read -r name rx why <<<"$rule"
    hits=$(printf '%s\n' "$text" | grep -nEi -- "$rx" 2>/dev/null | head -4)
    if [ -n "$hits" ]; then
      fail=1
      printf '  FAIL  [%s] %s — %s\n' "$label" "$name" "$why"
      printf '%s\n' "$hits" | sed 's/^/          /' | cut -c1-160
    fi
  done
  if [ -f "$WORDS_FILE" ]; then
    while IFS= read -r w; do
      case "$w" in ''|'#'*) continue ;; esac
      hits=$(printf '%s\n' "$text" | grep -niF -- "$w" 2>/dev/null | head -4)
      if [ -n "$hits" ]; then
        fail=1
        printf '  FAIL  [%s] wordlist — "%s" appears in the repo\n' "$label" "${w:0:1}…$([ ${#w} -gt 2 ] && echo '('${#w}' chars)')"
        printf '%s\n' "$hits" | sed 's/^/          /' | cut -c1-160
      fi
    done < "$WORDS_FILE"
  fi
}

echo "audit: $(git rev-parse --show-toplevel 2>/dev/null || pwd)"

if git rev-parse --git-dir >/dev/null 2>&1; then
  check_rules tree "$(git grep -hIE '.' -- . 2>/dev/null)"
  # strip the `commit <sha>` header: a 40-hex hash is not a credential
  check_rules history "$(git log -p --all 2>/dev/null | grep -vE '^commit [0-9a-f]{40}$')"

  bad=$(git log --format='%an <%ae>%n%cn <%ce>' 2>/dev/null | sort -u \
        | grep -vE '<[A-Za-z0-9._-]+@(localhost|example\.invalid)>$')
  if [ -n "$bad" ]; then
    fail=1
    printf '  FAIL  [meta] commit identity is not neutral:\n'
    printf '%s\n' "$bad" | sed 's/^/          /'
    echo '          fix: git config --local user.name/-.email, then rebuild history'
  elif [ $quiet -eq 0 ]; then
    printf '  .. meta: commit identities are neutral\n'
  fi
else
  check_rules files "$(find . -type f -not -path './.git/*' -not -name machine.md -not -name "$WORDS_FILE" -exec cat {} + 2>/dev/null)"
fi

[ $quiet -eq 0 ] && printf '  .. %d structural rules + %s wordlist entries\n' \
  "${#STRUCTURAL[@]}" "$([ -f "$WORDS_FILE" ] && grep -cvE '^$|^#' "$WORDS_FILE" || echo 0)"

echo
if [ $fail -eq 0 ]; then
  echo "audit: CLEAN"
  echo "       Mechanical scan of tree and history. This proves those rule classes are"
  echo "       absent; it cannot prove the absence of every conceivable secret."
  exit 0
fi
echo "audit: FAILED — do not publish until the items above are fixed."
exit 1
