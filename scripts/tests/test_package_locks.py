import json
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
SWIFTPM_LOCK = REPO_ROOT / "Package.resolved"
XCODE_LOCK = REPO_ROOT / "XcodePackages/Package.resolved"
PROJECT_SPEC = REPO_ROOT / "project.yml"
XCODE_WORKSPACE_LOCK = "Legado.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"


def pins(path: Path) -> dict[str, dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    return {pin["identity"]: pin for pin in data["pins"]}


class PackageLockTests(unittest.TestCase):
    def test_xcode_lock_matches_every_swiftpm_pin(self) -> None:
        swiftpm_pins = pins(SWIFTPM_LOCK)
        xcode_pins = pins(XCODE_LOCK)
        self.assertTrue(swiftpm_pins)
        for identity, pin in swiftpm_pins.items():
            self.assertIn(identity, xcode_pins)
            self.assertEqual(xcode_pins[identity], pin)

    def test_xcode_lock_pins_exactly_the_swiftpm_and_snapshot_testing_stacks(self) -> None:
        xcode_pins = pins(XCODE_LOCK)
        expected = set(pins(SWIFTPM_LOCK)) | {
            "swift-snapshot-testing",
            "swift-syntax",
            "swift-custom-dump",
            "swift-issue-reporting",
        }
        self.assertEqual(set(xcode_pins), expected)

    def test_project_generation_seeds_workspace_lock_from_tracked_lock(self) -> None:
        spec = PROJECT_SPEC.read_text(encoding="utf-8")
        self.assertIn("postGenCommand:", spec)
        self.assertIn("XcodePackages/Package.resolved", spec)
        self.assertIn(XCODE_WORKSPACE_LOCK, spec)


if __name__ == "__main__":
    unittest.main()
