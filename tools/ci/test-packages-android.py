"""Offline regression checks for the standalone builder."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2] / 'packages'
sys.path.insert(0, str(ROOT / 'mk'))
import standalone


class AndroidTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)

    def image_fixture(self):
        root = self.base / 'packages'
        downloads = root / 'downloads'
        downloads.mkdir(parents=True)
        manifest = root / 'manifest.json'
        entries = {kind: {'file': kind + '.zip', 'url': 'https://example.org/' + kind,
                          'sha256': hashlib.sha256(kind.encode()).hexdigest()}
                   for kind in ('vendor', 'system')}
        manifest.write_text(json.dumps(entries))
        self.enterContext(patch.multiple(standalone, ROOT=root, DOWNLOADS=downloads, MANIFEST=manifest))
        self.enterContext(patch.dict(os.environ, ANDROID_VENDOR_ZIP='', ANDROID_SYSTEM_ZIP=''))
        self.enterContext(patch.object(standalone, 'fetch', side_effect=AssertionError('unexpected download')))
        return downloads

    def test_missing_images_report_all_local_paths_and_urls(self):
        downloads = self.image_fixture()
        with self.assertRaises(ValueError) as error:
            standalone.image_zips('vendor', 'system')
        for kind in ('vendor', 'system'):
            self.assertIn(str(downloads / (kind + '.zip')), str(error.exception))
            self.assertIn('https://example.org/' + kind, str(error.exception))
        (downloads / 'vendor.zip').write_bytes(b'vendor')
        with self.assertRaises(ValueError) as error:
            standalone.image_zips('vendor', 'system')
        self.assertNotIn('vendor.zip', str(error.exception))
        self.assertIn('system.zip', str(error.exception))

    def test_local_images_and_explicit_override(self):
        downloads = self.image_fixture()
        vendor = downloads / 'vendor.zip'
        system = self.base / 'system.zip'
        vendor.write_bytes(b'vendor')
        system.write_bytes(b'system')
        self.assertEqual(standalone.image_zips('vendor', 'system'), {'vendor': vendor, 'system': system})
        os.environ['ANDROID_VENDOR_ZIP'] = str(system)
        with self.assertRaisesRegex(ValueError, 'SHA256'):
            standalone.image_zips('vendor')

    def test_download_cache_verifies_input(self):
        artifact = self.base / 'archive'
        artifact.write_bytes(b'valid')
        digest = hashlib.sha256(b'valid').hexdigest()
        with patch('subprocess.run') as run:
            self.assertEqual(standalone.fetch('unused', artifact, digest), artifact)
            run.assert_not_called()
        artifact.write_bytes(b'corrupt')
        with self.assertRaisesRegex(ValueError, 'SHA256'):
            standalone.fetch('unused', artifact, digest)

    def test_flags_match_platform(self):
        import shlex
        flags = shlex.split(standalone.codec_flags(self.base / 'with spaces').read_text())
        self.assertIn('-nostdlib++', flags)
        self.assertIn('-fno-rtti', flags)
        self.assertIn(str(self.base / 'with spaces/lab/abi.h'), flags)
        self.assertIn('-l:android.hardware.media.c2@1.2.so', flags)

    def test_vendored_header_manifest(self):
        mk = ROOT / 'mk'
        lines = (mk / 'aosp/SHA256SUMS').read_text().splitlines()
        self.assertGreater(len(lines), 200)
        for line in lines:
            expected, name = line.split('  ', 1)
            self.assertEqual(hashlib.sha256((mk / name).read_bytes()).hexdigest(), expected, name)

    @unittest.skipUnless(sys.platform == 'linux', 'GNU Make on the build host')
    def test_default_and_override(self):
        makefile = f'include {ROOT}/mk/android.mk\nshow:\n\t@echo $(ANDROID_BUILDER) $(ANDROID_NDK_HOME)\n'
        def show(*args):
            return subprocess.check_output(['make', '--no-print-directory', '-f', '-', 'show', *args],
                input=makefile, text=True, cwd=self.base, env={'PATH': os.environ['PATH']}).strip()
        self.assertEqual(show(), f'standalone {self.base}/downloads/android-ndk-r27c')
        self.assertEqual(show('ANDROID_BUILDER=soong', 'ANDROID_NDK_HOME=/opt/ndk'), 'soong /opt/ndk')


if __name__ == '__main__':
    unittest.main()
