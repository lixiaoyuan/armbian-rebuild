"""Generate a reversible R1 file set from a copy of a lab card's boot files."""
import hashlib
from pathlib import Path
import re
import sys

BASE = 'rk3588-lz-d3588.dtb'
R1 = 'rk3588-lz-d3588-R1.dtb'
DTB_DIR = Path(__file__).resolve().parents[2] / 'userpatches/extensions/custom-lz-dtb'


def verified(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise SystemExit(f'Unexpected SHA256: {path}')
    return data


def stage(env, base, out):
    if base.name != BASE:
        raise SystemExit('Expected stable DTB filename')
    verified(base, 'f891f721441327d4234427cc8383b959812a22787cda1a256888b0e6fc115b31')
    candidate = verified(DTB_DIR / R1,
                         '128a1ef6bedfcf2edbb15df4e674922865817f1a2bd6d9c03a7c0f95bf827d12')
    original = env.read_bytes()
    key = b'fdtfile=rockchip/' + BASE.encode()
    lines = original.split(b'\n')
    if (b'\x00' in original or b'\r' in original or b'\\\n' in original or
            [s for s in lines if re.match(rb'\s*fdtfile\b', s)] != [key]):
        raise SystemExit('Expected one stable fdtfile entry and Unix line endings')
    if any(re.match(rb'\s*(?:user_)?overlays\s*=\s*\S', s) for s in lines):
        raise SystemExit('Unexpected boot overlays; review the lab card first')
    lines[lines.index(key)] = b'fdtfile=rockchip/' + R1.encode()
    out.mkdir(mode=0o700)  # No overwrite, even for a previously staged run.
    (out / 'armbianEnv.base').write_bytes(original)
    (out / R1).write_bytes(candidate)
    (out / 'armbianEnv.R1').write_bytes(b'\n'.join(lines))
    print('Staged only; no boot files changed. See docs/archive/P2-R1.md.')


if __name__ == '__main__':
    if len(sys.argv) != 4:
        raise SystemExit('Usage: stage-r1.py ENV_COPY STABLE_DTB_COPY NEW_DIR')
    try:
        stage(*map(Path, sys.argv[1:]))
    except OSError as error:
        raise SystemExit(str(error))
