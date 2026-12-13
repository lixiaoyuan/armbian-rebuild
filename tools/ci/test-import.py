"""Exercise pinned ZIP checks on small fixtures, never invoke waydroid."""
import hashlib
import runpy
import tempfile
import zipfile
from pathlib import Path
from xml.etree import ElementTree

src = Path('userpatches/extensions/d3588-atv')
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
