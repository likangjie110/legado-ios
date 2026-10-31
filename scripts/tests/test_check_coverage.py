import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_coverage import check_coverage  # noqa: E402


class CheckCoverageTests(unittest.TestCase):
    def make_repo(self, root: Path, data_count: int = 10, data_covered: int = 8) -> Path:
        (root / "scripts").mkdir(parents=True)
        (root / "scripts/coverage-thresholds.json").write_text(
            json.dumps({"overall_percent": 80, "critical_domains": {"Data": 75}}), encoding="utf-8"
        )
        report = root / "coverage.json"
        report.write_text(
            json.dumps(
                {
                    "type": "llvm.coverage.json.export",
                    "version": "3.0.1",
                    "data": [
                        {
                            "files": [
                                {
                                    "filename": f"{root}/Sources/LegadoCore/Data/Book.swift",
                                    "summary": {"lines": {"count": data_count, "covered": data_covered}},
                                },
                                {
                                    "filename": f"{root}/.build/checkouts/Other/Sources/Book.swift",
                                    "summary": {"lines": {"count": 1000, "covered": 0}},
                                },
                            ]
                        }
                    ],
                }
            ),
            encoding="utf-8",
        )
        return report

    def test_passes_when_core_and_critical_domain_floors_are_met(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            report = self.make_repo(root)

            issues, result = check_coverage(root, report)

            self.assertEqual(issues, [])
            self.assertEqual(result["LegadoCore"], (8, 10, 80.0))

    def test_fails_below_overall_floor_with_repair_guidance(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            report = self.make_repo(root, data_count=10, data_covered=7)

            issues, _ = check_coverage(root, report)

            self.assertTrue(any("LegadoCore line coverage is 70.00%" in issue and "add behavior-focused tests" in issue for issue in issues))

    def test_fails_below_critical_domain_floor(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            report = self.make_repo(root, data_count=10, data_covered=7)
            (root / "scripts/coverage-thresholds.json").write_text(
                json.dumps({"overall_percent": 70, "critical_domains": {"Data": 75}}), encoding="utf-8"
            )

            issues, _ = check_coverage(root, report)

            self.assertTrue(any("Data line coverage is 70.00%" in issue for issue in issues))

    def test_fails_when_a_critical_domain_is_absent(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            report = self.make_repo(root)
            (root / "scripts/coverage-thresholds.json").write_text(
                json.dumps({"overall_percent": 0, "critical_domains": {"Reader": 75}}), encoding="utf-8"
            )

            issues, _ = check_coverage(root, report)

            self.assertTrue(any("Reader: critical coverage domain is missing" in issue for issue in issues))


if __name__ == "__main__":
    unittest.main()
