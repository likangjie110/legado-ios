from __future__ import annotations

import json
import sys
import tempfile
import unittest
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_quality import lint  # noqa: E402


class CheckQualityTests(unittest.TestCase):
    def make_repo(self, root: Path, exemptions: dict | None = None) -> None:
        (root / "scripts").mkdir(parents=True)
        (root / "Sources/LegadoCore").mkdir(parents=True)
        (root / "App").mkdir()
        (root / "Tests").mkdir()
        for relative, markers in {
            "Sources/LegadoCore/Http/HttpClient.swift": ["request.timeoutInterval = timeout"],
            "Sources/LegadoCore/Engine/LegadoScriptEngine.swift": [
                "timeout.isFinite",
                "semaphore.wait(timeout: deadline)",
            ],
            "App/BackgroundTasksCoordinator.swift": ["task.expirationHandler = { work.cancel() }"],
        }.items():
            path = root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("\n".join(markers) + "\n", encoding="utf-8")
        (root / "scripts/quality-exemptions.json").write_text(
            json.dumps(exemptions or {}, ensure_ascii=False), encoding="utf-8"
        )

    def run_lint(self, root: Path) -> list[str]:
        return lint(root, today=date(2026, 10, 31))

    def test_rejects_core_ui_import_with_adapter_guidance(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text("import SwiftUI\n", encoding="utf-8")

            issues = self.run_lint(root)

            self.assertTrue(any("prohibited UI framework 'SwiftUI'" in issue and "App adapter" in issue for issue in issues))

    def test_allows_ui_framework_imports_in_app_layer(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "App/Feature.swift").write_text("import SwiftUI\nimport UIKit\n", encoding="utf-8")

            self.assertEqual(self.run_lint(root), [])

    def test_rejects_new_oversized_file_with_split_guidance(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/TooLarge.swift").write_text("line\n" * 801, encoding="utf-8")

            issues = self.run_lint(root)

            self.assertTrue(any("exceeds 800" in issue and "split by responsibility" in issue for issue in issues))

    def test_legacy_log_exception_does_not_hide_a_new_log_in_same_file(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(
                root,
                {
                    "unstructured_logs": [
                        {"path": "Sources/LegadoCore/Feature.swift", "count": 1, "reason": "Existing diagnostic pending migration.", "expires": "2027-01-31"}
                    ]
                },
            )
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                'print("old")\nprint("new")\n', encoding="utf-8"
            )

            issues = self.run_lint(root)

            self.assertTrue(any("unstructured log call" in issue for issue in issues))
            self.assertTrue(any("only 1 are exempt" in issue for issue in issues))

    def test_rejects_forced_try(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text("let value = try! parse()\n", encoding="utf-8")

            issues = self.run_lint(root)

            self.assertTrue(any("force try is prohibited" in issue for issue in issues))

    def test_allows_throwing_boolean_negation(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                "guard try !isInitialized() else { return }\n", encoding="utf-8"
            )

            self.assertFalse(any("force try is prohibited" in issue for issue in self.run_lint(root)))

    def test_allows_documented_non_expired_architecture_exception(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(
                root,
                {
                    "architectural_imports": [
                        {"path": "Sources/LegadoCore/Feature.swift", "module": "UIKit", "count": 1, "reason": "Temporary adapter pending removal.", "expires": "2027-01-31"}
                    ]
                },
            )
            (root / "Sources/LegadoCore/Feature.swift").write_text("import UIKit\n", encoding="utf-8")

            self.assertEqual(self.run_lint(root), [])

    def test_rejects_expired_exception(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(
                root,
                {
                    "architectural_imports": [
                        {"path": "Sources/LegadoCore/Feature.swift", "module": "UIKit", "count": 1, "reason": "Temporary adapter pending removal.", "expires": "2026-10-30"}
                    ]
                },
            )
            (root / "Sources/LegadoCore/Feature.swift").write_text("import UIKit\n", encoding="utf-8")

            self.assertTrue(any("exception expired" in issue for issue in self.run_lint(root)))

    def test_rejects_non_upper_camel_case_type_name(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text("struct bookResponse {}\n", encoding="utf-8")

            issues = self.run_lint(root)

            self.assertTrue(any("T3 type 'bookResponse'" in issue and "UpperCamelCase" in issue for issue in issues))

    def test_requires_external_json_to_be_shape_checked(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                "func parse(_ data: Data) -> Any? {\n"
                "    try? JSONSerialization.jsonObject(with: data)\n"
                "}\n",
                encoding="utf-8",
            )

            issues = self.run_lint(root)

            self.assertTrue(any("T4 JSON input" in issue and "decode a typed model" in issue for issue in issues))

    def test_accepts_explicit_json_shape_validation(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                "func parse(_ data: Data) -> [String: Any]? {\n"
                "    guard let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }\n"
                "    return value\n"
                "}\n",
                encoding="utf-8",
            )

            self.assertFalse(any("T4 JSON input" in issue for issue in self.run_lint(root)))

    def test_accepts_shape_validation_after_guard_else_block(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                "func parse(_ data: Data) -> [Any] {\n"
                "    guard let object = try? JSONSerialization.jsonObject(with: data) else { return [] }\n"
                "    if let values = object as? [Any] { return values }\n"
                "    return [object]\n"
                "}\n",
                encoding="utf-8",
            )

            self.assertFalse(any("T4 JSON input" in issue for issue in self.run_lint(root)))

    def test_validation_in_a_later_function_does_not_mask_raw_parse(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                "func parse(_ data: Data) -> Any? {\n"
                "    try? JSONSerialization.jsonObject(with: data)\n"
                "}\n"
                "func validate(_ object: Any) -> [String: Any]? {\n"
                "    object as? [String: Any]\n"
                "}\n",
                encoding="utf-8",
            )

            self.assertTrue(any("T4 JSON input" in issue for issue in self.run_lint(root)))

    def test_rejects_forced_subscript_access(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "Sources/LegadoCore/Feature.swift").write_text(
                'func parse(_ values: [String: Any]) -> Any { values["title"]! }\n', encoding="utf-8"
            )

            issues = self.run_lint(root)

            self.assertTrue(any("T5 forced subscript access" in issue and "guard the optional value" in issue for issue in issues))

    def test_rejects_duplicate_private_helper_body(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            (root / "App/First.swift").write_text(
                "private func escapeHTML(_ value: String) -> String {\n"
                '    value.replacingOccurrences(of: "&", with: "&amp;")\n'
                "}\n",
                encoding="utf-8",
            )
            (root / "App/Second.swift").write_text(
                "private func escapeHTML(_ value: String) -> String {\n"
                '    value.replacingOccurrences(of: "&", with: "&amp;")\n'
                "}\n",
                encoding="utf-8",
            )

            issues = self.run_lint(root)

            self.assertTrue(any("T6 private helper 'escapeHTML'" in issue and "extract one shared implementation" in issue for issue in issues))

    def test_rejects_removed_reliability_contract(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            self.make_repo(root)
            path = root / "Sources/LegadoCore/Http/HttpClient.swift"
            path.write_text("// timeout handling removed\n", encoding="utf-8")

            issues = self.run_lint(root)

            self.assertTrue(any("T8 reliability contract" in issue and "caller-provided request timeout" in issue for issue in issues))


if __name__ == "__main__":
    unittest.main()
