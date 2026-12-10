#!/usr/bin/env bash
#
# Pre-push leak scan — the client-side replacement for the secret-scan GitHub
# Action. Runs two passes, because they catch different things:
#
#   1. gitleaks  — entropy + rule-based secret detection (keys, tokens, PEM
#                  blocks). Same engine the Action used, so findings match.
#   2. patterns  — hard-blocked content gitleaks does NOT look for: real email
#                  addresses, absolute home paths, private-notes references,
#                  internal ticket/procedure IDs, and wiki-style links.
#
# Pass 2 is the one worth having. It used to be a "human pass by eye" in the
# checklist, which means it was skipped whenever someone was in a hurry — and
# it covers the leak class that has actually happened here, where a real name
# or an internal ID rides along in a doc rather than a credential in code.
#
# Usage:
#   scripts/secret-scan.sh --staged   # staged content only  (pre-commit gate)
#   scripts/secret-scan.sh            # committed history    (pre-push gate)
#
# Both hooks are installed by scripts/install-hooks.sh. --staged is the more
# important gate: a secret that reaches a commit is not fixed by deleting the
# line, it has to be rotated, so catching it before the commit is the point.
#
# Exit: 0 clean · 1 findings · 2 setup problem (tool missing, not a repo).
#
# Install as a git hook: scripts/install-hooks.sh

set -uo pipefail

MODE="history"
case "${1:-}" in
  --staged)  MODE="staged" ;;
  --history) MODE="history" ;;
  --help|-h) sed -n '2,29p' "$0" | sed 's|^# \{0,1\}||'; exit 0 ;;
  "")        ;;
  *)         echo "secret-scan: unknown option '$1' (try --help)" >&2; exit 2 ;;
esac

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "secret-scan: not a git repository" >&2; exit 2
}
cd "$REPO_ROOT" || exit 2

RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; OFF=$'\033[0m'
FAILED=0

# ---------------------------------------------------------------- pass 1: gitleaks

if ! command -v gitleaks >/dev/null 2>&1; then
  # A missing scanner must never read as "clean" — that is the exact failure
  # mode (a check that never ran looking like a check that passed) this script
  # exists to replace.
  echo "${RED}secret-scan: gitleaks is not installed${OFF}" >&2
  echo "  install it with:  brew install gitleaks" >&2
  echo "  refusing to report clean without it." >&2
  exit 2
fi

echo "── pass 1: gitleaks ($(gitleaks version 2>/dev/null))"

# ALWAYS `gitleaks git`, NEVER `gitleaks dir`. Two reasons, both measured:
#
#   1. `dir` walks the FILESYSTEM and does not respect .gitignore, so it flags a
#      gitignored `.env` / `*.key` that can never be committed. Since the
#      standard .gitignore here ignores exactly those files, the first project
#      with a real local `.env` would have every push blocked forever, and the
#      only visible escape is `git push --no-verify` -- which disables the whole
#      control. A fail-closed check that fires on something unfixable becomes a
#      disabled check.
#   2. `dir` IGNORES extra path arguments: given a list of tracked files it
#      scans the whole directory anyway and still exits 1. So "just pass it the
#      tracked files" looks scoped and silently is not -- the same
#      false-confidence trap as a check that never ran.
#
# `git` mode reads git objects, so gitignored files are invisible to it by
# construction, and its scope matches pass 2's git-derived file list.
case "$MODE" in
  staged)  gitleaks git --staged --redact --no-banner --exit-code 1 . ;;
  *)       gitleaks git --redact --no-banner --exit-code 1 . ;;
esac
GL=$?
if [ "$GL" -eq 0 ]; then
  echo "${GREEN}   no secrets found${OFF}"
else
  echo "${RED}   gitleaks reported findings (exit $GL)${OFF}"
  FAILED=1
fi

# ---------------------------------------------------------------- pass 2: patterns

echo "── pass 2: hard-blocked content"

# Set to 1 only when pass 2 reaches its end. The verdict refuses to report
# clean without it, so a crash mid-pass fails loudly instead of passing
# silently. Learned the hard way: see the mapfile note below.
PASS2_DONE=0

# Scan what git will actually record, never the working tree. Staged mode reads
# the INDEX (what the commit will contain); history mode reads HEAD (what the
# push sends). Until 1.10 this pass grepped the files on disk, so `git add` a
# secret, delete it from the working copy, and the commit passed with the
# secret in it: the validator looked at different bytes than the ones shipped.
# Both modes now extract the exact blobs into a private temp dir and grep there.
#
# NOT `mapfile` — macOS ships bash 3.2 as /bin/bash and `mapfile` arrived in
# bash 4. Using it made this pass die with "command not found" while the script
# still printed "clean" and exited 0: a scan that never ran, reporting success.
# That is precisely the failure this file was written to eliminate, so the read
# loops below are deliberate and must stay bash-3.2 compatible.
SNAP="$(mktemp -d "${TMPDIR:-/tmp}/secret-scan.XXXXXX")" || {
  echo "${RED}secret-scan: cannot create a temp dir — NOT clean${OFF}" >&2; exit 2
}
trap 'rm -rf "$SNAP"' EXIT

FILES=()
if [ "$MODE" = "staged" ]; then
  while IFS= read -r -d '' f; do [ -n "$f" ] && FILES+=("$f"); done \
    < <(git diff --cached --name-only -z --diff-filter=ACM)
  if [ "${#FILES[@]}" -gt 0 ]; then
    git diff --cached --name-only -z --diff-filter=ACM \
      | git checkout-index --prefix="$SNAP/" -z --stdin || {
        echo "${RED}secret-scan: could not read the staged content — NOT clean${OFF}" >&2; exit 2
      }
  fi
elif git rev-parse -q --verify HEAD >/dev/null; then
  while IFS= read -r -d '' f; do [ -n "$f" ] && FILES+=("$f"); done \
    < <(git ls-tree -r -z --name-only HEAD)
  git archive --format=tar HEAD | tar -xf - -C "$SNAP" || {
    echo "${RED}secret-scan: could not read HEAD's content — NOT clean${OFF}" >&2; exit 2
  }
fi
cd "$SNAP" || exit 2

if [ "${#FILES[@]}" -eq 0 ]; then
  echo "   no files to scan"
else
  # Deliberately NOT one mega-regex: a labelled hit tells you which rule fired,
  # and a single alternation makes every finding read the same.
  #
  # Each entry is "label|regex". Keep them anchored on shape, not on any real
  # value — this file must never contain the thing it is looking for.
  #
  # The wiki-link rule wants a name right after `[[`, no third `[` before it,
  # and no `=`, bracket, quote, paren or brace inside. The bare
  # `\[\[[^]]+\]\]` it replaced fired on ordinary code: bash tests
  # (`[[ -f x ]]`), POSIX classes (`[[:space:]]`), nested arrays and calls
  # (`[['a', b]]`, `[[[1]]]`, `[[make()]]`) and Tailwind variants
  # (`has-[[data-x=y]]`). TOML array-of-tables (`[[package]]`) has the same
  # shape as a wiki link, so .toml, .toml.example and .lock files are skipped
  # for that rule below; a doc that quotes one takes the allow marker.
  RULES=(
    "absolute home path|/Users/[a-z]"
    "private-notes path|personal-brain|business-brain"
    "agent config path|~/\.claude"
    "internal procedure ID|\b(SOP|PSOP)-[0-9]{2,}"
    "internal ticket ID|\b[A-Z]{2,5}-[0-9]{2,}\b"
    "wiki-style link|(^|[^[])\[\[[A-Za-z0-9_][^]=[(){}\"'\`]*\]\]"
    "real email address|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"
  )

  for rule in "${RULES[@]}"; do
    label="${rule%%|*}"
    pattern="${rule#*|}"

    # -H: always print the file name. With a single file grep omits it, and the
    # self-exclusion below (and every finding's location) depends on it.
    #
    # A line that must legitimately contain one of these shapes (a public,
    # documented default the product depends on, say) carries
    # `secret-scan:allow <rule label>: <reason>` on that same line, e.g.
    # `secret-scan:allow agent config path: Claude Code's documented log folder`.
    # It exempts that one rule only, and the reason must be at least three words:
    # a bare or one-word marker doesn't match, and the exemption shows in every diff.
    hits="$(grep -HnEI --color=never "$pattern" -- "${FILES[@]}" 2>/dev/null \
      | grep -vE "secret-scan:allow ${label}: [^[:space:]]+ [^[:space:]]+ [^[:space:]]+" \
      | grep -vE '^scripts/secret-scan\.sh:' || true)"

    # No placeholder exemption. Until 1.12 a template word on the line
    # (`placeholder`, `REPLACE_ME`) excused it, first the whole line and then
    # the word blanked out and the rule re-tested. Every version was a bypass:
    # `placeholder@realcorp.com` → `@realcorp.com`, `[[REPLACE notes]]` →
    # `[[  notes]]`. A template line that must keep a hard-blocked shape takes
    # the explicit marker above, which names its rule and its reason.

    case "$label" in
      "wiki-style link")
        hits="$(printf '%s\n' "$hits" | grep -vE '^[^:]+\.(toml|lock|toml\.example):' || true)" ;;
      "real email address")
        # Drop a line only when EVERY address on it is synthetic: a reserved
        # domain (example.com/.org/.net, or the .example / .test / .invalid /
        # .localhost TLDs, which can never be anyone's real mailbox) or a git
        # SSH remote (git@github.com). One real address beside a synthetic one
        # still fails. Until 2026-12 a single @example.com anywhere on a line
        # hid every finding on it, for every rule. The domain decides, never
        # the local part: 1.9-1.11 also passed any address containing
        # "example", which let `example@realcorp.com` or a real domain like
        # `example-corp.com` through. A fixture shaped like a real provider ID
        # (`c_0000example0000@<provider domain>`) takes the allow marker.
        hits="$(printf '%s\n' "$hits" | awk '
          { s = $0; real = 0
            while (match(s, /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z][A-Za-z]+/)) {
              e = tolower(substr(s, RSTART, RLENGTH))
              if (e !~ /@([a-z0-9-]+\.)*(example\.(com|org|net)|example|test|invalid|localhost)$/ \
                  && e !~ /^git@(github\.com|gitlab\.com|bitbucket\.org)$/) real = 1
              s = substr(s, RSTART + RLENGTH)
            }
            if (real) print }')" ;;
    esac

    if [ -n "$hits" ]; then
      # Known-benign shapes that match the ticket-ID rule: UTF-8, SHA-256, MV3
      # style version strings, ISO dates in a table. Reported, not suppressed —
      # the rule cannot tell them apart, and a human glance is cheap.
      if [ "$label" = "internal ticket ID" ]; then
        echo "${YELLOW}   ? $label (read in context — UTF-8 / SHA-256 also match)${OFF}"
      else
        echo "${RED}   ✗ $label${OFF}"
        FAILED=1
      fi
      echo "$hits" | sed 's/^/       /'
    fi
  done
fi
PASS2_DONE=1

# ---------------------------------------------------------------- verdict

echo
if [ "$PASS2_DONE" -ne 1 ]; then
  echo "${RED}secret-scan: pass 2 did not finish — NOT clean${OFF}" >&2
  echo "  Something above failed before the pattern scan completed." >&2
  echo "  A scan that did not run is not a scan that passed. Fix it, then re-run." >&2
  exit 2
fi

if [ "$FAILED" -eq 0 ]; then
  echo "${GREEN}secret-scan: clean${OFF}"
  exit 0
fi

cat >&2 <<'ADVICE'
secret-scan: FINDINGS — push refused.

Fix, don't bypass. Sanitize to synthetic values (user@example.com, fictional
names, generic IDs), or inline the substance and drop the internal reference.

A real secret that has already been committed is not fixed by deleting the
line: rotate the credential, because the value is in git history.

Genuine false positive? Mark that one line: `gitleaks:allow` for pass 1, or
`secret-scan:allow <rule label>: <reason>` for pass 2. Or tighten the rule in this script.
Never widen it to a blanket skip.
ADVICE
exit 1
