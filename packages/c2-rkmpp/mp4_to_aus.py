#!/usr/bin/env python3
"""Convert an AVC MP4 track to little-endian uint32-length-prefixed Annex B AU records."""
import struct
import sys


def iter_boxes(buf, start, end):
    pos = start
    while pos + 8 <= end:
        size, kind = struct.unpack_from(">I4s", buf, pos)
        hdr = 8
        if size == 1:
            size = struct.unpack_from(">Q", buf, pos + 8)[0]
            hdr = 16
        elif size == 0:
            size = end - pos
        if size < hdr or pos + size > end:
            break
        yield kind, pos + hdr, pos + size
        pos += size


def find_box(buf, start, end, path):
    for kind, body, limit in iter_boxes(buf, start, end):
        if kind == path[0]:
            if len(path) == 1:
                return body, limit
            found = find_box(buf, body, limit, path[1:])
            if found:
                return found
    return None


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: mp4_to_aus.py input.mp4 output.aus")
    data = open(sys.argv[1], "rb").read()
    moov = find_box(data, 0, len(data), [b"moov"])
    assert moov, "moov not found"
    stbl = None
    for kind, body, limit in iter_boxes(data, *moov):
        if kind != b"trak":
            continue
        hdlr = find_box(data, body, limit, [b"mdia", b"hdlr"])
        if hdlr and data[hdlr[0] + 8:hdlr[0] + 12] == b"vide":
            stbl = find_box(data, body, limit, [b"mdia", b"minf", b"stbl"])
            break
    assert stbl, "video stbl not found"

    stsd = find_box(data, *stbl, [b"stsd"])
    avc1 = find_box(data, stsd[0] + 8, stsd[1], [b"avc1"])
    avcc = find_box(data, avc1[0] + 78, avc1[1], [b"avcC"])
    assert avcc, "avcC not found"
    p = avcc[0]
    nal_len_size = (data[p + 4] & 3) + 1
    p += 5
    csd = bytearray()
    for _ in range(2):
        count = data[p] & (0x1F if _ == 0 else 0xFF)
        p += 1
        for _ in range(count):
            n = struct.unpack_from(">H", data, p)[0]
            p += 2
            csd += b"\x00\x00\x00\x01" + data[p:p + n]
            p += n

    stsz = find_box(data, *stbl, [b"stsz"])
    sample_size, sample_count = struct.unpack_from(">II", data, stsz[0] + 4)
    sizes = [sample_size] * sample_count if sample_size else list(
        struct.unpack_from(f">{sample_count}I", data, stsz[0] + 12)
    )

    stsc = find_box(data, *stbl, [b"stsc"])
    stsc_count = struct.unpack_from(">I", data, stsc[0] + 4)[0]
    stsc_entries = [
        struct.unpack_from(">III", data, stsc[0] + 8 + i * 12)
        for i in range(stsc_count)
    ]

    stco = find_box(data, *stbl, [b"stco"])
    if stco:
        n_chunks = struct.unpack_from(">I", data, stco[0] + 4)[0]
        chunk_offsets = list(struct.unpack_from(f">{n_chunks}I", data, stco[0] + 8))
    else:
        co64 = find_box(data, *stbl, [b"co64"])
        n_chunks = struct.unpack_from(">I", data, co64[0] + 4)[0]
        chunk_offsets = list(struct.unpack_from(f">{n_chunks}Q", data, co64[0] + 8))

    records = [bytes(csd)]
    sample_idx = 0
    for ci, chunk_off in enumerate(chunk_offsets, 1):
        spc = stsc_entries[0][1]
        for first_chunk, count, _ in stsc_entries:
            if ci >= first_chunk:
                spc = count
        off = chunk_off
        for _ in range(spc):
            if sample_idx >= len(sizes):
                break
            sz = sizes[sample_idx]
            sample_idx += 1
            au = bytearray()
            end = off + sz
            cur = off
            while cur + nal_len_size <= end:
                n = int.from_bytes(data[cur:cur + nal_len_size], "big")
                cur += nal_len_size
                if n == 0 or cur + n > end:
                    break
                au += b"\x00\x00\x00\x01" + data[cur:cur + n]
                cur += n
            records.append(bytes(au))
            off += sz

    with open(sys.argv[2], "wb") as out:
        for rec in records:
            out.write(struct.pack("<I", len(rec)))
            out.write(rec)
    print(f"wrote {len(records)} records (1 CSD + {len(records) - 1} AUs)")


if __name__ == "__main__":
    main()
