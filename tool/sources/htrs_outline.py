#!/usr/bin/env python3
"""Turns numbered boundary points from a concession decision (HTRS96/TM,
EPSG:3765) into a WGS84 GeoJSON outline for the importer's `poligon` column.

    pip install pyproj
    python3 tool/sources/htrs_outline.py points.json 1-20 21-75

points.json: {"1": [E, N], "2": [E, N], ...}. Each range is one ring, in point
order, as listed in the decision. Prints the GeoJSON and each ring's area so it
can be compared with the area stated in the decision.
"""
import json
import sys

from pyproj import Transformer


def ring_area(ring):
    return abs(sum(x1 * y2 - x2 * y1 for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]))) / 2


def main(argv):
    pts = {int(k): v for k, v in json.load(open(argv[0], encoding="utf-8")).items()}
    to_wgs = Transformer.from_crs(3765, 4326, always_xy=True)
    polys = []
    for rng in argv[1:]:
        a, b = map(int, rng.split("-"))
        ring = [pts[k] for k in range(a, b + 1)]
        print(f"points {rng}: {ring_area(ring):.0f} m²", file=sys.stderr)
        ll = [[round(c, 7) for c in to_wgs.transform(x, y)] for x, y in ring]
        polys.append([ll + [ll[0]]])
    print(json.dumps({"type": "MultiPolygon", "coordinates": polys}, separators=(",", ":")))


if __name__ == "__main__":
    main(sys.argv[1:])
