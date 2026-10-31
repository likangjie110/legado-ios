#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if ! git rev-parse --show-toplevel >/dev/null 2>&1; then
    echo "Run this installer inside the Git repository." >&2
    exit 2
fi

git config --local core.hooksPath scripts/hooks
echo "Git hooks installed from scripts/hooks. Run scripts/ci.sh to reproduce the full gate."
