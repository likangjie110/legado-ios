import contextlib
import io
import sys
import tempfile
import unittest
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_docs import freshness_issues, lint, main  # noqa: E402


class CheckDocsTests(unittest.TestCase):
    def make_repo(self, root: Path) -> None:
        (root / "docs/design-docs").mkdir(parents=True)
        (root / "docs/product-specs").mkdir(parents=True)
        (root / "docs/client_doc").mkdir(parents=True)
        (root / "docs/exec-plans/completed").mkdir(parents=True)

        (root / "AGENTS.md").write_text(
            "# Agents\n## 从这里开始\n## 常用命令\n## 代码地图\n"
            "## 必须保持的不变量\n## 文档和计划\n",
            encoding="utf-8",
        )
        (root / "ARCHITECTURE.md").write_text(
            "# Architecture\n## Product and build shape\n## Dependency direction\n"
            "## Core domains\n## Reader pagination seam\n## Verification map\n",
            encoding="utf-8",
        )
        (root / "docs/index.md").write_text(
            "# Docs\n## Agent and architecture entry points\n[Agent](../AGENTS.md)\n"
            "[Architecture](../ARCHITECTURE.md)\n[Design](design-docs/index.md)\n"
            "[Product](product-specs/index.md)\n[CI](CI.md)\n[Quality](QUALITY_SCORE.md)\n"
            "## Current execution and engineering references\n[Testing](testing.md)\n"
            "[Modules](client_doc/INDEX.md)\n[Plan](exec-plans/completed/harness-migration-2026-10-31.md)\n"
            "[Debt](exec-plans/tech-debt-tracker.md)\n"
            "[Rules](exec-plans/completed/harness-2026-10-31.md)\n## Current module documentation\n"
            "## Planning and historical records\n",
            encoding="utf-8",
        )
        (root / "docs/design-docs/index.md").write_text(
            "# Design documents\n[Beliefs](core-beliefs.md)\n", encoding="utf-8"
        )
        (root / "docs/design-docs/core-beliefs.md").write_text("# Core beliefs\n", encoding="utf-8")
        (root / "docs/product-specs/index.md").write_text("# Product specifications\n", encoding="utf-8")
        (root / "docs/CI.md").write_text(
            "# CI\n## 框架判定\n## 现有 CI 现状\n## 发布链路\n"
            "## 交互确认记录\n## 当前可复现的本地验证\n",
            encoding="utf-8",
        )
        (root / "docs/QUALITY_SCORE.md").write_text(
            "# Quality\n## Rubric\n## Current baseline\n## Recalculation\n", encoding="utf-8"
        )
        (root / "docs/testing.md").write_text(
            "# Testing\n## Core\n## App、Widget、Share 与 UI\n## 文档检查\n",
            encoding="utf-8",
        )
        (root / "docs/client_doc/INDEX.md").write_text(
            "# Module index\n## 阅读顺序\n## 与 docs/ 其他文档的关系\n", encoding="utf-8"
        )
        (root / "docs/exec-plans/completed/harness-migration-2026-10-31.md").write_text(
            "# Plan\n## 项目概况\n## 现状诊断\n## 改造批次划分\n"
            "## 五阶段任务拆解\n## 进度与决策日志\n",
            encoding="utf-8",
        )
        (root / "docs/exec-plans/completed/harness-2026-10-31.md").write_text(
            "# Harness rules archive\n"
            "> 一次性施工图，已竣工归档。常驻规范见 AGENTS.md / core-beliefs.md / ARCHITECTURE.md。\n",
            encoding="utf-8",
        )
        (root / "docs/exec-plans/tech-debt-tracker.md").write_text(
            "# Debt\n## 条目详情\n", encoding="utf-8"
        )

    def test_passes_when_index_links_and_source_anchors_resolve(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources").mkdir()
            (root / "Sources/Thing.swift").write_text("one\ntwo\n", encoding="utf-8")
            (root / "ARCHITECTURE.md").write_text(
                "# Architecture\n## Product and build shape\n## Dependency direction\n"
                "## Core domains\n## Reader pagination seam\n## Verification map\n"
                "[Agent map](AGENTS.md) `Sources/Thing.swift:1-2`\n",
                encoding="utf-8",
            )

            self.assertEqual(lint(root, today=date(2026, 10, 31)), [])

    def test_reports_broken_link_and_out_of_range_anchor(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources").mkdir()
            (root / "Sources/Thing.swift").write_text("one\n", encoding="utf-8")
            (root / "ARCHITECTURE.md").write_text(
                "# Architecture\n## Product and build shape\n## Dependency direction\n"
                "## Core domains\n## Reader pagination seam\n## Verification map\n"
                "[Missing](missing.md) `Sources/Thing.swift:3`\n",
                encoding="utf-8",
            )

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("broken Markdown link" in issue for issue in issues))
            self.assertTrue(any("outside 1-1" in issue for issue in issues))

    def test_link_text_in_inline_code_is_still_checked(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "ARCHITECTURE.md").write_text(
                "# Architecture\n## Product and build shape\n## Dependency direction\n"
                "## Core domains\n## Reader pagination seam\n## Verification map\n"
                "[`missing.md`](missing.md)\n",
                encoding="utf-8",
            )

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("broken Markdown link 'missing.md'" in issue for issue in issues))

    def test_example_links_inside_inline_code_are_ignored(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "ARCHITECTURE.md").write_text(
                "# Architecture\n## Product and build shape\n## Dependency direction\n"
                "## Core domains\n## Reader pagination seam\n## Verification map\n"
                "示例写法：`[x](missing.md)`\n",
                encoding="utf-8",
            )

            issues = lint(root, today=date(2026, 10, 31))

            self.assertFalse(any("broken Markdown link" in issue for issue in issues), issues)

    def test_reports_missing_source_anchor_target(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "ARCHITECTURE.md").write_text(
                "# Architecture\n## Product and build shape\n## Dependency direction\n"
                "## Core domains\n## Reader pagination seam\n## Verification map\n"
                "`Sources/Missing.swift:10`\n",
                encoding="utf-8",
            )

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("source anchor target" in issue and "is missing" in issue for issue in issues))

    def test_reports_missing_required_section(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "docs/CI.md").write_text("# CI\n## 框架判定\n", encoding="utf-8")

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("missing required section '发布链路'" in issue for issue in issues))

    def test_reports_stale_module_review_date(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "docs/client_doc/01-sample.md").write_text(
                "# Sample\n> 状态：已核实（2026-08-01，基于源码）\n[Module index](INDEX.md)\n",
                encoding="utf-8",
            )
            index = root / "docs/client_doc/INDEX.md"
            index.write_text(index.read_text(encoding="utf-8") + "[Sample](01-sample.md)\n", encoding="utf-8")
            root_index = root / "docs/index.md"
            root_index.write_text(root_index.read_text(encoding="utf-8") + "[Modules](client_doc/INDEX.md)\n", encoding="utf-8")

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("last source review" in issue and "01-sample.md" in issue for issue in issues))

    def test_freshness_is_reported_warnings_while_structural_lint_stays_blocking(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "docs/client_doc/01-sample.md").write_text(
                "# Sample\n> 状态：已核实（2026-08-01，基于源码）\n[Module index](INDEX.md)\n",
                encoding="utf-8",
            )
            index = root / "docs/client_doc/INDEX.md"
            index.write_text(index.read_text(encoding="utf-8") + "[Sample](01-sample.md)\n", encoding="utf-8")
            root_index = root / "docs/index.md"
            root_index.write_text(root_index.read_text(encoding="utf-8") + "[Modules](client_doc/INDEX.md)\n", encoding="utf-8")

            self.assertEqual(lint(root, today=date(2026, 10, 31), include_freshness=False), [])
            warnings = freshness_issues(root, today=date(2026, 10, 31))
            self.assertTrue(any("last source review" in issue and "01-sample.md" in issue for issue in warnings))

    def test_cli_exits_zero_when_only_freshness_warnings_remain(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "docs/client_doc/01-sample.md").write_text(
                "# Sample\n> 状态：已核实（2026-08-01，基于源码）\n[Module index](INDEX.md)\n",
                encoding="utf-8",
            )
            index = root / "docs/client_doc/INDEX.md"
            index.write_text(index.read_text(encoding="utf-8") + "[Sample](01-sample.md)\n", encoding="utf-8")
            root_index = root / "docs/index.md"
            root_index.write_text(root_index.read_text(encoding="utf-8") + "[Modules](client_doc/INDEX.md)\n", encoding="utf-8")

            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                code = main(root=root, today=date(2026, 10, 31))

            self.assertEqual(code, 0)
            self.assertIn("WARNING: docs/client_doc/01-sample.md", output.getvalue())
            self.assertIn("left to docs-gardening", output.getvalue())

    def test_cli_stays_failing_for_structural_docs_errors(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "ARCHITECTURE.md").write_text(
                "# Architecture\n## Product and build shape\n## Dependency direction\n"
                "## Core domains\n## Reader pagination seam\n## Verification map\n"
                "[Missing](missing.md)\n",
                encoding="utf-8",
            )

            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                code = main(root=root, today=date(2026, 10, 31))

            self.assertEqual(code, 1)
            self.assertIn("ERROR: ARCHITECTURE.md:", output.getvalue())
            self.assertIn("broken Markdown link 'missing.md'", output.getvalue())

    def test_reports_markdown_file_missing_from_index_tree(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "docs/unlisted.md").write_text("# Unlisted\n", encoding="utf-8")

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("docs/unlisted.md is not reachable" in issue for issue in issues))

    def test_rejects_agent_map_over_200_lines(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "AGENTS.md").write_text(
                "# Agent map\n## 从这里开始\n## 常用命令\n## 代码地图\n"
                "## 必须保持的不变量\n## 文档和计划\n" + "line\n" * 201,
                encoding="utf-8",
            )

            self.assertTrue(any("exceeds 200 lines" in issue for issue in lint(root, today=date(2026, 10, 31))))

    def test_requires_archive_notice(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            archive = root / "docs/exec-plans/completed/harness-2026-10-31.md"
            archive.write_text("# Harness rules archive\n", encoding="utf-8")

            issues = lint(root, today=date(2026, 10, 31))

            self.assertTrue(any("missing the required archive notice" in issue for issue in issues))


if __name__ == "__main__":
    unittest.main()
