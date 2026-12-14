import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

import release


class ReleaseTests(unittest.TestCase):
    def test_bump_or_unchanged(self):
        self.assertTrue(release.check_version("1.0.11", None, ["v1.0.10"], "abc"))
        self.assertTrue(release.check_version("1.1.0", "1.0.11", ["v1.0.11"], "abc"))
        self.assertFalse(release.check_version("1.0.11", "1.0.11", ["v1.0.11"], "def"))
        for value in ["1.0.9", "v1.1.0", "1.1", "01.1.0", "1.1.0\n2.0.0"]:
            with self.subTest(value=value), self.assertRaises(ValueError):
                release.check_version(value, "1.0.10", [], "abc")

    def test_can_only_retry_tag_on_same_commit(self):
        with patch.object(release, "output", return_value="abc"):
            self.assertTrue(release.check_version("1.0.11", None, ["v1.0.11"], "abc"))
            with self.assertRaises(ValueError):
                release.check_version("1.0.11", None, ["v1.0.11"], "def")

    def test_update_only_source_and_checksum(self):
        source = f'  url "{release.ARCHIVE}v1.0.10.tar.gz"\n  sha256 "{"a"*64}"\n  license "MIT"\n'
        expected = source.replace("1.0.10", "1.0.11").replace("a"*64, "b"*64)
        self.assertEqual(release.update_formula(source, "1.0.11", "b"*64), expected)
        for invalid in ["", source + source, expected]:
            with self.assertRaises(ValueError):
                release.update_formula(invalid, "1.0.11", "b"*64)

    @patch.object(release, "output")
    @patch.object(subprocess, "run")
    def test_failed_dmg_upload_never_updates_tap(self, run, output):
        output.side_effect = ["abc", '{"sha":"old"}', "old", "new"]
        run.side_effect = [subprocess.CompletedProcess([], 1), subprocess.CalledProcessError(1, [])]
        with self.assertRaises(subprocess.CalledProcessError):
            release.publish("1.0.11", "abc", "nano.dmg")
        self.assertEqual(run.call_args.args[0][:3], ["gh", "release", "create"])
        self.assertEqual(output.call_count, 4)

    @patch.object(release, "output")
    @patch.object(subprocess, "run")
    def test_retry_published_release_only_updates_stale_tap(self, run, output):
        metadata = {"isDraft": False, "isPrerelease": False,
                    "assets": [{"name": "nano.dmg", "state": "uploaded"}]}
        run.return_value = subprocess.CompletedProcess([], 0, json.dumps(metadata))
        for blob in ["old", "new", "unrelated"]:
            output.reset_mock()
            output.side_effect = ["abc", json.dumps({"sha": blob}), "old", "new", ""]
            if blob == "unrelated":
                with self.assertRaises(ValueError):
                    release.publish("1.0.11", "abc", "nano.dmg")
                continue
            with patch.object(Path, "read_bytes", return_value=b"formula"):
                release.publish("1.0.11", "abc", "nano.dmg")
            self.assertEqual(output.call_count, 5 if blob == "old" else 4)
            if blob == "old":
                self.assertIn("PUT", output.call_args.args)
        self.assertEqual(run.call_count, 2)


if __name__ == "__main__":
    unittest.main()
