from __future__ import annotations

import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_metrics  # noqa: E402

TODAY = date(2026, 11, 1)
FUTURE = "2027-06-30"
PAST = "2026-01-31"
EMPTY_EXEMPTIONS = {"function_length": [], "cyclomatic_complexity": [], "duplicate_windows": []}

CLEAN_SOURCE = """import Foundation

enum Widget {
    private let identifier: String

    init(identifier: String) {
        self.identifier = identifier
    }

    static func label(for value: Int) -> String {
        guard value >= 0 else { return "negative" }
        if value == 0 {
            return "zero"
        }
        return "value \\(value)"
    }
}
"""

DUPLICATED_BODY = """enum {name} {{
    static func normalize(_ title: String) -> String {{
        let trimmedText = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let loweredText = trimmedText.lowercased()
        let splitTokens = loweredText.split(separator: " ")
        let keptTokens = splitTokens.filter {{ !$0.isEmpty }}
        let joinedText = keptTokens.joined(separator: " ")
        let upperText = joinedText.uppercased()
        let finalText = upperText.replacingOccurrences(of: "  ", with: " ")
        return finalText.isEmpty ? title : finalText
    }}
}}
"""


def long_function(lines: int) -> str:
    body = "\n".join(f"        let value{index} = {index} * 2" for index in range(lines - 3))
    return f"""import Foundation

enum LongFunctions {{
    static func oversized() -> Int {{
{body}
        return 0
    }}
}}
"""


def branchy_function(branches: int) -> str:
    body = "\n".join(f"        if input > {index} && input % {index + 2} == 0 {{ total += 1 }}" for index in range(branches))
    return f"""import Foundation

enum BranchyFunctions {{
    static func tangled(input: Int) -> Int {{
        var total = 0
{body}
        return total
    }}
}}
"""


def write_files(root: Path, files: dict[str, str]) -> None:
    for relative, content in files.items():
        path = root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")


def make_repo(root: Path, files: dict[str, str], exemptions: dict | None = None) -> None:
    write_files(root, files)
    (root / "scripts").mkdir(parents=True, exist_ok=True)
    (root / "scripts/metrics-exemptions.json").write_text(
        json.dumps(exemptions if exemptions is not None else EMPTY_EXEMPTIONS), encoding="utf-8"
    )
    with redirect_stdout(io.StringIO()):
        exit_code = check_metrics.write_baseline(root, accept_duplication_growth=False, today=TODAY)
    if exit_code != 0:
        raise AssertionError("baseline generation refused the fixture repository")


def run_lint(root: Path) -> list[str]:
    return check_metrics.lint(root, today=TODAY)


class CheckMetricsTests(unittest.TestCase):
    def test_accepts_repository_snapshot_within_budgets(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_repo(
                root,
                {
                    "Sources/LegadoCore/Widget.swift": CLEAN_SOURCE,
                    "Tests/LegadoCoreTests/WidgetTests.swift": "import Testing\n\nstruct WidgetTests {\n    // 断言写在真实测试目标里，此处只验证扫描覆盖 Tests 目录。\n}\n",
                },
            )
            self.assertEqual(run_lint(root), [])

    def test_rejects_overlong_function_with_split_guidance(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE})
            write_files(root, {"Sources/LegadoCore/Oversized.swift": long_function(140)})
            issues = run_lint(root)
            self.assertTrue(
                any("function 'oversized'" in issue and "budget 120" in issue and "extract cohesive steps" in issue for issue in issues),
                issues,
            )

    def test_rejects_high_complexity_function_with_split_guidance(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE})
            write_files(root, {"Sources/LegadoCore/Branchy.swift": branchy_function(12)})
            issues = run_lint(root)
            self.assertTrue(
                any("function 'tangled'" in issue and "cyclomatic complexity" in issue and "budget 20" in issue for issue in issues),
                issues,
            )

    def test_accepts_documented_non_expired_function_exception(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            exemptions = {
                "function_length": [
                    {
                        "path": "Sources/LegadoCore/Oversized.swift",
                        "function": "oversized",
                        "lines": 140,
                        "reason": "Port of an Android helper that is split in the next refactor.",
                        "expires": FUTURE,
                    }
                ],
                "cyclomatic_complexity": [],
                "duplicate_windows": [],
            }
            make_repo(root, {"Sources/LegadoCore/Oversized.swift": long_function(140)}, exemptions)
            self.assertEqual(run_lint(root), [])

    def test_rejects_expired_function_exception(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            exemptions = {
                "function_length": [
                    {
                        "path": "Sources/LegadoCore/Oversized.swift",
                        "function": "oversized",
                        "lines": 140,
                        "reason": "Port of an Android helper that is split in the next refactor.",
                        "expires": PAST,
                    }
                ],
                "cyclomatic_complexity": [],
                "duplicate_windows": [],
            }
            make_repo(root, {"Sources/LegadoCore/Oversized.swift": long_function(140)}, exemptions)
            self.assertTrue(any("exception expired" in issue for issue in run_lint(root)))

    def test_rejects_function_growth_beyond_its_exception(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            exemptions = {
                "function_length": [
                    {
                        "path": "Sources/LegadoCore/Oversized.swift",
                        "function": "oversized",
                        "lines": 130,
                        "reason": "Reviewed at 130 lines; further growth must be split.",
                        "expires": FUTURE,
                    }
                ],
                "cyclomatic_complexity": [],
                "duplicate_windows": [],
            }
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE}, exemptions)
            write_files(root, {"Sources/LegadoCore/Oversized.swift": long_function(140)})
            self.assertTrue(
                any("grew to" in issue and "only 130 is exempt" in issue for issue in run_lint(root)),
                run_lint(root),
            )

    def test_rejects_stale_exception_after_the_function_shrinks(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            exemptions = {
                "function_length": [
                    {
                        "path": "Sources/LegadoCore/Widget.swift",
                        "function": "label",
                        "lines": 40,
                        "reason": "Kept while the label wording lived in one place.",
                        "expires": FUTURE,
                    }
                ],
                "cyclomatic_complexity": [],
                "duplicate_windows": [],
            }
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE}, exemptions)
            self.assertTrue(any("stale function_length exception" in issue for issue in run_lint(root)))

    def test_rejects_cross_file_duplicate_windows(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE})
            write_files(
                root,
                {
                    "Sources/LegadoCore/CopyOne.swift": DUPLICATED_BODY.format(name="CopyOne"),
                    "Sources/LegadoCore/CopyTwo.swift": DUPLICATED_BODY.format(name="CopyTwo"),
                },
            )
            issues = run_lint(root)
            self.assertTrue(any("duplicated 5-line windows" in issue for issue in issues), issues)
            self.assertTrue(any("budget of 0" in issue and "extract a shared helper" in issue for issue in issues), issues)

    def test_exempted_file_pair_is_excluded_from_the_duplication_budget(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            exemptions = {
                "function_length": [],
                "cyclomatic_complexity": [],
                "duplicate_windows": [
                    {
                        "path": "Sources/LegadoCore/CopyOne.swift",
                        "duplicate_with": "Sources/LegadoCore/CopyTwo.swift",
                        "windows": 10,
                        "reason": "The two files are frozen Android-compatible fixtures.",
                        "expires": FUTURE,
                    }
                ],
            }
            make_repo(
                root,
                {
                    "Sources/LegadoCore/Widget.swift": CLEAN_SOURCE,
                    "Sources/LegadoCore/CopyOne.swift": DUPLICATED_BODY.format(name="CopyOne"),
                    "Sources/LegadoCore/CopyTwo.swift": DUPLICATED_BODY.format(name="CopyTwo"),
                },
                exemptions,
            )
            self.assertEqual(run_lint(root), [])

    def test_write_baseline_refuses_unreviewed_duplication_growth(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE})
            write_files(
                root,
                {
                    "Sources/LegadoCore/CopyOne.swift": DUPLICATED_BODY.format(name="CopyOne"),
                    "Sources/LegadoCore/CopyTwo.swift": DUPLICATED_BODY.format(name="CopyTwo"),
                },
            )
            with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
                refused = check_metrics.write_baseline(root, accept_duplication_growth=False, today=TODAY)
            self.assertEqual(refused, 1)
            with redirect_stdout(io.StringIO()):
                accepted = check_metrics.write_baseline(root, accept_duplication_growth=True, today=TODAY)
            self.assertEqual(accepted, 0)
            baseline = json.loads((root / "scripts/metrics-baseline.json").read_text(encoding="utf-8"))
            self.assertGreater(baseline["duplicate_window_budget"], 0)

    def test_rejects_missing_baseline_with_regeneration_step(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            make_repo(root, {"Sources/LegadoCore/Widget.swift": CLEAN_SOURCE})
            (root / "scripts/metrics-baseline.json").unlink()
            self.assertTrue(any("--write-baseline" in issue for issue in run_lint(root)))

    def test_complexity_counts_branch_tokens_and_nesting_depth(self) -> None:
        masked = check_metrics.code_mask(
            """enum Sample {
    func decide() {
        guard true else { return }
        if first && second || third ?? fallback {
            for item in items {
                switch item {
                case .one: break
                default: break
                }
            }
        }
        do { try risky() } catch { }
    }
}
"""
        )
        functions = check_metrics.measure_functions("Sources/Sample.swift", masked)
        self.assertEqual([function["name"] for function in functions], ["decide"])
        # 1 + guard + if + && + || + ?? + for + case + catch（switch 的 default 不计）
        self.assertEqual(functions[0]["complexity"], 9)
        self.assertEqual(functions[0]["depth"], 4)

    def test_initializer_call_is_not_treated_as_a_declaration(self) -> None:
        masked = check_metrics.code_mask(
            """enum Sample {
    static func make() -> Tag {
        let tag = Tag.init(identifier: "a")
        return tag
    }
}
"""
        )
        functions = check_metrics.measure_functions("Sources/Sample.swift", masked)
        self.assertEqual([function["name"] for function in functions], ["make"])


if __name__ == "__main__":
    unittest.main()
