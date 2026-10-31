from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_architecture import lint  # noqa: E402


ALLOWED = {
    "Legado": [("target", "LegadoWidget"), ("target", "LegadoShare"), ("package", "LegadoCore")],
    "LegadoWidget": [("package", "LegadoCore")],
    "LegadoShare": [],
    "LegadoCoreTests": [("target", "Legado"), ("package", "LegadoCore")],
    "LegadoUITests": [("target", "Legado")],
    "LegadoSnapshotTests": [("target", "Legado"), ("package", "SnapshotTesting")],
}


class CheckArchitectureTests(unittest.TestCase):
    def make_repo(self, root: Path, overrides: dict | None = None) -> None:
        targets = {name: list(edges) for name, edges in ALLOWED.items()}
        for name, edges in (overrides or {}).items():
            targets[name] = edges
        lines = ["name: Legado", "targets:"]
        for target, edges in targets.items():
            lines.extend([f"  {target}:", "    type: application"])
            if edges:
                lines.append("    dependencies:")
                for kind, name in edges:
                    lines.append(f"      - {kind}: {name}")
        lines.append("schemes:")
        (root / "project.yml").write_text("\n".join(lines) + "\n", encoding="utf-8")
        for directory in ("Sources/LegadoCore", "App", "Widget", "Share"):
            (root / directory).mkdir(parents=True, exist_ok=True)

    def test_accepts_the_documented_product_dependency_graph(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)

            self.assertEqual(lint(root), [])

    def test_rejects_new_product_dependency_with_repair_guidance(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root, {"LegadoShare": [("package", "LegadoCore")]})

            issues = lint(root)

            self.assertTrue(any("LegadoShare has unapproved package dependency LegadoCore" in issue for issue in issues))
            self.assertTrue(any("confirming the boundary" in issue for issue in issues))

    def test_rejects_sibling_product_import(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Widget/Feature.swift").write_text(
                "// import Legado\nimport Legado\n", encoding="utf-8"
            )

            issues = lint(root)

            self.assertTrue(any("Widget imports sibling product 'Legado'" in issue for issue in issues))

    def test_rejects_ui_framework_imports_in_core(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/PlatformFont.swift").write_text(
                "import UIKit\nimport SwiftUI\nimport AppKit\n", encoding="utf-8"
            )

            issues = lint(root)

            self.assertEqual(len(issues), 3)
            for framework in ("UIKit", "SwiftUI", "AppKit"):
                self.assertTrue(
                    any(f"LegadoCore imports UI framework '{framework}'" in issue for issue in issues)
                )


if __name__ == "__main__":
    unittest.main()
