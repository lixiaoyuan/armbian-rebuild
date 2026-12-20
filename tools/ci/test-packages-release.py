import runpy
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'packages/scripts'))
from release import process, BUNDLES, WESTON

ATV = ROOT / 'userpatches/extensions/rkx-atv'


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.dist = self.root / 'dist'
        self.ext = self.root / 'extensions'
        self.name = BUNDLES['android'][1]
        self.out = self.ext / 'rkx-atv' / self.name
        self.src = self.dist / 'android'
        self.unpack = runpy.run_path(str(ATV / 'import.py'))['install_vendor_overlay']
        self.unpack(ATV / self.name, self.src)

    def run_action(self, action):
        process(action, ['android'], self.dist, self.ext)

    def test_round_trip(self):
        self.run_action('pack')
        self.run_action('deploy')
        self.unpack(self.out, self.root / 'check')
        for path in self.src.rglob('*'):
            if path.is_file():
                self.assertEqual(path.read_bytes(), (self.root / 'check' / path.relative_to(self.src)).read_bytes())
        with tarfile.open(self.out) as archive:
            self.assertEqual(len(archive.getmembers()), 10)
            self.assertEqual(archive.getmember('vendor/bin/hw/android.hardware.media.c2-rkmpp-service').mode, 0o755)
        self.run_action('pack')
        self.assertEqual(self.out.read_bytes(), (self.dist / 'release' / self.name).read_bytes())

    def test_no_partial_deploy(self):
        self.run_action('pack')
        with self.assertRaises((OSError, ValueError)):
            process('deploy', ['android', 'linux'], self.dist, self.ext)
        self.assertFalse(self.out.exists())
        with (self.dist / 'release' / self.name).open('ab') as f:
            f.write(b'corrupt')
        with self.assertRaises(ValueError):
            self.run_action('deploy')
        self.assertFalse(self.out.exists())

    def test_linux_install(self):
        # Exercise both sides of the bundle contract without executing target binaries.
        elf = (self.src / 'vendor/lib64/libmpp.so').read_bytes()[:64]
        for name in WESTON:
            target = self.dist / 'linux' / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(elf)
        for action in ('pack', 'verify', 'deploy'):
            process(action, ['linux'], self.dist, self.ext)
        script = ROOT / 'userpatches/extensions/rkx-graphics/install-weston-nv15.py'
        installer = runpy.run_path(str(script))['install']
        archive = self.ext / 'rkx-graphics' / BUNDLES['linux'][1]
        installer.__globals__['ARCHIVE'] = archive
        image = self.root / 'image'
        image.mkdir()
        installer(image)
        for name in WESTON:
            self.assertEqual((image / name).read_bytes(), elf)
        archive.write_bytes(b'corrupt')
        with self.assertRaises(ValueError):
            installer(image)
        self.assertEqual((image / 'opt/weston-nv15/bin/weston').read_bytes(), elf)

    def test_reject_bad_inputs(self):
        path = self.src / 'vendor/lib/libminigbm_gralloc_gbm_mesa.so'
        path.write_bytes((self.src / 'vendor/lib64' / path.name).read_bytes())
        with self.assertRaises(ValueError):
            self.run_action('pack')
        path.unlink()
        with self.assertRaises(ValueError):
            self.run_action('pack')


if __name__ == '__main__':
    unittest.main()
