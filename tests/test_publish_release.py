"""Offline publication checks. These never make a network request."""
import unittest
from unittest.mock import patch
from pathlib import Path
import tempfile

from publish_release import build_notes, retail_patches, curse_version_ids, wago_patches, upload, guard

class PublishingTests(unittest.TestCase):
    def test_notes_only_selected_version(self):
        changelog = "## v 12.0.1\n\n- Fix\n\n## v 12.0.0\n\n- Older"
        self.assertEqual(build_notes(changelog, "", "12.0.1"), "- Fix\n")
        self.assertEqual(build_notes(changelog, "## 12.0.1\n\n- Short", "12.0.1"), "- Short\n")
        with self.assertRaises(SystemExit):
            build_notes(changelog, "", "12.0.2")
        with self.assertRaises(SystemExit):
            build_notes("## 12.0.1\n" + "x" * 2501, "", "12.0.1")

    def test_retail_independent(self):
        self.assertEqual(retail_patches("120107, 120200"), ["12.1.7", "12.2.0"])
        versions = [{"id": 1, "gameVersionTypeID": 517, "name": "12.1.7"},
                    {"id": 2, "gameVersionTypeID": 999, "name": "12.1.7"}]
        self.assertEqual(curse_version_ids(versions, ["12.1.7"]), [1])
        with self.assertRaises(SystemExit):
            curse_version_ids(versions, ["12.1.8"])
        self.assertEqual(wago_patches({"patches": {"retail": ["12.1.7"]}}, ["12.1.7"]), ["12.1.7"])
        with self.assertRaises(SystemExit):
            wago_patches({"patches": {"retail": ["12.1.7"]}}, ["12.1.8"])

    @patch.dict("os.environ", {"GITHUB_RUN_ATTEMPT": "2"})
    @patch("publish_release.request")
    def test_no_retry_of_workflow(self, request):
        with self.assertRaises(SystemExit):
            upload("wago", "12.0.1", Path("."))
        request.assert_not_called()

    @patch.dict("os.environ", {"GITHUB_RUN_ATTEMPT": "1", "WAGO_API_TOKEN": "synthetic-token"})
    @patch("publish_release.request", return_value=(503, b"error"))
    def test_ambiguous_failure_does_not_retry(self, request):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaises(SystemExit):
                upload("wago", "12.0.1", Path(d))
        request.assert_called_once()

    @patch.dict("os.environ", {"GITHUB_REPOSITORY": "test/repo", "GH_TOKEN": "synthetic-token"})
    @patch("publish_release.request", return_value=(200, b'{}'))
    def test_existing_github_release_blocks_new_all_upload(self, request):
        with self.assertRaises(SystemExit):
            guard("12.0.1", "all")
        request.assert_called_once()

if __name__ == "__main__":
    unittest.main()
