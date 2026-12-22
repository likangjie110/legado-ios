#!/usr/bin/env python3
"""Check Markdown links, index reachability, required sections, freshness, and anchors."""

from __future__ import annotations

import re
import sys
from collections import deque
from datetime import date
from pathlib import Path
from urllib.parse import unquote, urlsplit


FENCED_BLOCK = re.compile(r"(?ms)^```[^\n]*\n.*?^```[ \t]*$")
INLINE_CODE = re.compile(r"(?<!`)`+[^`\n]*`+(?!`)")
MARKDOWN_LINK = re.compile(r"!?\[[^\]]+\]\(([^)\n]+)\)")
SOURCE_ANCHOR = re.compile(
    r"(?P<path>(?:[\w.+-]+/)*[\w.+-]+\.(?:swift|md|sql|yml|yaml|plist|json|strings|sh|py|entitlements)):(?P<start>\d+)(?:-(?P<end>\d+))?"
)
MAX_MODULE_DOC_AGE_DAYS = 45
ARCHIVE_NOTICE = (
    "> 一次性施工图，已竣工归档。常驻规范见 AGENTS.md / core-beliefs.md / ARCHITECTURE.md。"
)

REQUIRED_HEADINGS = {
    "AGENTS.md": ("从这里开始", "常用命令", "代码地图", "必须保持的不变量", "文档和计划"),
    "ARCHITECTURE.md": (
        "Product and build shape",
        "Dependency direction",
        "Core domains",
        "Reader pagination seam",
        "Verification map",
    ),
    "docs/index.md": (
        "Agent and architecture entry points",
        "Current execution and engineering references",
        "Current module documentation",
        "Planning and historical records",
    ),
    "docs/design-docs/index.md": ("Design documents",),
    "docs/design-docs/core-beliefs.md": ("Core beliefs",),
    "docs/product-specs/index.md": ("Product specifications",),
    "docs/CI.md": (
        "框架判定",
        "现有 CI 现状",
        "发布链路",
        "交互确认记录",
        "当前可复现的本地验证",
    ),
    "docs/QUALITY_SCORE.md": ("Rubric", "Current baseline", "Recalculation"),
    "docs/testing.md": ("Core", "App、Widget、Share 与 UI", "文档检查"),
    "docs/client_doc/INDEX.md": ("阅读顺序", "与 docs/ 其他文档的关系"),
    "docs/exec-plans/completed/harness-migration-2026-10-31.md": (
        "项目概况",
        "现状诊断",
        "改造批次划分",
        "五阶段任务拆解",
        "进度与决策日志",
    ),
    "docs/exec-plans/tech-debt-tracker.md": ("条目详情",),
}


def markdown_files(root: Path) -> list[Path]:
    files = list(root.glob("*.md"))
    files.extend((root / "docs").rglob("*.md"))
    return sorted(path for path in files if path.is_file())


def should_check_anchors(path: Path, root: Path) -> bool:
    relative = path.relative_to(root).as_posix()
    return (
        relative in {
            "AGENTS.md",
            "ARCHITECTURE.md",
            "README.md",
            "docs/CI.md",
            "docs/QUALITY_SCORE.md",
            "docs/testing.md",
        }
        or relative.startswith("docs/client_doc/")
        or relative.startswith("docs/design-docs/")
        or relative.startswith("docs/exec-plans/active/")
    )


def link_path(markdown_path: Path, raw_target: str) -> Path | None:
    target = raw_target.strip()
    if target.startswith("<") and ">" in target:
        target = target[1 : target.index(">")]
    else:
        target = target.split(None, 1)[0]

    parsed = urlsplit(target)
    if parsed.scheme or parsed.netloc:
        return None

    relative = unquote(parsed.path)
    return (markdown_path.parent / relative).resolve() if relative else markdown_path.resolve()


def prose_text(content: str) -> str:
    return FENCED_BLOCK.sub("", content)


def link_text(content: str) -> str:
    # 行内代码替换为等长空格而不是删除：
    # 1) 链接文字本身是行内代码（`[`a.md`](b.md)`）时仍能匹配到目标地址；
    # 2) 行内代码里写的示例链接不会进入断链检查。
    return INLINE_CODE.sub(lambda match: " " * len(match.group(0)), prose_text(content))


def heading_names(content: str) -> set[str]:
    headings: set[str] = set()
    for match in re.finditer(r"(?m)^#{1,6}\s+(.+?)\s*#*\s*$", prose_text(content)):
        heading = re.sub(r"^\d+(?:\.\d+)*[.、 ]+", "", match.group(1).strip())
        headings.add(heading)
    return headings


def freshness_issues(root: Path, today: date | None = None) -> list[str]:
    """Report module documents whose dated source review exceeds the freshness limit."""
    today = today or date.today()
    issues: list[str] = []
    module_docs = sorted((root / "docs/client_doc").glob("[0-9][0-9]-*.md"))
    for path in module_docs:
        relative = path.relative_to(root).as_posix()
        status = next((line for line in path.read_text(encoding="utf-8").splitlines()[:8] if line.startswith("> 状态：")), "")
        date_match = re.search(r"\b(20\d{2}-\d{2}-\d{2})\b", status)
        if not date_match:
            issues.append(f"{relative}: add a dated '> 状态：' line in the opening block so current-state claims can be refreshed.")
            continue
        try:
            verified = date.fromisoformat(date_match.group(1))
        except ValueError:
            issues.append(f"{relative}: status date is invalid; use YYYY-MM-DD.")
            continue
        age = (today - verified).days
        if age < 0:
            issues.append(f"{relative}: status date {verified} is in the future; correct it to the source review date.")
        elif age > MAX_MODULE_DOC_AGE_DAYS:
            issues.append(
                f"{relative}: last source review was {age} days ago; recheck its claims and update the status date (limit {MAX_MODULE_DOC_AGE_DAYS} days)."
            )
    return issues


def lint(root: Path, today: date | None = None, *, include_freshness: bool = True) -> list[str]:
    today = today or date.today()
    issues: list[str] = []
    files = markdown_files(root)
    file_set = {path.resolve() for path in files}
    contents = {path.resolve(): path.read_text(encoding="utf-8") for path in files}
    source_files: list[Path] = []
    for relative in ("Sources", "App", "Share", "Widget", "Tests", "docs"):
        base = root / relative
        if base.is_dir():
            source_files.extend(path for path in base.rglob("*") if path.is_file())
    source_files.extend(path for path in root.iterdir() if path.is_file())
    by_basename: dict[str, list[Path]] = {}
    for source in source_files:
        by_basename.setdefault(source.name, []).append(source.resolve())

    agents = root / "AGENTS.md"
    if not agents.is_file():
        issues.append("AGENTS.md: missing project entry map; add it at the repository root.")
    elif len(agents.read_text(encoding="utf-8").splitlines()) > 200:
        issues.append("AGENTS.md: exceeds 200 lines; move reference detail to linked documents.")

    required_files = (
        "ARCHITECTURE.md",
        "docs/index.md",
        "docs/design-docs/index.md",
        "docs/QUALITY_SCORE.md",
        "docs/CI.md",
    )
    for relative in required_files:
        if not (root / relative).is_file():
            issues.append(f"{relative}: required project map is missing; create it and link it from AGENTS.md.")

    for relative, required in REQUIRED_HEADINGS.items():
        path = root / relative
        if not path.is_file():
            continue
        present = heading_names(path.read_text(encoding="utf-8"))
        for heading in required:
            if heading not in present:
                issues.append(f"{relative}: missing required section '{heading}'; restore the section and its current guidance.")

    archive = root / "docs/exec-plans/completed/harness-2026-10-31.md"
    if archive.is_file() and ARCHIVE_NOTICE not in archive.read_text(encoding="utf-8").splitlines()[:3]:
        issues.append(
            "docs/exec-plans/completed/harness-2026-10-31.md: missing the required archive notice near the title; add the notice required by the Harness closeout rule."
        )

    graph: dict[Path, set[Path]] = {}
    for path in files:
        resolved_path = path.resolve()
        content = contents[resolved_path]
        prose = prose_text(content)
        links = link_text(content)
        relative = path.relative_to(root).as_posix()
        graph[resolved_path] = set()

        for match in MARKDOWN_LINK.finditer(links):
            target_text = match.group(1)
            resolved = link_path(path, target_text)
            if resolved is None:
                continue
            if not resolved.exists():
                line = links.count("\n", 0, match.start()) + 1
                issues.append(
                    f"{relative}:{line}: broken Markdown link {target_text!r}; fix the target or restore the referenced file."
                )
            elif resolved in file_set:
                graph[resolved_path].add(resolved)

        if should_check_anchors(path, root):
            for match in SOURCE_ANCHOR.finditer(prose):
                source_reference = Path(match.group("path"))
                source = (root / source_reference).resolve()
                start = int(match.group("start"))
                end = int(match.group("end") or start)
                line = prose.count("\n", 0, match.start()) + 1
                if not source_reference.parent.parts:
                    candidates = by_basename.get(source_reference.name, [])
                    if len(candidates) == 1:
                        source = candidates[0]
                    elif len(candidates) > 1:
                        matches = ", ".join(str(path.relative_to(root.resolve())) for path in candidates)
                        issues.append(
                            f"{relative}:{line}: source anchor {source_reference.name}:{start} is ambiguous ({matches}); add the full repository path."
                        )
                        continue
                if not source.is_file():
                    issues.append(
                        f"{relative}:{line}: source anchor target {match.group('path')!r} is missing; correct the path or remove the stale anchor."
                    )
                    continue
                line_count = len(source.read_text(encoding="utf-8").splitlines())
                if start < 1 or end < start or end > line_count:
                    issues.append(
                        f"{relative}:{line}: source anchor {match.group('path')}:{start}-{end} is outside 1-{line_count}; update it to real source lines."
                    )

    index = (root / "docs/index.md").resolve()
    if index in graph:
        reachable = {index}
        pending = deque([index])
        while pending:
            current = pending.popleft()
            for target in graph[current] - reachable:
                reachable.add(target)
                pending.append(target)
        for path in files:
            resolved = path.resolve()
            if resolved not in reachable:
                relative = path.relative_to(root).as_posix()
                issues.append(
                    f"docs/index.md: {relative} is not reachable from the documentation index; link it directly or through a category index."
                )

    if include_freshness:
        issues.extend(freshness_issues(root, today))

    return issues


def main(root: Path | None = None, today: date | None = None) -> int:
    root = root or Path(__file__).resolve().parents[1]
    # 复核日期依赖挂钟时间：本地/提交门禁只硬失败结构性文档错误，
    # 过期提醒交给每周 docs-gardening 工作流生成漂移报告。
    issues = lint(root, today=today, include_freshness=False)
    warnings = freshness_issues(root, today)
    for warning in warnings:
        print(f"WARNING: {warning}")
    if issues:
        for issue in issues:
            print(f"ERROR: {issue}")
        print(f"Documentation check failed: {len(issues)} issue(s).")
        return 1

    summary = f"Documentation check passed ({len(markdown_files(root))} Markdown files)"
    if warnings:
        summary += f"; {len(warnings)} module review freshness warning(s) left to docs-gardening"
    print(summary + ".")
    return 0


if __name__ == "__main__":
    sys.exit(main())
