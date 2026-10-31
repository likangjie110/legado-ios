#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="${MUTATION_LOG_DIR:-/tmp/legado-harness-mutations}"
RUN_ID="$(date '+%Y%m%d-%H%M%S')"
RUN_DIR="$LOG_DIR/$RUN_ID"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/legado-mutation.XXXXXX")"

if [[ -z "${DEVELOPER_DIR:-}" && -x /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

mkdir -p "$RUN_DIR"

reset_worktree() {
    rm -rf "$WORK_DIR"
    mkdir -p "$WORK_DIR"
    rsync -a \
        --exclude '.git/' \
        --exclude '.build/' \
        --exclude '.build-*' \
        --exclude '.engram/' \
        --exclude 'Legado.xcodeproj/' \
        "$ROOT/" "$WORK_DIR/"
}

apply_mutation() {
    local file="$1"
    local old="$2"
    local new="$3"
    reset_worktree
    python3 - "$WORK_DIR/$file" "$old" "$new" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
old = sys.argv[2]
new = sys.argv[3]
text = path.read_text()
count = text.count(old)
if count == 0:
    raise SystemExit(f"expected at least one mutation target in {path}, found none")
path.write_text(text.replace(old, new))
PY
}

run_expected_failure() {
    local name="$1"
    local log="$RUN_DIR/$name.log"
    echo "==> $name"
    if (cd "$WORK_DIR" && swift test --scratch-path "$WORK_DIR/.build-$name") >"$log" 2>&1; then
        echo "Mutation survived: $name"
        tail -n 40 "$log"
        exit 1
    fi
    if ! rg -q 'failed|Issue recorded|unexpected failure|Test run with' "$log"; then
        echo "Mutation command failed without test evidence: $name"
        tail -n 40 "$log"
        exit 1
    fi
    echo "Mutation killed: $name (log: $log)"
}

apply_mutation \
    "Sources/LegadoCore/Engine/RuleAnalyzer.swift" \
    "if parseError == nil { parseError = .unbalanced(offset: pos, opener: opener) }" \
    "if false { parseError = .unbalanced(offset: pos, opener: opener) }"
run_expected_failure "rule-analyzer-diagnostic"

apply_mutation \
    "Sources/LegadoCore/WebServer/LegadoWebServer.swift" \
    "n >= 0" \
    "n >= -5"
run_expected_failure "webserver-negative-content-length"

apply_mutation \
    "Sources/LegadoCore/Backup/AndroidBackupImporter.swift" \
    "sources.count == members.count" \
    "sources.count <= members.count"
run_expected_failure "backup-invalid-member"

echo "All 3 implementation mutations were detected. Logs: $RUN_DIR"
