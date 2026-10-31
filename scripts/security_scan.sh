#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCANNER_IMAGE="${OSV_SCANNER_IMAGE:-ghcr.io/google/osv-scanner:v2.7.0}"

if command -v osv-scanner >/dev/null 2>&1; then
    exec osv-scanner scan -r "$ROOT"
fi

if command -v docker >/dev/null 2>&1; then
    exec docker run --rm -v "$ROOT:/src" -w /src "$SCANNER_IMAGE" scan -r ./
fi

cat >&2 <<'EOF'
OSV Scanner is required for the dependency gate. Install it with `brew install osv-scanner`,
or install Docker and rerun; the repository fallback image is pinned in scripts/security_scan.sh.
EOF
exit 2
