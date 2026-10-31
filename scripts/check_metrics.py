#!/usr/bin/env python3
"""Enforce per-function size/complexity budgets and cross-file copy budgets."""

from __future__ import annotations

import argparse
import json
import re
import sys
from bisect import bisect_right
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path
from typing import Any

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:  # 允许 `python3 -B scripts/check_metrics.py` 直接执行
    sys.path.insert(0, str(SCRIPT_DIR))

from check_quality import code_mask, swift_files  # noqa: E402

ROOT = SCRIPT_DIR.parent
FUNCTION_LINE_LIMIT = 120
FUNCTION_COMPLEXITY_LIMIT = 20
DUPLICATE_WINDOW_LINES = 5
# 归一化窗口至少要含 25 个标识符/关键字 token，且不能有整行只是闭合括号，
# 否则 `}` + `.navigationTitle( )` 这类 SwiftUI 样板会把重复率淹没成噪音。
DUPLICATE_WINDOW_MIN_TOKENS = 25
BASELINE_PATH = "scripts/metrics-baseline.json"
EXEMPTION_PATH = "scripts/metrics-exemptions.json"
FUNCTION_RULES = ("function_length", "cyclomatic_complexity")
EXEMPTION_RULES = FUNCTION_RULES + ("duplicate_windows",)

FUNC_DECLARATION = re.compile(r"\bfunc\s+([A-Za-z_][A-Za-z0-9_]*)|(?<![\w.])init\b")
DECLARATION_PREFIX = re.compile(
    r"[ \t]*(?:(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)\n]*\))?\s*)|"
    r"(?:public|private|fileprivate|internal|open|static|class|final|override|required|"
    r"convenience|mutating|nonisolated|dynamic|lazy|optional|indirect)\s+)*"
)
# `{` 之前如果出现这些行首 token，说明上一个声明（多为协议要求）没有函数体。
NEXT_DECLARATION = re.compile(
    r"[ \t]*(?:(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)\n]*\))?[ \t]*)|"
    r"(?:public|private|fileprivate|internal|open|static|class|final|override|required|"
    r"convenience|mutating|nonisolated|dynamic|lazy|optional|indirect)\s+)*"
    r"(?:func|init|deinit|var|let|subscript|typealias|case|associatedtype|struct|enum|"
    r"protocol|extension|import)\b"
)
COMPLEXITY_TOKENS = (
    re.compile(r"(?<!#)\bif\b"),
    re.compile(r"\bguard\b"),
    re.compile(r"\bfor\b"),
    re.compile(r"\bwhile\b"),
    re.compile(r"\brepeat\b"),
    re.compile(r"\bcase\b"),
    re.compile(r"\bcatch\b"),
    re.compile(r"&&"),
    re.compile(r"\|\|"),
    re.compile(r"\?\?"),
)


def is_declaration(masked: str, offset: int) -> bool:
    """区分真正的 `func` / `init` 声明与 `Foo.init(`、链式调用等表达式位置。"""
    line_start = masked.rfind("\n", 0, offset) + 1
    prefix = masked[line_start:offset]
    return DECLARATION_PREFIX.fullmatch(prefix + " ") is not None


def function_body(masked: str, start: int) -> tuple[int, int] | None:
    """从声明结尾向前找函数体，返回 `(左花括号, 右花括号)`；无函数体返回 None。"""
    parentheses = 0
    brackets = 0
    limit = min(len(masked), start + 4000)
    index = start
    while index < limit:
        character = masked[index]
        if character in "([":
            parentheses += character == "("
            brackets += character == "["
        elif character in ")]":
            parentheses -= character == ")"
            brackets -= character == "]"
        elif character == "{" and parentheses == 0 and brackets == 0:
            depth = 0
            for closing in range(index, len(masked)):
                if masked[closing] == "{":
                    depth += 1
                elif masked[closing] == "}":
                    depth -= 1
                    if depth == 0:
                        return index, closing
            return None
        elif character == "}" and parentheses == 0 and brackets == 0:
            return None
        elif character == "\n" and parentheses == 0 and brackets == 0:
            next_line = index + 1
            while next_line < limit and masked[next_line] in " \t":
                next_line += 1
            if NEXT_DECLARATION.match(masked, next_line):
                return None
        index += 1
    return None


def measure_functions(relative: str, masked: str) -> list[dict[str, Any]]:
    newlines = [index for index, character in enumerate(masked) if character == "\n"]
    names: Counter[str] = Counter()
    results: list[dict[str, Any]] = []
    for match in FUNC_DECLARATION.finditer(masked):
        if not is_declaration(masked, match.start()):
            continue
        name = match.group(1) or "init"
        body = function_body(masked, match.end())
        if body is None:
            continue
        opening, closing = body
        names[name] += 1
        # 重载同名函数时用 `#2` 后缀保持豁免键唯一。
        label = name if names[name] == 1 else f"{name}#{names[name]}"
        body_text = masked[opening : closing + 1]
        complexity = 1 + sum(len(pattern.findall(body_text)) for pattern in COMPLEXITY_TOKENS)
        depth = 0
        maximum_depth = 0
        for character in body_text:
            if character == "{":
                depth += 1
                maximum_depth = max(maximum_depth, depth)
            elif character == "}":
                depth -= 1
        results.append(
            {
                "path": relative,
                "name": label,
                "line": bisect_right(newlines, match.start()) + 1,
                "lines": bisect_right(newlines, closing) - bisect_right(newlines, match.start()) + 1,
                "complexity": complexity,
                "depth": maximum_depth,
            }
        )
    return results


def normalized_window_lines(masked: str) -> list[str]:
    lines: list[str] = []
    for raw in masked.splitlines():
        stripped = re.sub(r"\s+", " ", raw).strip()
        if stripped:
            lines.append(stripped)
    return lines


TOKEN = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
LONE_DELIMITER = re.compile(r"^[}\])]+;?$")


def informative(window: tuple[str, ...]) -> bool:
    """过滤只由闭合括号、短导入等样板行构成的窗口，避免把格式噪音算成重复。"""
    if any(LONE_DELIMITER.match(line) for line in window):
        return False
    return sum(len(TOKEN.findall(line)) for line in window) >= DUPLICATE_WINDOW_MIN_TOKENS


def duplicate_windows(files: list[Path], root: Path) -> dict[str, Any]:
    occurrences: dict[tuple[str, ...], list[tuple[str, int]]] = defaultdict(list)
    total = 0
    for path in files:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        lines = normalized_window_lines(masked)
        for start in range(0, len(lines) - DUPLICATE_WINDOW_LINES + 1):
            window = tuple(lines[start : start + DUPLICATE_WINDOW_LINES])
            if not informative(window):
                continue
            total += 1
            occurrences[window].append((relative, start))

    pairs: Counter[tuple[str, str]] = Counter()
    pair_lines: dict[tuple[str, str], list[int]] = {}
    duplicated = 0
    for locations in occurrences.values():
        distinct_files = {location[0] for location in locations}
        if len(distinct_files) < 2:
            continue
        duplicated += len(locations)
        ordered = sorted(distinct_files)
        for index, first in enumerate(ordered):
            for second in ordered[index + 1 :]:
                key = (first, second)
                pairs[key] += 1
                lines = pair_lines.setdefault(key, [sys.maxsize, sys.maxsize])
                # 记录该文件对最靠前的一次重复窗口行号，用于可操作的修复指引。
                lines[0] = min(lines[0], min(line for path, line in locations if path == first))
                lines[1] = min(lines[1], min(line for path, line in locations if path == second))
    return {
        "total": total,
        "duplicated": duplicated,
        "ratio": (duplicated / total) if total else 0.0,
        "pairs": pairs,
        "pair_lines": pair_lines,
        # 以窗口为单位保留出现位置，供豁免勾稽：只有涉及的全部文件对都被豁免，窗口才不计入预算。
        "occurrences": {
            window: locations
            for window, locations in occurrences.items()
            if len({location[0] for location in locations}) > 1
        },
    }


def load_document(path: Path, label: str, repair: str) -> tuple[dict[str, Any] | None, list[str]]:
    if not path.is_file():
        return None, [f"{label}: missing; {repair}"]
    try:
        parsed = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return None, [f"{label}: invalid JSON ({error}); {repair}"]
    if not isinstance(parsed, dict):
        return None, [f"{label}: root must be an object; {repair}"]
    return parsed, []


def load_exemptions(root: Path) -> tuple[dict[str, Any], list[str]]:
    return load_document(
        root / EXEMPTION_PATH,
        EXEMPTION_PATH,
        "create it with path, rule, reason, and expiry entries.",
    )


def load_baseline(root: Path) -> tuple[dict[str, Any] | None, list[str]]:
    baseline, issues = load_document(
        root / BASELINE_PATH,
        BASELINE_PATH,
        "generate it from the current tree with python3 -B scripts/check_metrics.py --write-baseline.",
    )
    if baseline is None:
        return None, issues
    required = ("swift_files", "functions", "total_windows", "cross_file_duplicate_windows", "duplicate_window_budget")
    for key in required:
        if not isinstance(baseline.get(key), int) or baseline[key] < 0:
            issues.append(
                f"{BASELINE_PATH}: field '{key}' must be a non-negative integer; regenerate with python3 -B scripts/check_metrics.py --write-baseline."
            )
    return baseline, issues


def _entries(exemptions: dict[str, Any], rule: str) -> list[dict[str, Any]]:
    values = exemptions.get(rule, [])
    return [entry for entry in values if isinstance(entry, dict)] if isinstance(values, list) else []


def metric_field(rule: str) -> str:
    return {"function_length": "lines", "cyclomatic_complexity": "complexity", "duplicate_windows": "windows"}[rule]


def validate_exemptions(exemptions: dict[str, Any], today: date) -> list[str]:
    issues: list[str] = []
    for rule, entries in exemptions.items():
        if rule not in EXEMPTION_RULES:
            issues.append(
                f"{EXEMPTION_PATH}: unknown rule '{rule}'; group entries under {', '.join(EXEMPTION_RULES)}."
            )
            continue
        if not isinstance(entries, list):
            issues.append(f"{EXEMPTION_PATH}: '{rule}' must be a list; group each exception under its rule.")
            continue
        seen: set[tuple[str, ...]] = set()
        for entry in entries:
            if not isinstance(entry, dict):
                issues.append(f"{EXEMPTION_PATH}: every '{rule}' entry must be an object with path, reason, and expiry.")
                continue
            path = entry.get("path")
            if not isinstance(path, str) or not path:
                issues.append(f"{EXEMPTION_PATH}: '{rule}' entry needs a repository-relative path.")
            if not isinstance(entry.get("reason"), str) or not entry["reason"].strip():
                issues.append(
                    f"{EXEMPTION_PATH}: {path or rule} exception needs a specific reason; explain the debt and removal condition."
                )
            try:
                expiry = date.fromisoformat(entry.get("expires"))
            except (TypeError, ValueError):
                issues.append(f"{EXEMPTION_PATH}: {path or rule} exception needs an ISO expiry date (YYYY-MM-DD).")
            else:
                if expiry <= today:
                    issues.append(
                        f"{EXEMPTION_PATH}: {path or rule} exception expired on {expiry}; remove the violation or review and renew its scope."
                    )
            field = metric_field(rule)
            if not isinstance(entry.get(field), int) or entry.get(field) < 0:
                issues.append(
                    f"{EXEMPTION_PATH}: {path or rule} exception needs a non-negative integer '{field}' ceiling; record the measured value it authorizes."
                )
            identity = (rule, str(path), str(entry.get("function", entry.get("duplicate_with", ""))))
            if identity in seen:
                issues.append(
                    f"{EXEMPTION_PATH}: duplicate '{rule}' exception for {identity[1]} {identity[2]}; keep one auditable entry."
                )
            seen.add(identity)
    return issues


def collect(root: Path) -> tuple[list[Path], list[dict[str, Any]], dict[str, Any]]:
    files = swift_files(root)
    functions: list[dict[str, Any]] = []
    for path in files:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        functions.extend(measure_functions(relative, masked))
    return files, functions, duplicate_windows(files, root)


def over_limit(functions: list[dict[str, Any]], rule: str) -> list[dict[str, Any]]:
    field = metric_field(rule)
    limit = FUNCTION_LINE_LIMIT if rule == "function_length" else FUNCTION_COMPLEXITY_LIMIT
    return [function for function in functions if function[field] > limit]


def describe(function: dict[str, Any], rule: str) -> str:
    field = metric_field(rule)
    limit = FUNCTION_LINE_LIMIT if rule == "function_length" else FUNCTION_COMPLEXITY_LIMIT
    measured = function[field]
    if rule == "function_length":
        return (
            f"{function['path']}:{function['line']}: function '{function['name']}' spans {measured} lines "
            f"(budget {limit}); extract cohesive steps into private helpers, then rerun scripts/ci.sh, "
            "or add a reviewed scripts/metrics-exemptions.json entry with a reason and expiry."
        )
    return (
        f"{function['path']}:{function['line']}: function '{function['name']}' has approximate cyclomatic "
        f"complexity {measured} (budget {limit}); split branch groups into named helpers or prefer early returns "
        "and guard clauses, or add a reviewed scripts/metrics-exemptions.json entry with a reason and expiry."
    )


def check_function_rule(rule: str, functions: list[dict[str, Any]], exemptions: dict[str, Any]) -> list[str]:
    issues: list[str] = []
    field = metric_field(rule)
    entries = _entries(exemptions, rule)
    approved = {(entry.get("path"), entry.get("function")): entry for entry in entries}
    observed = {(function["path"], function["name"]): function for function in over_limit(functions, rule)}
    for key, function in observed.items():
        entry = approved.get(key)
        if entry is None:
            issues.append(describe(function, rule))
            continue
        ceiling = entry.get(field)
        if function[field] > ceiling:
            issues.append(
                f"{function['path']}:{function['line']}: {rule} of '{function['name']}' grew to {function[field]} "
                f"but only {ceiling} is exempt; shrink the function or review and raise the exemption with a reason."
            )
    for key, entry in approved.items():
        if key not in observed:
            issues.append(
                f"{EXEMPTION_PATH}: stale {rule} exception for {key[0]} '{key[1]}'; the function is gone or now "
                f"within budget {FUNCTION_LINE_LIMIT if rule == 'function_length' else FUNCTION_COMPLEXITY_LIMIT}, so remove the entry."
            )
    return issues


def check_duplicate_windows(duplication: dict[str, Any], exemptions: dict[str, Any], baseline: dict[str, Any] | None) -> list[str]:
    issues: list[str] = []
    entries = _entries(exemptions, "duplicate_windows")
    approved = {(entry.get("path"), entry.get("duplicate_with")): entry for entry in entries}
    for (first, second), count in sorted(duplication["pairs"].items()):
        entry = approved.get((first, second))
        if entry is None:
            continue
        ceiling = entry.get("windows")
        if count > ceiling:
            issues.append(
                f"{first} and {second}: {count} duplicated {DUPLICATE_WINDOW_LINES}-line windows but only "
                f"{ceiling} are exempt; extract the shared helper or review and raise the exemption."
            )
    for key in approved:
        if key not in duplication["pairs"]:
            issues.append(
                f"{EXEMPTION_PATH}: stale duplicate_windows exception for {key[0]} / {key[1]}; the shared block is "
                "gone, so remove the entry."
            )

    # 与基线同一计数单位：一个重复窗口的全部出现位置都落在已豁免的文件对里时才不计入。
    unexempted = 0
    for locations in duplication["occurrences"].values():
        files = sorted({path for path, _ in locations})
        required = [(first, second) for index, first in enumerate(files) for second in files[index + 1 :]]
        if all(pair in approved for pair in required):
            continue
        unexempted += len(locations)
    budget = baseline.get("duplicate_window_budget") if baseline else None
    if isinstance(budget, int) and unexempted > budget:
        largest = [
            f"{first}:{duplication['pair_lines'][(first, second)][0]} & "
            f"{second}:{duplication['pair_lines'][(first, second)][1]} ({count} windows)"
            for (first, second), count in duplication["pairs"].items()
            if (first, second) not in approved
        ]
        offenders = (
            "largest offenders: " + "; ".join(sorted(largest, key=len, reverse=True)[:5])
            if largest
            else "no unexempted file pairs were recorded"
        )
        issues.append(
            f"{unexempted} cross-file duplicated {DUPLICATE_WINDOW_LINES}-line windows "
            f"({(unexempted / duplication['total']) if duplication['total'] else 0:.2%} of "
            f"{duplication['total']} windows) exceed the reviewed budget of {budget}; "
            f"extract a shared helper or fixture, add a reviewed duplicate_windows exemption for a deliberate copy, "
            f"or refresh {BASELINE_PATH} with --accept-duplication-growth after review. {offenders}."
        )
    return issues


def lint(root: Path, today: date | None = None) -> list[str]:
    today = today or date.today()
    issues: list[str] = []
    exemptions, exemption_issues = load_exemptions(root)
    issues.extend(exemption_issues)
    issues.extend(validate_exemptions(exemptions, today))
    baseline, baseline_issues = load_baseline(root)
    issues.extend(baseline_issues)

    _, functions, duplication = collect(root)
    for rule in FUNCTION_RULES:
        issues.extend(check_function_rule(rule, functions, exemptions))
    issues.extend(check_duplicate_windows(duplication, exemptions, baseline))
    return issues


def summarize(root: Path, today: date | None = None) -> dict[str, Any]:
    today = today or date.today()
    files, functions, duplication = collect(root)
    return {
        "_comment": (
            "Measured baseline for scripts/check_metrics.py; regenerate with "
            "`python3 -B scripts/check_metrics.py --write-baseline` after a reviewed change. "
            "Limits live in scripts/check_metrics.py; exceptions live in scripts/metrics-exemptions.json."
        ),
        "measured_at": today.isoformat(),
        "generator": "python3 -B scripts/check_metrics.py --write-baseline",
        "limits": {
            "function_lines": FUNCTION_LINE_LIMIT,
            "function_complexity": FUNCTION_COMPLEXITY_LIMIT,
            "duplicate_window_lines": DUPLICATE_WINDOW_LINES,
        },
        "swift_files": len(files),
        "functions": len(functions),
        "max_function_lines": max((function["lines"] for function in functions), default=0),
        "max_function_complexity": max((function["complexity"] for function in functions), default=0),
        "total_windows": duplication["total"],
        "cross_file_duplicate_windows": duplication["duplicated"],
        "cross_file_duplicate_pairs": len(duplication["pairs"]),
        "cross_file_duplicate_ratio": round(duplication["ratio"], 6),
        "over_limit_functions": [
            {
                "rule": rule,
                "path": function["path"],
                "function": function["name"],
                "line": function["line"],
                "lines": function["lines"],
                "complexity": function["complexity"],
                "max_depth": function["depth"],
            }
            for rule in FUNCTION_RULES
            for function in sorted(over_limit(functions, rule), key=lambda item: (item["path"], item["line"]))
        ],
    }


def write_baseline(root: Path, accept_duplication_growth: bool, today: date | None = None) -> int:
    existing, _ = load_baseline(root)
    data = summarize(root, today)
    measured = data["cross_file_duplicate_windows"]
    previous = existing.get("duplicate_window_budget") if existing else None
    # 收紧预算随时可写；放宽必须显式 --accept-duplication-growth，避免顺手刷新就把重复额度抬高。
    if isinstance(previous, int) and measured > previous and not accept_duplication_growth:
        print(
            f"Refusing to raise the duplicate-window budget from {previous} to {measured} without review; "
            "extract shared helpers or pass --accept-duplication-growth after a documented review.",
            file=sys.stderr,
        )
        return 1
    budget = measured
    data["duplicate_window_budget"] = budget
    path = root / BASELINE_PATH
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(
        f"Wrote {BASELINE_PATH}: {data['swift_files']} Swift files, {data['functions']} functions, "
        f"{data['cross_file_duplicate_windows']}/{data['total_windows']} duplicated windows "
        f"({data['cross_file_duplicate_ratio']:.2%}), budget {budget}."
    )
    return 0


def print_summary(root: Path, today: date | None = None) -> None:
    baseline, _ = load_baseline(root)
    files, functions, duplication = collect(root)
    longest = max((function["lines"] for function in functions), default=0)
    hardest = max((function["complexity"] for function in functions), default=0)
    print(
        f"Metrics baseline: {len(files)} Swift files, {len(functions)} functions, longest {longest} lines "
        f"(limit {FUNCTION_LINE_LIMIT}), highest complexity {hardest} (limit {FUNCTION_COMPLEXITY_LIMIT}), "
        f"{duplication['duplicated']}/{duplication['total']} cross-file duplicated "
        f"{DUPLICATE_WINDOW_LINES}-line windows ({duplication['ratio']:.2%})."
    )
    if not baseline:
        return
    recorded = {
        (entry.get("rule"), entry.get("path"), entry.get("function"))
        for entry in baseline.get("over_limit_functions", [])
        if isinstance(entry, dict)
    }
    current = {
        (rule, function["path"], function["name"])
        for rule in FUNCTION_RULES
        for function in over_limit(functions, rule)
    }
    if isinstance(baseline.get("measured_at"), str):
        print(f"Metrics baseline recorded on {baseline['measured_at']}; limits are enforced by scripts/check_metrics.py.")
    if recorded != current:
        print(
            f"Note: the set of over-limit functions differs from {BASELINE_PATH}; "
            "review the exemptions, then refresh the baseline with --write-baseline."
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="repository root (used by isolated gate tests)")
    parser.add_argument("--write-baseline", action="store_true", help="record the current measurements as the reviewed baseline")
    parser.add_argument(
        "--accept-duplication-growth",
        action="store_true",
        help="allow --write-baseline to raise the cross-file duplicate-window budget after a documented review",
    )
    args = parser.parse_args()
    root = args.root.resolve()
    if args.write_baseline:
        return write_baseline(root, args.accept_duplication_growth)
    issues = lint(root)
    if issues:
        print("Metrics gate failed:", file=sys.stderr)
        for issue in issues:
            print(f"- {issue}", file=sys.stderr)
        return 1
    print_summary(root)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
