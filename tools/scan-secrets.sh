#!/usr/bin/env bash
# Fails when a file in the repository looks like it contains a real secret. Names of variables are fine, values are not.
set -euo pipefail
cd "$(dirname "$0")/.."
pattern='(sk-or-v1-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|eyJ[A-Za-z0-9_-]{20,}\.eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}|[0-9]{8,10}:AA[A-Za-z0-9_-]{30,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)'
if git ls-files -z | xargs -0 grep -nEI "$pattern" -- 2>/dev/null; then
  echo "possible secret committed, remove it and rotate the key" >&2
  exit 1
fi
if git ls-files | grep -E '(^|/)(\.env|.*\.env|config\.yml)$' | grep -v '\.example$'; then
  echo "environment files must not be committed (use .env.example)" >&2
  exit 1
fi
echo "no secrets found"
