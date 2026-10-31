import contextlib
import io
import os
import re
import sys
import tempfile
import unittest
from datetime import date
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import docs_drift_report as report_module  # noqa: E402
from docs_drift_report import (  # noqa: E402
    EXIT_DRIFT,
    EXIT_OK,
    checker_fingerprint,
    escape_cell,
    main,
    render_report,
    split_issue,
)

REPO_ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = REPO_ROOT / ".github/workflows/docs-gardening.yml"

BROKEN_LINK = "docs/CI.md:12: broken Markdown link '../missing.md'; fix the target or restore the referenced file."
STALE_MODULE = (
    "docs/client_doc/01-sample.md: last source review was 61 days ago; "
    "recheck its claims and update the status date (limit 45 days)."
)


def run_main(arguments: list[str]) -> tuple[int, str]:
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        code = main(arguments)
    return code, buffer.getvalue()


class RenderReportTests(unittest.TestCase):
    def test_render_includes_findings_guidance_and_generator_metadata(self) -> None:
        report = render_report(
            [BROKEN_LINK, STALE_MODULE],
            generated_on=date(2026, 11, 2),
            checker="0123456789ab",
            commit="70812b6",
        )
        self.assertTrue(report.startswith(report_module.REPORT_MARKER))
        self.assertIn("- 生成日期：2026-11-02", report)
        self.assertIn("- 漂移条目：2", report)
        self.assertIn("`0123456789ab`", report)
        self.assertIn("`70812b6`", report)
        self.assertIn("broken Markdown link '../missing.md'", report)
        self.assertIn("fix the target or restore the referenced file.", report)
        self.assertIn("update the status date (limit 45 days).", report)
        self.assertIn("## 人工复核要求", report)
        self.assertIn("只报告漂移，不修改任何源码或文档", report)
        self.assertEqual(report.count("\n| 1 |"), 1)
        self.assertEqual(report.count("\n| 2 |"), 1)

    def test_render_refuses_empty_findings(self) -> None:
        with self.assertRaises(ValueError):
            render_report([], generated_on=date(2026, 11, 2), checker="abc", commit="abc")

    def test_render_includes_branch_when_given(self) -> None:
        report = render_report(
            [BROKEN_LINK],
            generated_on=date(2026, 11, 2),
            checker="abc",
            commit="abc",
            branch="docs/drift-report",
        )
        self.assertIn("- 报告分支：`docs/drift-report`", report)

    def test_split_issue_separates_location_problem_and_repair(self) -> None:
        self.assertEqual(
            split_issue(BROKEN_LINK),
            ("docs/CI.md:12", "broken Markdown link '../missing.md'", "fix the target or restore the referenced file."),
        )

    def test_split_issue_falls_back_to_default_repair(self) -> None:
        location, problem, repair = split_issue("ARCHITECTURE.md: required project map is missing")
        self.assertEqual(location, "ARCHITECTURE.md")
        self.assertEqual(problem, "required project map is missing")
        self.assertEqual(repair, report_module.DEFAULT_REPAIR)

    def test_split_issue_tolerates_text_without_location(self) -> None:
        location, problem, repair = split_issue("AGENTS.md exceeds 200 lines; trim it.")
        self.assertEqual(location, "")
        self.assertEqual(problem, "AGENTS.md exceeds 200 lines")
        self.assertEqual(repair, "trim it.")


class MarkdownEscapeTests(unittest.TestCase):
    def test_escape_cell_escapes_pipes_backslashes_and_angle_brackets(self) -> None:
        self.assertEqual(escape_cell("a|b"), "a\\|b")
        self.assertEqual(escape_cell("C:\\docs"), "C:\\\\docs")
        self.assertEqual(escape_cell("<script>alert(1)</script>"), "&lt;script&gt;alert(1)&lt;/script&gt;")

    def test_escape_cell_collapses_newlines_into_one_line(self) -> None:
        self.assertEqual(escape_cell("first\nsecond\tthird"), "first second third")

    def test_report_rows_keep_every_cell_inside_its_column(self) -> None:
        issue = "docs/a|b.md:12: link target a|b <b>bold</b>\nsecond line; fix\nthe | target."
        report = render_report([issue], generated_on=date(2026, 11, 2), checker="abc", commit="abc")
        row = next(line for line in report.splitlines() if line.startswith("| 1 |"))
        self.assertEqual(
            row,
            "| 1 | `docs/a\\|b.md:12` | link target a\\|b &lt;b&gt;bold&lt;/b&gt; second line "
            "| fix the \\| target. |",
        )
        self.assertNotIn("<b>", report)
        self.assertNotIn("\nsecond line", report)


class CommandLineTests(unittest.TestCase):
    def test_no_drift_exits_zero_and_writes_nothing(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "report.md"
            with mock.patch.object(report_module.check_docs, "lint", return_value=[]):
                code, stdout = run_main(["--root", temporary, "--output", str(output)])
            self.assertEqual(code, EXIT_OK)
            self.assertFalse(output.exists())
            self.assertIn("no drift report generated", stdout)
            self.assertNotIn("# 文档漂移报告", stdout)

    def test_dry_run_prints_report_and_writes_nothing(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            with mock.patch.object(report_module.check_docs, "lint", return_value=[BROKEN_LINK]):
                code, stdout = run_main(["--root", temporary, "--dry-run", "--today", "2026-11-02"])
            self.assertEqual(code, EXIT_DRIFT)
            self.assertIn("# 文档漂移报告", stdout)
            self.assertIn("broken Markdown link", stdout)
            self.assertIn("fix the target or restore the referenced file.", stdout)
            self.assertEqual(list(Path(temporary).rglob("*.md")), [])

    def test_output_writes_report_file_and_exits_with_drift_code(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "nested" / "report.md"
            with mock.patch.object(report_module.check_docs, "lint", return_value=[BROKEN_LINK, STALE_MODULE]):
                code, stdout = run_main(
                    ["--root", temporary, "--output", str(output), "--today", "2026-11-02", "--branch", "docs/drift-report"]
                )
            self.assertEqual(code, EXIT_DRIFT)
            written = output.read_text(encoding="utf-8")
            self.assertIn("broken Markdown link", written)
            self.assertIn("- 漂移条目：2", written)
            self.assertIn("`docs/drift-report`", written)
            self.assertTrue(written.endswith("\n"))
            self.assertIn("Report written to", stdout)

    def test_pinned_today_keeps_reports_reproducible(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            with mock.patch.object(report_module.check_docs, "lint", return_value=[BROKEN_LINK]):
                with mock.patch.object(report_module, "repository_commit", return_value="abc"):
                    code, stdout = run_main(["--root", temporary, "--dry-run", "--today", "2026-11-02"])
            self.assertEqual(code, EXIT_DRIFT)
            self.assertEqual(
                stdout,
                render_report(
                    [BROKEN_LINK],
                    generated_on=date(2026, 11, 2),
                    checker=checker_fingerprint(
                        (report_module.SCRIPTS_DIR / "check_docs.py").read_text(encoding="utf-8")
                    ),
                    commit="abc",
                )
                + "\nDocumentation drift: 1 issue(s). Dry run; nothing written.\n",
            )

    def test_dry_run_and_output_are_mutually_exclusive(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "report.md"
            with self.assertRaises(SystemExit) as raised:
                with contextlib.redirect_stderr(io.StringIO()):
                    main(["--root", temporary, "--dry-run", "--output", str(output)])
            # argparse 的参数错误固定以 2 退出。
            self.assertEqual(raised.exception.code, 2)
            self.assertFalse(output.exists())

    def test_destination_is_required(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaises(SystemExit) as raised:
                with contextlib.redirect_stderr(io.StringIO()):
                    main(["--root", temporary])
            self.assertEqual(raised.exception.code, 2)

    def test_relative_output_path_resolves_against_the_working_directory(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            working = Path(temporary)
            previous = Path.cwd()
            try:
                os.chdir(working)
                with mock.patch.object(report_module.check_docs, "lint", return_value=[BROKEN_LINK]):
                    code, _ = run_main(["--root", temporary, "--output", "reports/drift.md", "--today", "2026-11-02"])
            finally:
                os.chdir(previous)
            self.assertEqual(code, EXIT_DRIFT)
            self.assertTrue((working / "reports/drift.md").is_file())

    def test_checker_fingerprint_tracks_source_text(self) -> None:
        self.assertEqual(checker_fingerprint("abc"), checker_fingerprint("abc"))
        self.assertNotEqual(checker_fingerprint("abc"), checker_fingerprint("abd"))
        self.assertEqual(len(checker_fingerprint("abc")), 12)


class WorkflowContractTests(unittest.TestCase):
    def setUp(self) -> None:
        self.workflow = WORKFLOW.read_text(encoding="utf-8")

    def test_workflow_grants_content_and_pull_request_write(self) -> None:
        permissions = re.search(r"(?ms)^permissions:\n((?:  \S+: \S+\n)+)", self.workflow)
        self.assertIsNotNone(permissions, "docs-gardening.yml must declare a permissions block")
        self.assertIn("contents: write", permissions.group(1))
        self.assertIn("pull-requests: write", permissions.group(1))

    def test_workflow_keeps_weekly_schedule_and_manual_dispatch(self) -> None:
        self.assertIn("schedule:", self.workflow)
        self.assertIn("cron:", self.workflow)
        self.assertIn("workflow_dispatch:", self.workflow)

    def test_workflow_creates_only_draft_pull_requests_on_a_fixed_branch(self) -> None:
        self.assertIn("gh pr create --draft", self.workflow)
        self.assertIn("gh pr edit", self.workflow)
        self.assertIn("DRIFT_BRANCH: docs/drift-report", self.workflow)
        self.assertIn("--head \"$DRIFT_BRANCH\"", self.workflow)

    def test_workflow_skips_branch_and_pull_request_without_drift(self) -> None:
        only_on_drift = re.findall(r"(?m)^\s*if: steps\.drift\.outputs\.drift == 'true'\s*$", self.workflow)
        self.assertEqual(len(only_on_drift), 2)
        self.assertIn("steps.drift.outputs.drift == 'true' && steps.publish.outputs.changed == 'true'", self.workflow)

    def test_workflow_only_stages_the_report_file(self) -> None:
        self.assertIn('git add -- "$DRIFT_REPORT_PATH"', self.workflow)
        self.assertIn('git diff --cached --name-only', self.workflow)
        self.assertIn("docs_drift_report.py", self.workflow)


if __name__ == "__main__":
    unittest.main()
