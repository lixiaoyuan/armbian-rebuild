"""Read a decoder-only IRQ total, or validate a sample against a baseline."""
import sys


def total(lines, mode):
    names = {'R1': {'fdc38100.video-codec', 'fdc40100.video-codec'},
             'A1': {'fdc70000.video-codec'}}
    target = names['R1' if mode == 'R2' else mode]
    header = next(lines, '').split()
    if not header or not all(c.startswith('CPU') and c[3:].isdigit() for c in header):
        raise SystemExit('Missing CPU header')
    counts = []
    for line in lines:
        fields = line.split()
        if not fields or fields[-1] not in target:
            continue
        values = fields[1:1 + len(header)]
        if len(values) != len(header) or not all(v.isdigit() for v in values):
            raise SystemExit('Malformed IRQ counters')
        counts.extend(map(int, values))
    if not counts:
        raise SystemExit('No matching decoder IRQ; stop')
    return sum(counts)


if __name__ == '__main__':
    current = total(sys.stdin, sys.argv[1])
    if len(sys.argv) == 2:
        print(current)
    else:
        delta = current - int(sys.argv[2])
        print(f'IRQ after={current} delta={delta}')
        if delta <= 0:
            raise SystemExit('No decoder IRQ increase; stop')
