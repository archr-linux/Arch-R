"""Run with python3 tests/test_devices.py on the build host."""
import ast
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts/archr-portmaster-devices"
BASE = """DEVICES = {
    "Existing": {"device": "existing"},
}
HW_INFO = {
    "existing": {"ram": 512},
}
def identify():
    pattern_to_device = (
        ('existing*', 'existing'),
    )
    return pattern_to_device
"""


class DeviceTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name, "hardware.py")

    def apply(self):
        subprocess.run([sys.executable, SCRIPT, self.path], check=True)
        return self.path.read_text()

    def test_install_and_upgrade(self):
        self.path.write_text(BASE)
        fresh = self.apply()
        # The previous release installed the same three tables without the H.
        previous = "".join(line for line in fresh.splitlines(True) if "rg43h-pro" not in line)
        for original in (BASE, previous):
            with self.subTest(upgrade=original == previous):
                self.path.write_text(original)
                result = self.apply()
                ast.parse(result)
                self.assertEqual(result.count('"AISLPC RG43H PRO"'), 1)
                self.assertEqual(result.count('"rg43h-pro":'), 1)
                self.assertEqual(result.count("('aislpc rg43h pro*', 'rg43h-pro')"), 1)
                self.assertEqual(result.count('"AISLPC RG43V PRO"'), 1)
                self.assertEqual(result.count("# Arch R: AISLPC"), 3)
                self.assertIn('"existing": {"ram": 512}', result)
                inode = self.path.stat().st_ino
                self.assertEqual(self.apply(), result)
                self.assertEqual(self.path.stat().st_ino, inode)

    def test_unknown_layout_untouched(self):
        text = BASE.replace("HW_INFO", "OTHER")
        self.path.write_text(text)
        self.assertEqual(self.apply(), text)


if __name__ == "__main__":
    unittest.main()
