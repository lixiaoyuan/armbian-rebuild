"""Offline regression checks for the standalone builder."""
import hashlib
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
