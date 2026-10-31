import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_commit_message import validate  # noqa: E402


class CheckCommitMessageTests(unittest.TestCase):
    def test_accepts_conventional_header_with_change_status_and_validation(self) -> None:
        message = (
            "docs(harness): archive the migration rules\n\n"
            "Record the closeout and remaining hosted verification milestone.\n"
            "[已测试]\n"
            "验证：scripts/ci.sh"
        )

        self.assertEqual(validate(message), [])

    def test_rejects_non_conventional_header(self) -> None:
        issues = validate("archive the migration rules\n\nReason.\n[已测试]\n验证：scripts/ci.sh")

        self.assertTrue(any("Conventional Commits" in issue for issue in issues))

    def test_requires_body_status_and_validation(self) -> None:
        issues = validate("docs(harness): archive the migration rules")

        self.assertTrue(any("body" in issue for issue in issues))

    def test_requires_a_validation_record_and_explanatory_line(self) -> None:
        issues = validate("docs(harness): archive the migration rules\n\n[已测试]")

        self.assertTrue(any("验证" in issue for issue in issues))
        self.assertTrue(any("explanatory" in issue for issue in issues))


if __name__ == "__main__":
    unittest.main()
