#!/usr/bin/env bash
# One version for everything: VERSION must match the version in docs, contracts and (when present) every app manifest.
set -euo pipefail
cd "$(dirname "$0")/.."
v=$(tr -d ' \n' < VERSION)
grep -q "\"version\": \"$v\"" contracts/rpc.json || { echo "contracts/rpc.json has a different version than VERSION ($v)"; exit 1; }
for f in apps/web/package.json packages/*/package.json; do
  [ -f "$f" ] || continue
  grep -q "\"version\": \"$v\"" "$f" || { echo "$f does not match VERSION ($v)"; exit 1; }
done
echo "version $v consistent"
