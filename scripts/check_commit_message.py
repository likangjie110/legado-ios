#!/usr/bin/env python3
"""Validate commit headers and the minimum change record required by this repo."""

from __future__ import annotations

import re
import sys
from pathlib import Path


HEADER = re.compile(
    r"^(?:feat|fix|chore|docs|refactor|test|perf|build|ci|revert|style)"
    r"(?:\([A-Za-z0-9][A-Za-z0-9._/-]*\))?: .+\S$"
)
STATUS = re.compile(r"^\[(?:已测试|未测试)\]$")
VALIDATION = re.compile(r"^(?:验证|Validation)[：:]\s*\S")


def validate(message: str) -> list[str]:
    lines = message.rstrip().splitlines()
    if not lines or not lines[0].strip():
        return ["commit message is empty; add a Conventional Commits header."]

    issues: list[str] = []
    if not HEADER.fullmatch(lines[0]):
        issues.append(
            "header must use '<type>(<scope>): <summary>' with a Conventional Commits type."
        )

    body = [line.strip() for line in lines[1:] if line.strip() and not line.lstrip().startswith("#")]
    if not body:
        issues.append("add a body explaining the change and its impact.")
        return issues

    if not any(STATUS.fullmatch(line) for line in body):
        issues.append("add a standalone [已测试] or [未测试] status line.")
    if not any(VALIDATION.match(line) for line in body):
        issues.append("add a '验证：<command or reason>' line.")
    if not any(not STATUS.fullmatch(line) and not VALIDATION.match(line) for line in body):
        issues.append("add at least one explanatory body line before the validation record.")
    return issues


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: check_commit_message.py <commit-message-file>", file=sys.stderr)
        return 2

    path = Path(sys.argv[1])
    try:
        message = path.read_text(encoding="utf-8")
    except OSError as error:
        print(f"Cannot read commit message: {error}", file=sys.stderr)
        return 2

    issues = validate(message)
    if issues:
        for issue in issues:
            print(f"ERROR: {issue}", file=sys.stderr)
        return 1

    print("Commit message check passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
