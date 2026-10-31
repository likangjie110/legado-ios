#!/usr/bin/env python3
"""Strictly lint changed Swift files with the repository's selected Xcode toolchain."""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def changed_swift_files(root: Path) -> list[Path]:
    base = os.environ.get("CI_DIFF_BASE", "").strip()
    if base and set(base) == {"0"}:
        base = ""
    if base:
        diff = subprocess.run(
            ["git", "diff", "--name-only", "-z", "--diff-filter=ACMR", base, "HEAD"],
            cwd=root,
            check=True,
            capture_output=True,
        ).stdout
    else:
        diff = subprocess.run(
            ["git", "diff", "--name-only", "-z", "--diff-filter=ACMR", "HEAD"],
            cwd=root,
            check=True,
            capture_output=True,
        ).stdout
    working_tree = subprocess.run(
        ["git", "diff", "--name-only", "-z", "--diff-filter=ACMR", "HEAD"],
        cwd=root,
        check=True,
        capture_output=True,
    ).stdout
    untracked = subprocess.run(
        ["git", "ls-files", "--others", "--exclude-standard", "-z", "--", "*.swift"],
        cwd=root,
        check=True,
        capture_output=True,
    ).stdout
    paths = {
        Path(name.decode("utf-8"))
        for output in (diff, working_tree, untracked)
        for name in output.split(b"\0")
        if name
    }
    return sorted(root / path for path in paths if path.suffix == ".swift" and (root / path).is_file())


def main() -> int:
    try:
        files = changed_swift_files(ROOT)
    except subprocess.CalledProcessError as error:
        print(f"Swift format check could not read the Git diff: {error}; repair Git history or unset CI_DIFF_BASE.", file=sys.stderr)
        return 2
    if not files:
        print("Swift format check skipped: no changed Swift files.")
        return 0
    command = [
        "xcrun",
        "swift-format",
        "lint",
        "--strict",
        "--configuration",
        str(ROOT / ".swift-format"),
        *map(str, files),
    ]
    result = subprocess.run(command, cwd=ROOT)
    if result.returncode:
        print("Format changed Swift files with `xcrun swift-format format --in-place --configuration .swift-format <file>`.", file=sys.stderr)
    else:
        print(f"Swift format check passed ({len(files)} changed file(s)).")
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
