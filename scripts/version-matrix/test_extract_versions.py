"""Unit tests for extract-versions.py. Run with: python3 -m unittest discover scripts/version-matrix"""

import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).parent
spec = importlib.util.spec_from_file_location("extract_versions", HERE / "extract-versions.py")
extract_versions = importlib.util.module_from_spec(spec)
spec.loader.exec_module(extract_versions)
Extractor = extract_versions.VersionMatrixExtractor


def response(status, body=None):
    return mock.Mock(status_code=status, json=mock.Mock(return_value=body))


def github(routes):
    """Fake requests.get answering each API path from routes, 404 otherwise."""
    def get(url, **_):
        return routes.get(url.removeprefix("https://api.github.com/"), response(404))
    return mock.patch.object(extract_versions.requests, "get", side_effect=get)


class LatestVersionTest(unittest.TestCase):
    def setUp(self):
        self.extractor = Extractor(HERE.parent.parent)

    def test_repo_the_token_cannot_see_is_unknown(self):
        with github({}):
            self.assertIsNone(self.extractor._get_latest_version("0xPolygon/pos-gateway"))

    def test_highest_stable_tag_without_release(self):
        refs = [{"ref": f"refs/tags/{tag}"} for tag in ("v0.10.0", "v0.9.0", "v0.11.0-pre")]
        with github({"repos/o/r/git/matching-refs/tags/v": response(200, refs)}):
            self.assertEqual(self.extractor._get_latest_version("o/r"), "0.10.0")

    def test_other_errors_still_fail(self):
        with github({"repos/o/r/git/matching-refs/tags/v": response(403)}):
            with self.assertRaisesRegex(RuntimeError, "HTTP 403"):
                self.extractor._get_latest_version("o/r")


class ExternalPackageLinkTest(unittest.TestCase):
    def extract_toolbox(self, latest):
        with tempfile.TemporaryDirectory() as root:
            constants = Path(root) / "src" / "config" / "constants.star"
            constants.parent.mkdir(parents=True)
            constants.write_text('IMAGES = {\n    "toolbox_image": "ghcr.io/0xpolygon/kurtosis-cdk-toolbox:0.0.14",\n}\n')
            with mock.patch.object(Extractor, "_get_latest_registry_tag", return_value=latest):
                components, _ = Extractor(Path(root)).extract_images()
        return components["toolbox"]

    PACKAGE_URL = "https://github.com/0xPolygon/kurtosis-cdk/pkgs/container/kurtosis-cdk-toolbox"

    def test_versions_link_to_the_package_page_of_the_other_repo(self):
        toolbox = self.extract_toolbox("0.0.14")
        self.assertEqual(toolbox.version_source_url, self.PACKAGE_URL)
        self.assertEqual(toolbox.latest_version_source_url, self.PACKAGE_URL)

    def test_unknown_latest_has_no_link(self):
        toolbox = self.extract_toolbox(None)
        self.assertEqual(toolbox.version_source_url, self.PACKAGE_URL)
        self.assertIsNone(toolbox.latest_version_source_url)


if __name__ == "__main__":
    unittest.main()
