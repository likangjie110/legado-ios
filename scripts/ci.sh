#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKIP_SECURITY_SCAN=0
SNAPSHOTS=0
for argument in "$@"; do
    case "$argument" in
        --skip-security-scan) SKIP_SECURITY_SCAN=1 ;;
        --snapshots) SNAPSHOTS=1 ;;
        *) echo "Unknown argument: $argument (supported: --skip-security-scan, --snapshots)" >&2; exit 2 ;;
    esac
done
cd "$ROOT"

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    selected_developer_dir="$(xcode-select -p 2>/dev/null || true)"
    if [[ "$selected_developer_dir" == *CommandLineTools* ]]; then
        for candidate in /Applications/Xcode.app/Contents/Developer /Applications/Xcode-beta.app/Contents/Developer; do
            if [[ -x "$candidate/usr/bin/xcodebuild" ]]; then
                export DEVELOPER_DIR="$candidate"
                break
            fi
        done
    fi
fi

if [[ -z "${DEVELOPER_DIR:-}" && "${selected_developer_dir:-}" == *CommandLineTools* ]]; then
    echo "xcode-select points to CommandLineTools; set DEVELOPER_DIR to an installed Xcode Developer directory." >&2
    exit 2
fi
if [[ -n "${DEVELOPER_DIR:-}" && "$DEVELOPER_DIR" == *CommandLineTools* ]]; then
    echo "DEVELOPER_DIR points to CommandLineTools; set it to an installed Xcode Developer directory." >&2
    exit 2
fi
if ! command -v xcodebuild >/dev/null 2>&1 || ! command -v xcodegen >/dev/null 2>&1; then
    echo "Xcode and XcodeGen are required; install Xcode, select it with xcode-select, and install XcodeGen with brew install xcodegen." >&2
    exit 2
fi
if ! xcrun --find swift-format >/dev/null 2>&1; then
    echo "swift-format is unavailable in the selected Xcode toolchain; select an Xcode installation that includes it." >&2
    exit 2
fi

printf 'Using Xcode: '
xcodebuild -version

if [[ "$SKIP_SECURITY_SCAN" == 0 ]]; then
    echo "==> Dependency vulnerability scan"
    scripts/security_scan.sh
fi

echo "==> Documentation checks and checker tests"
python3 -B scripts/check_docs.py
python3 -B -m unittest discover -s scripts/tests -v

echo "==> Architecture and quality checks"
python3 -B scripts/check_architecture.py
python3 -B scripts/check_quality.py
python3 -B scripts/check_metrics.py
python3 -B scripts/lint_changed_swift.py

echo "==> Package.resolved guard"
if ! git diff --quiet -- Package.resolved; then
    echo "Package.resolved 与提交版本不一致：请运行 swift package resolve 并提交锁文件，或还原该文件。" >&2
    exit 1
fi

echo "==> SwiftPM build and tests (locked dependencies)"
swift build --disable-automatic-resolution --scratch-path .build-harness
swift test --disable-automatic-resolution --enable-code-coverage --scratch-path .build-harness

if ! git diff --quiet -- Package.resolved; then
    echo "swift test 改写了 Package.resolved；请用 --disable-automatic-resolution 重跑并提交锁文件。" >&2
    exit 1
fi
coverage_report="$(find .build-harness -type f -path '*/codecov/*.json' -name 'LegadoCore.json' -print -quit 2>/dev/null || true)"
if [[ -z "$coverage_report" ]]; then
    coverage_report="$(find .build-harness -type f -path '*/codecov/*.json' -print -quit 2>/dev/null || true)"
fi
if [[ -z "$coverage_report" ]]; then
    echo "SwiftPM coverage report not found under .build-harness; expected a */codecov/*.json file. Run swift test --enable-code-coverage and inspect the scratch path layout." >&2
    exit 1
fi
python3 -B scripts/check_coverage.py --report "$coverage_report"

echo "==> XcodeGen and iOS Simulator build"
xcodegen generate
xcodebuild -scheme Legado \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath .build-harness/DerivedData \
    build

# Snapshot baselines are only reproducible on a fixed-render Xcode/iOS pair: the
# hosted runner's font rendering does not match the committed baselines. The default
# gate runs the deterministic UI suite and skips snapshots; use --snapshots on the
# fixed-render environment to run the six snapshot tests.
simulator_id="$(xcrun simctl list devices available -j | python3 -c '
import json
import re
import sys

devices = []
for runtime, runtime_devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"iOS-(\d+)-(\d+)(?:-(\d+))?", runtime)
    version = tuple(int(part or 0) for part in match.groups()) if match else (0, 0, 0)
    for device in runtime_devices:
        name = device.get("name", "")
        if device.get("isAvailable") and name.startswith("iPhone"):
            model_rank = {"iPhone 18 Pro": 0, "iPhone 17 Pro": 1}.get(name, 2)
            devices.append((model_rank, tuple(-part for part in version), device))
selected = min(devices, key=lambda item: (item[0], item[1]))[2] if devices else None
if selected:
    print(selected["udid"])
')"
if [[ -z "$simulator_id" ]]; then
    echo "No available iPhone simulator was found." >&2
    exit 2
fi
if [[ "$SNAPSHOTS" == 1 ]]; then
    echo "==> Snapshot tests (fixed-render Xcode/iOS pair)"
    xcodebuild -scheme Legado \
        -destination "platform=iOS Simulator,id=$simulator_id" \
        -derivedDataPath .build-harness/DerivedData \
        -parallel-testing-enabled NO \
        -only-testing:LegadoSnapshotTests \
        test
else
    echo "==> Deterministic iOS Simulator UI tests (snapshots skipped)"
    xcodebuild -scheme Legado \
        -destination "platform=iOS Simulator,id=$simulator_id" \
        -derivedDataPath .build-harness/DerivedData \
        -parallel-testing-enabled NO \
        -only-testing:LegadoUITests \
        -skip-testing:LegadoUITests/LegadoUITests/testBookDetailEnhancements \
        -skip-testing:LegadoUITests/LegadoUITests/testBookDetailPage \
        -skip-testing:LegadoUITests/LegadoUITests/testNetworkBookFirstPageShowsText \
        -skip-testing:LegadoUITests/LegadoUITests/testNetworkImportEndToEnd \
        -skip-testing:LegadoUITests/LegadoUITests/testSearchResultsEndToEnd \
        -skip-testing:LegadoUITests/LegadoUITests/testSearchShelfToggleAndDetailState \
        test
fi

echo "All local quality gates passed."
