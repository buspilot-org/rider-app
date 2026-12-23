#!/usr/bin/env python3
"""Builds assets/geo/prefectures.json: simplified outlines of Japan's 47
prefectures, so the phone itself can tell which area files are near it
(rider-app#144). The position is never sent for this.

Source: Natural Earth 1:10m "Admin 1 - States, Provinces" (public domain,
https://www.naturalearthdata.com/), as the .shp and .dbf of the unpacked
download. Standard library only.

    tool/prefecture_outlines.py path/to/ne_10m_admin_1_states_provinces

Format: {"jp-01": [[lon, lat, lon, lat, ...], ...], ...}, in hundredths of a
degree (about 1 km). A ring of one point is a small island.
"""
import json
import struct
import sys

TOLERANCE = 0.015  # degrees, about 1.5 km; the app looks 10 km around


# Natural Earth has the Amami islands in Okinawa; they belong to Kagoshima.
# The middle of each: Amami Oshima, Kakeroma, Kikai, Tokunoshima,
# Okinoerabu, Yoron.
AMAMI = [(129.44, 28.32), (129.28, 28.12), (129.98, 28.32), (128.96, 27.79), (128.59, 27.39), (128.43, 27.05)]
# Kitayama, a village of Wakayama between Nara and Mie, is not in the source.
EXTRA = {'jp-30': [[13597, 3393]]}


def dbf_rows(path):
    d = open(path, 'rb').read()
    count, header, size = struct.unpack('<IHH', d[4:12])
    fields, at, pos = [], 32, 1
    while d[at] != 0x0D:
        name = d[at:at + 11].split(b'\0')[0].decode()
        fields.append((name, pos, d[at + 16]))
        pos += d[at + 16]
        at += 32
    for i in range(count):
        row = d[header + i * size:header + (i + 1) * size]
        yield {n: row[p:p + w].decode('utf-8', 'replace').strip(' \0') for n, p, w in fields}


def shp_rings(path):
    d = open(path, 'rb').read()
    at = 100
    while at < len(d):
        words = struct.unpack('>I', d[at + 4:at + 8])[0]
        r = d[at + 8:at + 8 + words * 2]
        at += 8 + words * 2
        if struct.unpack('<I', r[:4])[0] == 0:
            yield []
            continue
        parts, points = struct.unpack('<II', r[36:44])
        starts = list(struct.unpack(f'<{parts}I', r[44:44 + 4 * parts])) + [points]
        xy = struct.unpack(f'<{2 * points}d', r[44 + 4 * parts:44 + 4 * parts + 16 * points])
        yield [[(xy[2 * i], xy[2 * i + 1]) for i in range(a, b)] for a, b in zip(starts, starts[1:])]


def simplify(p):
    """Douglas-Peucker, without recursion."""
    keep, stack = {0, len(p) - 1}, [(0, len(p) - 1)]
    while stack:
        a, b = stack.pop()
        (ax, ay), (bx, by) = p[a], p[b]
        dx, dy = bx - ax, by - ay
        n = dx * dx + dy * dy
        best, at = 0.0, None
        for i in range(a + 1, b):
            x, y = p[i]
            t = 0 if n == 0 else max(0, min(1, ((x - ax) * dx + (y - ay) * dy) / n))
            m = (x - ax - t * dx) ** 2 + (y - ay - t * dy) ** 2
            if m > best:
                best, at = m, i
        if best > TOLERANCE ** 2:
            keep.add(at)
            stack += [(a, at), (at, b)]
    return [p[i] for i in sorted(keep)]


def main(base):
    out = {}
    for row, rings in zip(dbf_rows(base + '.dbf'), shp_rings(base + '.shp')):
        if row.get('iso_a2') != 'JP':
            continue
        done = []
        for ring in rings:
            pts = []
            for x, y in simplify(ring):
                q = (round(x * 100), round(y * 100))
                if not pts or pts[-1] != q:
                    pts.append(q)
            if len(pts) > 1 and pts[0] == pts[-1]:
                pts.pop()
            if len(pts) < 3:
                pts = pts[:1]
            done.append([v for q in pts for v in q])
        out['jp-' + row['iso_3166_2'].split('-')[1]] = sorted(done, key=len, reverse=True)
    def amami(r):
        lon, lat = sum(r[::2]) / len(r[::2]) / 100, sum(r[1::2]) / len(r[1::2]) / 100
        return any(abs(lon - x) < 0.12 and abs(lat - y) < 0.12 for x, y in AMAMI)

    moved = [r for r in out['jp-47'] if amami(r)]
    assert len(moved) >= len(AMAMI) - 1, len(moved)
    out['jp-47'] = [r for r in out['jp-47'] if not amami(r)]
    out['jp-46'] += moved
    for area, rings in EXTRA.items():
        out[area] += rings
    assert sorted(out) == [f'jp-{i:02d}' for i in range(1, 48)], sorted(out)
    with open('assets/geo/prefectures.json', 'w') as f:
        json.dump(dict(sorted(out.items())), f, separators=(',', ':'))
        f.write('\n')


main(sys.argv[1])
