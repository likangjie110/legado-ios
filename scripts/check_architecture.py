#!/usr/bin/env python3
"""Check Xcode target dependencies and cross-product imports against the project map."""

from __future__ import annotations

import re
import sys
from pathlib import Path

from check_quality import code_mask


ROOT = Path(__file__).resolve().parents[1]
IMPORT = re.compile(
    r"(?m)^\s*(?:@\w+\s+)?import\s+(?:(?:class|struct|enum|protocol|typealias|func|var|let)\s+)?([A-Za-z_][A-Za-z0-9_]*)"
)
TARGETS = {
    "Legado": {("target", "LegadoWidget"), ("target", "LegadoShare"), ("package", "LegadoCore")},
    "LegadoWidget": {("package", "LegadoCore")},
    "LegadoShare": set(),
    "LegadoCoreTests": {("target", "Legado"), ("package", "LegadoCore")},
    "LegadoUITests": {("target", "Legado")},
    "LegadoSnapshotTests": {("target", "Legado"), ("package", "SnapshotTesting")},
}
FORBIDDEN_IMPORTS = {
    "Sources/LegadoCore": {"Legado", "LegadoWidget", "LegadoShare", "UIKit", "SwiftUI", "AppKit"},
    "App": {"LegadoWidget", "LegadoShare"},
    "Widget": {"Legado", "LegadoShare"},
    "Share": {"Legado", "LegadoWidget", "LegadoCore"},
}


def parse_target_dependencies(project: str) -> tuple[dict[str, set[tuple[str, str]]], list[str]]:
    lines = project.splitlines()
    try:
        start = next(i for i, line in enumerate(lines) if line == "targets:") + 1
    except StopIteration:
        return {}, ["project.yml: missing targets section; restore the XcodeGen target map."]

    end = next((i for i in range(start, len(lines)) if re.match(r"^\S[^:]*:\s*$", lines[i])), len(lines))
    section = lines[start:end]
    target_starts = [i for i, line in enumerate(section) if re.match(r"^  [A-Za-z0-9_]+:\s*$", line)]
    dependencies: dict[str, set[tuple[str, str]]] = {}
    for index, target_start in enumerate(target_starts):
        target = section[target_start].strip()[:-1]
        target_end = target_starts[index + 1] if index + 1 < len(target_starts) else len(section)
        target_lines = section[target_start + 1 : target_end]
        dependency_start = next((i for i, line in enumerate(target_lines) if line == "    dependencies:"), None)
        edges: set[tuple[str, str]] = set()
        if dependency_start is not None:
            for line in target_lines[dependency_start + 1 :]:
                if re.match(r"^    [A-Za-z_][A-Za-z0-9_-]*:", line):
                    break
                match = re.match(r"^      - (target|package):\s*([A-Za-z0-9_.-]+)\s*$", line)
                if match:
                    edges.add((match.group(1), match.group(2)))
        dependencies[target] = edges
    return dependencies, []


def lint(root: Path) -> list[str]:
    issues: list[str] = []
    project_path = root / "project.yml"
    if not project_path.is_file():
        return ["project.yml: missing XcodeGen source; restore the target dependency map."]

    actual, parse_issues = parse_target_dependencies(project_path.read_text(encoding="utf-8"))
    issues.extend(parse_issues)
    for target, allowed in TARGETS.items():
        if target not in actual:
            issues.append(f"project.yml: required target {target} is missing; update the project map and architecture rules together.")
            continue
        for edge in sorted(actual[target] - allowed):
            issues.append(
                f"project.yml: {target} has unapproved {edge[0]} dependency {edge[1]}; remove the edge or review and update scripts/check_architecture.py after confirming the boundary."
            )
    for target in sorted(actual.keys() - TARGETS.keys()):
        issues.append(
            f"project.yml: target {target} has no dependency rule; document its allowed edges in scripts/check_architecture.py before adding it."
        )

    for relative_root, forbidden in FORBIDDEN_IMPORTS.items():
        base = root / relative_root
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            masked = code_mask(path.read_text(encoding="utf-8"))
            relative = path.relative_to(root).as_posix()
            for match in IMPORT.finditer(masked):
                module = match.group(1)
                if module in forbidden:
                    line = masked.count("\n", 0, match.start()) + 1
                    if relative_root == "Sources/LegadoCore" and module in {"UIKit", "SwiftUI", "AppKit"}:
                        issues.append(
                            f"{relative}:{line}: LegadoCore imports UI framework '{module}'; move platform UI and font construction into App adapters."
                        )
                    else:
                        issues.append(
                            f"{relative}:{line}: {relative_root} imports sibling product '{module}'; move the shared contract to LegadoCore or remove the cross-product dependency."
                        )
    return issues


def main() -> int:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT
    issues = lint(root)
    if issues:
        print("Architecture check failed:", file=sys.stderr)
        for issue in issues:
            print(f"- {issue}", file=sys.stderr)
        return 1
    print("Architecture check passed: Xcode target edges and product imports match the allowed dependency map.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
