"""BSP IRQ and raw pixel checks for check-video.sh. Uses only the standard library."""
import hashlib
import re
import sys


def irq_total(lines, engine):
    # Match the driver's action name only, never an IOMMU, encoder or GPU.
    action = {'mpp': r'(?:fdc(?:38|48)[01]00\.)?rkvdec[\w.-]*',
              'rga': r'(?:fdb[678]0000\.)?rga[\w.-]*'}[engine]
    cpus = next(lines, '').split()
    if not cpus or not all(re.fullmatch(r'CPU\d+', cpu) for cpu in cpus):
        raise SystemExit('Missing CPU header in /proc/interrupts')
    counts = []
    for line in lines:
        fields = line.lower().split()
        if not fields or not re.fullmatch(action, fields[-1]) or 'mmu' in fields[-1]:
            continue
        values = fields[1:1 + len(cpus)]
        if len(values) != len(cpus) or not all(v.isdigit() for v in values):
            raise SystemExit('Malformed IRQ counters')
        counts.extend(map(int, values))
    if not counts:
        raise SystemExit(f'UNVERIFIED: no matching {engine} IRQ in /proc/interrupts')
    return sum(counts)


def pattern(width, height):
    # NV12 grey bars, aligned at the centre to keep downsampling deterministic.
    row = bytes([32]) * (width // 2) + bytes([192]) * (width // 2)
    return row * height + bytes([128]) * (width * height // 2)


def verify(engine, data):
    if engine == 'mpp':
        size, digest = 8294400, '57cea72ac55adbeb2629a6129df95ba1'
        if len(data) != size or hashlib.md5(data).hexdigest() != digest:
            raise SystemExit('H.264 I420 output length or MD5 mismatch')
    else:
        expected = pattern(320, 180)
        # Allow the RGA scaler to interpolate at the two bars' boundary.
        if len(data) != len(expected) or any(
                a != b and (i >= 320 * 180 or not 158 <= i % 320 <= 161)
                for i, (a, b) in enumerate(zip(data, expected))):
            raise SystemExit('RGA scaled NV12 pixels or length mismatch')
    print(f'{engine}: {len(data)} bytes, sha256={hashlib.sha256(data).hexdigest()}')


if __name__ == '__main__':
    command = sys.argv[1]
    if command == 'pattern':
        sys.stdout.buffer.write(pattern(640, 360))
    elif command == 'verify':
        verify(sys.argv[2], sys.stdin.buffer.read(8294401))
    elif command == 'irq':
        current = irq_total(sys.stdin, sys.argv[2])
        if len(sys.argv) == 3:
            print(current)
        else:
            delta = current - int(sys.argv[3])
            print(f'IRQ after={current} delta={delta}')
            if delta <= 0:
                raise SystemExit('No hardware IRQ increase')
    else:
        raise SystemExit('Expected pattern, verify or irq')
