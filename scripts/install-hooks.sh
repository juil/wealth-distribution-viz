#!/usr/bin/env bash
#
# Install the pre-push secret scan into this clone's .git/hooks/.
#
# Git hooks are not tracked by git, so a cloned repo has none — which means the
# scan has to be installed per clone, and a fresh clone is silently unprotected
# until someone runs this. That is the honest tradeoff of moving the scan
# client-side; the README says so out loud rather than pretending otherwise.
#
# Usage: scripts/install-hooks.sh
# Exit:  0 installed · 2 setup problem

set -euo pipefail

# The repo is the one this script lives in, not whatever the shell is in. Run as
# `bash ~/dev/x/scripts/install-hooks.sh` from another repo, `git rev-parse` on the
# working directory installed this scan into *that* repo's hooks, where it then
# called a scanner that repo doesn't have and failed every push.
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(git -C "$SCRIPT_DIR/.." rev-parse --show-toplevel)"
HOOK_DIR="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path hooks)"
if [ ! -f "$REPO_ROOT/scripts/secret-scan.sh" ]; then
  echo "install-hooks: no scripts/secret-scan.sh in $REPO_ROOT; refusing to install." >&2
  exit 2
fi
mkdir -p "$HOOK_DIR"

# Two hooks, not one. pre-commit is the gate that matters: a secret which
# reaches a commit is not fixed by deleting the line, it has to be rotated. So
# catching it before the commit is the whole point. pre-push is the backstop for
# commits made before the hook was installed, or made with --no-verify.
install_hook() {
  name="$1"; scan_args="$2"; hook="$HOOK_DIR/$name"

  if [ -e "$hook" ] && ! grep -q 'installed by scripts/install-hooks.sh' "$hook" 2>/dev/null; then
    echo "install-hooks: $hook already exists and is not ours." >&2
    echo "  Not overwriting it. Add this line to it by hand:" >&2
    echo "    \"\$(git rev-parse --show-toplevel)\"/scripts/secret-scan.sh $scan_args" >&2
    return 1
  fi

  cat > "$hook" <<HOOK_BODY
#!/usr/bin/env bash
# project secret-scan — installed by scripts/install-hooks.sh
#
# Replaces the secret-scan GitHub Action. To bypass in a genuine emergency:
# --no-verify — and then fix it, because nothing server-side backs this up.
set -euo pipefail
exec "\$(git rev-parse --show-toplevel)"/scripts/secret-scan.sh $scan_args
HOOK_BODY

  chmod +x "$hook"
  echo "install-hooks: $name installed at $hook"
}

RC=0
install_hook pre-commit "--staged" || RC=1
install_hook pre-push   ""         || RC=1
chmod +x "$REPO_ROOT/scripts/secret-scan.sh"

if [ "$RC" -ne 0 ]; then
  echo "install-hooks: one or more hooks were NOT installed (see above)." >&2
  exit 2
fi

if ! command -v gitleaks >/dev/null 2>&1; then
  echo
  echo "⚠️  gitleaks is not installed, so the scan will refuse to run."
  echo "    brew install gitleaks"
  exit 2
fi

echo "install-hooks: gitleaks $(gitleaks version 2>/dev/null) found — ready."
