"""Exercise pinned ZIP checks on small fixtures, never invoke waydroid."""
import hashlib
import runpy
import tempfile
import zipfile
from pathlib import Path
from unittest.mock import call, patch
from xml.etree import ElementTree

src = Path('userpatches/extensions/rkx-atv')
module = runpy.run_path(str(src/'import.py'))
codecs = ElementTree.parse(src/'media_codecs.xml')
assert {x.get('type') for x in codecs.findall('./Decoders/MediaCodec')} == {'video/avc','video/hevc'}
with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    out = root/'out'
    out.mkdir()
    for kind in ('system','vendor'):
        spec = module['MANIFEST'][kind]
        file = root/spec['file']
        with zipfile.ZipFile(file,'w') as z:
            z.writestr(kind+'.img',kind.encode())
        spec.update(size=len(kind),sha256=hashlib.sha256(file.read_bytes()).hexdigest())
    module['unpack'](root,out)
    assert (out/'vendor.img').read_bytes()==b'vendor'
    for mode in ('corrupt','extra'):
        with zipfile.ZipFile(file,'a') as z:
            z.writestr('../'+mode,b'x')
        if mode=='extra':spec['sha256']=hashlib.sha256(file.read_bytes()).hexdigest()
        try:module['unpack'](root)
        except SystemExit as e: print('Rejected:',e)
        else: raise AssertionError(mode)
    ov = root/'overlay'
    module['install_vendor_overlay'](src/'vendor-nv15-overlay.tgz', ov)
    module['install_vendor_overlay'](src/'vendor-nv15-overlay.tgz', ov)
    for rel in (
        'vendor/lib64/libcodec2_rkmpp.so',
        'vendor/lib64/libminigbm_gralloc_gbm_mesa.so',
        'vendor/lib/libminigbm_gralloc_gbm_mesa.so',
        'vendor/lib64/hw/hwcomposer.waydroid.so',
        'vendor/etc/media_codecs_rkmpp.xml',
    ):
        assert (ov/rel).is_file(), f'Missing overlay file: {rel}'

# A normal import and --resume share initialize(). The verify path must stay offline.
with tempfile.TemporaryDirectory() as tmp:
    base = Path(tmp)
    mark = base / 'pending'
    mark.touch()
    (base / 'waydroid.cfg').touch()
    for key in ('system', 'vendor'):
        (base / (key + '.img')).write_bytes(key.encode())
    with patch.dict(module['initialize'].__globals__, MARK=mark, WORK=base, IMAGES=base,
                    CODECS=base/'media_codecs.xml', OVERLAY_BUNDLE=base/'unused'), \
            patch('subprocess.run') as run:
        module['initialize']()
        assert not mark.exists()
        assert run.call_args_list == [
            call(['waydroid', 'init', '-i', str(base), '-s', 'GAPPS'], check=True),
            call(['systemctl', 'enable', '--now', 'd3588-atv.service'], check=True),
            call(['/usr/local/bin/atv', 'apps'], check=True),
        ]
        run.reset_mock()
        with patch('sys.argv', ['import.py', '--verify', tmp]), \
                patch.dict(module['main'].__globals__, unpack=lambda source: None):
            module['main']()
        run.assert_not_called()
