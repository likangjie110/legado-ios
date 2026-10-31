#!/usr/bin/env python3
"""Enforce line-coverage floors for LegadoCore and critical source domains."""

from __future__ import annotations

import argparse
import json
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_REPORT = Path(".build-harness/out/Products/Debug/codecov/LegadoCore.json")
THRESHOLDS_PATH = Path("scripts/coverage-thresholds.json")


def load_report(path: Path) -> tuple[dict[str, list[int]], list[str]]:
    issues: list[str] = []
    try:
        payload = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return {}, [f"{path}: cannot read SwiftPM coverage JSON ({error}); run `swift test --enable-code-coverage --scratch-path .build-harness` first."]
    if payload.get("type") != "llvm.coverage.json.export" or not isinstance(payload.get("data"), list):
        return {}, [f"{path}: unsupported coverage JSON schema; regenerate it with the selected Xcode SwiftPM toolchain."]

    totals: dict[str, list[int]] = defaultdict(lambda: [0, 0])
    for export in payload["data"]:
        for file in export.get("files", []):
            filename = str(file.get("filename", "")).replace("\\", "/")
            marker = "/Sources/LegadoCore/"
            if marker in filename:
                relative = filename.split(marker, 1)[1]
            elif filename.startswith("Sources/LegadoCore/"):
                relative = filename.removeprefix("Sources/LegadoCore/")
            else:
                continue
            summary = file.get("summary", {}).get("lines", {})
            count = summary.get("count")
            covered = summary.get("covered")
            if not isinstance(count, int) or not isinstance(covered, int) or count < 0 or covered < 0 or covered > count:
                issues.append(f"{filename}: malformed executable-line coverage summary; regenerate the coverage report.")
                continue
            domain = relative.split("/", 1)[0].removesuffix(".swift") if "/" not in relative else relative.split("/", 1)[0]
            totals[domain][0] += count
            totals[domain][1] += covered
    if not totals:
        issues.append(f"{path}: no LegadoCore source files were present; check the SwiftPM test target and report selection.")
    return dict(totals), issues


def check_coverage(root: Path, report_path: Path) -> tuple[list[str], dict[str, tuple[int, int, float]]]:
    threshold_path = root / THRESHOLDS_PATH
    try:
        thresholds: Any = json.loads(threshold_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return [f"{THRESHOLDS_PATH}: cannot read coverage floors ({error}); repair the reviewed threshold file."], {}
    if not isinstance(thresholds, dict) or not isinstance(thresholds.get("critical_domains"), dict):
        return [f"{THRESHOLDS_PATH}: expected overall_percent and critical_domains; restore the documented coverage threshold schema."], {}
    try:
        overall_floor = float(thresholds["overall_percent"])
        domain_floors = {str(name): float(value) for name, value in thresholds["critical_domains"].items()}
    except (KeyError, TypeError, ValueError):
        return [f"{THRESHOLDS_PATH}: coverage floors must be numeric; correct the reviewed thresholds."], {}

    domains, issues = load_report(report_path)
    total_lines = sum(counts[0] for counts in domains.values())
    covered_lines = sum(counts[1] for counts in domains.values())
    if total_lines == 0:
        return issues + ["LegadoCore coverage contains zero executable lines; inspect the report and test target."], {}
    overall_percent = 100.0 * covered_lines / total_lines
    report: dict[str, tuple[int, int, float]] = {
        "LegadoCore": (covered_lines, total_lines, overall_percent)
    }
    if overall_percent + 1e-9 < overall_floor:
        issues.append(
            f"LegadoCore line coverage is {overall_percent:.2f}% ({covered_lines}/{total_lines}), below {overall_floor:.2f}%; add behavior-focused tests or review the threshold with fresh baseline evidence."
        )

    for domain, floor in sorted(domain_floors.items()):
        counts = domains.get(domain)
        if not counts or counts[0] == 0:
            issues.append(f"{domain}: critical coverage domain is missing from the report; restore its source target or threshold mapping.")
            continue
        count, covered = counts
        percent = 100.0 * covered / count
        report[domain] = (covered, count, percent)
        if percent + 1e-9 < floor:
            issues.append(
                f"{domain} line coverage is {percent:.2f}% ({covered}/{count}), below {floor:.2f}%; add focused tests for this domain or review the threshold with fresh evidence."
            )
    return issues, report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="repository root (used by isolated gate tests)")
    parser.add_argument("--report", type=Path, default=DEFAULT_REPORT, help="SwiftPM llvm-cov JSON export")
    args = parser.parse_args()
    root = args.root.resolve()
    report_path = args.report if args.report.is_absolute() else root / args.report
    issues, report = check_coverage(root, report_path)
    if issues:
        print("Coverage gate failed:", file=sys.stderr)
        for issue in issues:
            print(f"- {issue}", file=sys.stderr)
        return 1
    for name, (covered, count, percent) in report.items():
        print(f"{name}: {percent:.2f}% ({covered}/{count} executable lines)")
    print("Coverage gate passed: overall and critical-domain line floors met.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
