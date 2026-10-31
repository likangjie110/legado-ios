#!/usr/bin/env python3
"""Enforce repository architecture, size, logging, and unsafe-call budgets."""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from datetime import date
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
SWIFT_ROOTS = ("Sources", "App", "Widget", "Share", "Tests")
PRODUCTION_ROOTS = ("Sources", "App", "Widget", "Share")
CORE_ROOTS = ("Sources/LegadoCore",)
MAX_SWIFT_FILE_LINES = 800
UI_IMPORT = re.compile(r"(?m)^\s*(?:@\w+\s+)?import\s+(UIKit|SwiftUI|AppKit)\b")
LOG_CALL = re.compile(r"\b(?:print|debugPrint|NSLog)\s*\(")
UNSAFE_CALLS = {
    "force_try": re.compile(r"\btry!"),
    "force_cast": re.compile(r"\bas\s*!"),
    "fatal_error": re.compile(r"\bfatalError\s*\("),
}
TYPE_DECLARATION = re.compile(
    r"\b(?:actor|class|enum|protocol|struct)\s+(?!func\b|var\b|let\b)([A-Za-z_][A-Za-z0-9_]*)"
)
RAW_JSON_PARSE = re.compile(r"JSONSerialization\.jsonObject\s*\(\s*with\s*:")
SHAPE_VALIDATION = re.compile(r"\bas\s*\?|JSONDecoder|\bguard\b")
FORCED_SUBSCRIPT = re.compile(r"\[[^\]\n]+\]\s*!(?!=)")
PRIVATE_FUNCTION = re.compile(
    r"(?m)^\s*(?:private|fileprivate)\s+(?:(?:static|class)\s+)?func\s+([A-Za-z_][A-Za-z0-9_]*)\b"
)
STRING_LITERAL = re.compile(r'(?s)(?:#+)?""".*?"""(?:#+)?|(?:#+)?"(?:\\.|[^"\\])*"(?:#+)?')
RELIABILITY_CONTRACTS = {
    "Sources/LegadoCore/Http/HttpClient.swift": (
        ("request.timeoutInterval = timeout", "keep the caller-provided request timeout"),
    ),
    "Sources/LegadoCore/Engine/LegadoScriptEngine.swift": (
        ("timeout.isFinite", "reject invalid or unbounded script timeouts"),
        ("semaphore.wait(timeout: deadline)", "keep script admission bounded by its deadline"),
    ),
    "App/BackgroundTasksCoordinator.swift": (
        ("task.expirationHandler = { work.cancel() }", "cancel background work when iOS expires the task"),
    ),
}


def swift_files(root: Path, roots: tuple[str, ...] = SWIFT_ROOTS) -> list[Path]:
    result: list[Path] = []
    for relative in roots:
        base = root / relative
        if base.is_dir():
            result.extend(path for path in base.rglob("*.swift") if path.is_file())
    return sorted(result)


def code_mask(source: str) -> str:
    """Mask Swift comments and string bodies while preserving offsets and newlines."""
    chars = list(source)
    i = 0
    state = "code"
    block_depth = 0
    raw_hashes = 0
    quote_end = '"'
    while i < len(source):
        if state == "code":
            if source.startswith("//", i):
                chars[i : i + 2] = "  "
                i += 2
                state = "line_comment"
                continue
            if source.startswith("/*", i):
                chars[i : i + 2] = "  "
                i += 2
                state = "block_comment"
                block_depth = 1
                continue
            start = i
            while start < len(source) and source[start] == "#":
                start += 1
            if start < len(source) and source[start] == '"':
                raw_hashes = start - i
                triple = source.startswith('"""', start)
                quote_end = '"""' if triple else '"'
                end = start + len(quote_end)
                chars[i:end] = ["\n" if c == "\n" else " " for c in source[i:end]]
                i = end
                state = "string"
                continue
            i += 1
            continue

        if state == "line_comment":
            if source[i] == "\n":
                state = "code"
            else:
                chars[i] = " "
            i += 1
            continue

        if state == "block_comment":
            if source.startswith("/*", i):
                chars[i : i + 2] = "  "
                block_depth += 1
                i += 2
            elif source.startswith("*/", i):
                chars[i : i + 2] = "  "
                block_depth -= 1
                i += 2
                if block_depth == 0:
                    state = "code"
            else:
                if source[i] != "\n":
                    chars[i] = " "
                i += 1
            continue

        if state == "string":
            closing = quote_end + ("#" * raw_hashes)
            if source.startswith(closing, i):
                end = i + len(closing)
                chars[i:end] = ["\n" if c == "\n" else " " for c in source[i:end]]
                i = end
                state = "code"
                continue
            if raw_hashes == 0 and source[i] == "\\":
                end = min(i + 2, len(source))
                chars[i:end] = ["\n" if c == "\n" else " " for c in source[i:end]]
                i = end
                continue
            if source[i] != "\n":
                chars[i] = " "
            i += 1

    return "".join(chars)


def enclosing_block_end(masked: str, offset: int) -> int:
    """Return the end of the innermost Swift brace block containing offset."""
    stack: list[int] = []
    for index, character in enumerate(masked[:offset]):
        if character == "{":
            stack.append(index)
        elif character == "}" and stack:
            stack.pop()

    if not stack:
        return len(masked)

    depth = 0
    for index in range(stack[-1], len(masked)):
        if masked[index] == "{":
            depth += 1
        elif masked[index] == "}":
            depth -= 1
            if depth == 0:
                return index
    return len(masked)


def load_exemptions(root: Path) -> tuple[dict[str, Any], list[str]]:
    path = root / "scripts/quality-exemptions.json"
    if not path.is_file():
        return {}, ["scripts/quality-exemptions.json: missing; create an auditable exception file with reason and expiry."]
    try:
        parsed = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        return {}, [f"scripts/quality-exemptions.json: invalid JSON ({error}); repair the file before running the quality gate."]
    if not isinstance(parsed, dict):
        return {}, ["scripts/quality-exemptions.json: root must be an object; group entries by quality rule."]
    return parsed, []


def validate_exemption_entries(exemptions: dict[str, Any], today: date) -> list[str]:
    issues: list[str] = []
    for category, entries in exemptions.items():
        if not isinstance(entries, list):
            issues.append(f"scripts/quality-exemptions.json: '{category}' must be a list; group each exception under its rule.")
            continue
        seen: set[tuple[str, str]] = set()
        for entry in entries:
            if not isinstance(entry, dict):
                issues.append(f"scripts/quality-exemptions.json: every '{category}' entry must be an object with path, reason, and expiry.")
                continue
            path = entry.get("path")
            reason = entry.get("reason")
            expires = entry.get("expires")
            if not isinstance(path, str) or not path:
                issues.append(f"scripts/quality-exemptions.json: '{category}' entry needs a repository-relative path.")
            if not isinstance(reason, str) or not reason.strip():
                issues.append(f"scripts/quality-exemptions.json: {path or category} exception needs a specific reason; explain the debt and removal condition.")
            try:
                expiry = date.fromisoformat(expires)
            except (TypeError, ValueError):
                issues.append(f"scripts/quality-exemptions.json: {path or category} exception needs an ISO expiry date (YYYY-MM-DD).")
            else:
                if expiry <= today:
                    issues.append(f"scripts/quality-exemptions.json: {path or category} exception expired on {expiry}; remove the violation or review and renew its scope.")
            identity = (path or "", str(entry.get("module", entry.get("rule", category))))
            if identity in seen:
                issues.append(f"scripts/quality-exemptions.json: duplicate '{category}' exception for {identity[0]}; keep one auditable entry.")
            seen.add(identity)
    return issues


def _entries(exemptions: dict[str, Any], category: str) -> list[dict[str, Any]]:
    values = exemptions.get(category, [])
    return [entry for entry in values if isinstance(entry, dict)] if isinstance(values, list) else []


def _find(entries: list[dict[str, Any]], path: str, **keys: Any) -> dict[str, Any] | None:
    return next((entry for entry in entries if entry.get("path") == path and all(entry.get(k) == v for k, v in keys.items())), None)


def duplicate_private_helpers(files: list[Path], root: Path) -> list[tuple[str, str, str, int, int]]:
    """Find exact private helper bodies repeated across production files."""
    by_body: dict[str, list[tuple[str, str, int]]] = defaultdict(list)
    for path in files:
        relative = path.relative_to(root).as_posix()
        source = path.read_text(encoding="utf-8")
        masked = code_mask(source)
        for match in PRIVATE_FUNCTION.finditer(masked):
            opening = masked.find("{", match.end())
            if opening < 0:
                continue
            depth = 0
            closing = -1
            for index in range(opening, len(masked)):
                if masked[index] == "{":
                    depth += 1
                elif masked[index] == "}":
                    depth -= 1
                    if depth == 0:
                        closing = index + 1
                        break
            if closing < 0:
                continue
            body = re.sub(r"\s+", "", masked[opening:closing])
            literals = "\0".join(STRING_LITERAL.findall(source[opening:closing]))
            body = f"{body}\0{literals}"
            if len(body) < 24:
                continue
            line = masked.count("\n", 0, match.start()) + 1
            by_body[body].append((relative, match.group(1), line))

    duplicates: list[tuple[str, str, str, int, int]] = []
    for definitions in by_body.values():
        unique_paths = {definition[0] for definition in definitions}
        if len(unique_paths) < 2:
            continue
        for index, first in enumerate(definitions):
            for second in definitions[index + 1 :]:
                if first[0] == second[0]:
                    continue
                left, right = sorted((first[0], second[0]))
                helper = first[1] if first[1] == second[1] else f"{first[1]} / {second[1]}"
                left_line = first[2] if first[0] == left else second[2]
                right_line = second[2] if second[0] == right else first[2]
                duplicates.append((helper, left, right, left_line, right_line))
    return duplicates


def lint(root: Path, today: date | None = None) -> list[str]:
    today = today or date.today()
    issues: list[str] = []
    exemptions, load_issues = load_exemptions(root)
    issues.extend(load_issues)
    issues.extend(validate_exemption_entries(exemptions, today))
    files = swift_files(root)
    production = swift_files(root, PRODUCTION_ROOTS)
    core = swift_files(root, CORE_ROOTS)

    # T3: keep Swift type and schema declarations consistently UpperCamelCase.
    for path in files:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        for match in TYPE_DECLARATION.finditer(masked):
            name = match.group(1)
            if not re.fullmatch(r"[A-Z][A-Za-z0-9]*", name):
                line = masked.count("\n", 0, match.start()) + 1
                issues.append(
                    f"{relative}:{line}: T3 type '{name}' must use UpperCamelCase; rename the type and its references."
                )

    size_exemptions = _entries(exemptions, "file_sizes")
    seen_size_exemptions: set[str] = set()
    for path in files:
        relative = path.relative_to(root).as_posix()
        line_count = len(path.read_text(encoding="utf-8").splitlines())
        entry = _find(size_exemptions, relative)
        if line_count > MAX_SWIFT_FILE_LINES:
            if entry is None:
                issues.append(
                    f"{relative}: {line_count} Swift lines exceeds {MAX_SWIFT_FILE_LINES}; split by responsibility, then rerun scripts/ci.sh."
                )
            else:
                seen_size_exemptions.add(relative)
                ceiling = entry.get("max_lines")
                if not isinstance(ceiling, int) or ceiling < line_count:
                    issues.append(
                        f"{relative}: {line_count} lines exceeds its approved size ceiling {ceiling}; split the file or update the reviewed baseline with a reason and expiry."
                    )
        elif entry is not None:
            issues.append(
                f"scripts/quality-exemptions.json: {relative} is now within the {MAX_SWIFT_FILE_LINES}-line limit; remove its stale size exemption."
            )
    for entry in size_exemptions:
        relative = entry.get("path", "")
        if relative not in {path.relative_to(root).as_posix() for path in files}:
            issues.append(f"scripts/quality-exemptions.json: file-size exception target {relative!r} is missing; remove or correct the stale path.")

    import_exemptions = _entries(exemptions, "architectural_imports")
    observed_imports: Counter[tuple[str, str]] = Counter()
    for path in core:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        for match in UI_IMPORT.finditer(masked):
            module = match.group(1)
            key = (relative, module)
            observed_imports[key] += 1
            entry = _find(import_exemptions, relative, module=module)
            allowed = entry.get("count", 0) if entry else 0
            if observed_imports[key] > allowed:
                line = masked.count("\n", 0, match.start()) + 1
                issues.append(
                    f"{relative}:{line}: Core imports prohibited UI framework '{module}'; move platform code to an App adapter and expose a Core-safe interface."
                )
    for entry in import_exemptions:
        key = (entry.get("path", ""), entry.get("module", ""))
        observed = observed_imports[key]
        expected = entry.get("count", 0)
        if observed < expected:
            issues.append(f"scripts/quality-exemptions.json: stale {key[1]} import exception for {key[0]}; remove it after the import is gone.")
        elif observed > expected:
            issues.append(f"scripts/quality-exemptions.json: {key[0]} has {observed} {key[1]} imports but only {expected} are exempt; remove the extra import or add a reviewed exception.")

    log_exemptions = _entries(exemptions, "unstructured_logs")
    seen_logs: Counter[str] = Counter()
    for path in files:
        relative = path.relative_to(root).as_posix()
        content = path.read_text(encoding="utf-8")
        masked = code_mask(content)
        entry = _find(log_exemptions, relative)
        allowed = entry.get("count", 0) if entry else 0
        for match in LOG_CALL.finditer(masked):
            seen_logs[relative] += 1
            if seen_logs[relative] > allowed:
                line = masked.count("\n", 0, match.start()) + 1
                issues.append(
                    f"{relative}:{line}: unstructured log call; use a Logger with a static message and privacy-aware fields, or XCTest attachments in tests."
                )
    for entry in log_exemptions:
        relative = entry.get("path", "")
        actual = seen_logs[relative]
        expected = entry.get("count", 0)
        if actual < expected:
            issues.append(f"scripts/quality-exemptions.json: stale logging exception for {relative}; remove it after the calls are gone.")
        elif actual > expected:
            issues.append(f"scripts/quality-exemptions.json: {relative} contains {actual} unstructured logs but only {expected} are exempt; migrate the additional calls.")

    unsafe_exemptions = _entries(exemptions, "unsafe_calls")
    seen_unsafe: Counter[tuple[str, str]] = Counter()
    for path in production:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        for rule, pattern in UNSAFE_CALLS.items():
            entry = _find(unsafe_exemptions, relative, rule=rule)
            allowed = entry.get("count", 0) if entry else 0
            key = (relative, rule)
            for match in pattern.finditer(masked):
                seen_unsafe[key] += 1
                if seen_unsafe[key] > allowed:
                    line = masked.count("\n", 0, match.start()) + 1
                    issues.append(
                        f"{relative}:{line}: {rule.replace('_', ' ')} is prohibited; handle failure explicitly instead of forcing a value or terminating the process."
                    )
    for entry in unsafe_exemptions:
        key = (entry.get("path", ""), entry.get("rule", ""))
        actual = seen_unsafe[key]
        expected = entry.get("count", 0)
        if actual < expected:
            issues.append(f"scripts/quality-exemptions.json: stale {key[1]} exception for {key[0]}; remove it after the unsafe calls are gone.")
        elif actual > expected:
            issues.append(f"scripts/quality-exemptions.json: {key[0]} has {actual} {key[1]} calls but only {expected} are exempt; remove or explicitly review the new calls.")

    # T4: external JSON must be cast/decoded to a validated shape near its parse site.
    raw_parse_exemptions = _entries(exemptions, "untyped_json_parsing")
    seen_raw_parses: Counter[str] = Counter()
    for path in production:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        entry = _find(raw_parse_exemptions, relative)
        allowed = entry.get("count", 0) if entry else 0
        for match in RAW_JSON_PARSE.finditer(masked):
            boundary = enclosing_block_end(masked, match.start())
            if SHAPE_VALIDATION.search(masked[match.end() : boundary]):
                continue
            seen_raw_parses[relative] += 1
            if seen_raw_parses[relative] > allowed:
                line = masked.count("\n", 0, match.start()) + 1
                issues.append(
                    f"{relative}:{line}: T4 JSON input is not followed by an explicit shape check; decode a typed model or validate the container and fields at the boundary."
                )
    for entry in raw_parse_exemptions:
        relative = entry.get("path", "")
        actual = seen_raw_parses[relative]
        expected = entry.get("count", 0)
        if actual < expected:
            issues.append(f"scripts/quality-exemptions.json: stale untyped JSON parse exception for {relative}; remove it after adding shape validation.")
        elif actual > expected:
            issues.append(f"scripts/quality-exemptions.json: {relative} has {actual} untyped JSON parse sites but only {expected} are reviewed; decode a typed model or review the additional boundary.")

    # T5: dictionary/array subscript results must never be force-unwrapped.
    for path in production:
        relative = path.relative_to(root).as_posix()
        masked = code_mask(path.read_text(encoding="utf-8"))
        for match in FORCED_SUBSCRIPT.finditer(masked):
            line = masked.count("\n", 0, match.start()) + 1
            issues.append(
                f"{relative}:{line}: T5 forced subscript access bypasses shape validation; use a typed decode or guard the optional value and return a diagnostic error."
            )

    # T6: exact duplicate private helper bodies require a shared implementation or a dated exception.
    duplicate_exemptions = _entries(exemptions, "duplicate_helpers")
    actual_duplicate_pairs: set[tuple[str, str, str]] = set()
    for helper, left, right, left_line, right_line in duplicate_private_helpers(production, root):
        key = (helper, left, right)
        actual_duplicate_pairs.add(key)
        approved = any(
            entry.get("helper") == helper
            and entry.get("path") == left
            and entry.get("duplicate_with") == right
            for entry in duplicate_exemptions
        )
        if not approved:
            issues.append(
                f"{left}:{left_line} and {right}:{right_line}: T6 private helper '{helper}' has an identical body; extract one shared implementation or add a reviewed, expiring exception."
            )
    for entry in duplicate_exemptions:
        key = (entry.get("helper", ""), entry.get("path", ""), entry.get("duplicate_with", ""))
        if key not in actual_duplicate_pairs:
            issues.append(
                f"scripts/quality-exemptions.json: stale duplicate-helper exception for {key[1]} / {key[2]}; remove it after consolidating the helper."
            )

    # T8: preserve timeout, deadline, and background-expiration contracts at critical boundaries.
    for relative, contracts in RELIABILITY_CONTRACTS.items():
        path = root / relative
        if not path.is_file():
            issues.append(f"{relative}: T8 reliability contract file is missing; restore the boundary or update the architecture map and its tests.")
            continue
        masked = code_mask(path.read_text(encoding="utf-8"))
        for marker, repair in contracts:
            if marker not in masked:
                issues.append(
                    f"{relative}: T8 reliability contract '{marker}' is missing; {repair}, then update the focused regression test."
                )

    return issues


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT, help="repository root (used by isolated gate tests)")
    args = parser.parse_args()
    root = args.root.resolve()
    issues = lint(root)
    if issues:
        print("Quality gate failed:", file=sys.stderr)
        for issue in issues:
            print(f"- {issue}", file=sys.stderr)
        return 1
    print(f"Quality gate passed: {len(swift_files(root))} Swift files; T1-T6 and T8 naming, boundary, duplication, reliability, architecture, size, logging, and unsafe-call rules checked.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
