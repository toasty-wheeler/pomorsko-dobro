#!/usr/bin/env python3
"""Merges per-area GeoJSON files into the app's dataset.

    python3 tool/merge_geojson.py data/*/*.geojson -o assets/data/beaches.geojson

Feature ids must be unique across areas (each source prefixes its own).
"""
import argparse
import json
import math
import sys


def _simplify(points: list, tol_m: float) -> list:
    """Douglas-Peucker on lon/lat, distances in metres (local approximation)."""
    if len(points) < 5 or tol_m <= 0:
        return points
    lat0 = math.radians(points[0][1])
    kx, ky = 111320 * math.cos(lat0), 110540
    xy = [(p[0] * kx, p[1] * ky) for p in points]
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        (ax, ay), (bx, by) = xy[a], xy[b]
        dx, dy = bx - ax, by - ay
        norm = math.hypot(dx, dy) or 1e-9
        far, idx = 0.0, -1
        for i in range(a + 1, b):
            px, py = xy[i]
            d = abs(dy * (px - ax) - dx * (py - ay)) / norm if (dx or dy) else math.hypot(px - ax, py - ay)
            if d > far:
                far, idx = d, i
        if far > tol_m and idx > 0:
            keep[idx] = True
            stack += [(a, idx), (idx, b)]
    out = [p for p, k in zip(points, keep) if k]
    return out if len(out) >= 4 else points


def simplify_feature(feat: dict, tol_m: float) -> None:
    g = feat.get("geometry") or {}
    r6 = lambda ring: [[round(x, 6), round(y, 6)] for x, y, *_ in ring]
    if g.get("type") == "Polygon":
        g["coordinates"] = [r6(_simplify(ring, tol_m)) for ring in g["coordinates"]]
    elif g.get("type") == "MultiPolygon":
        g["coordinates"] = [[r6(_simplify(ring, tol_m)) for ring in poly] for poly in g["coordinates"]]


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("inputs", nargs="+")
    ap.add_argument("-o", "--output", required=True)
    ap.add_argument("--simplify", type=float, default=0.5,
                    help="tolerance in metres for outline simplification (0 = off)")
    a = ap.parse_args(argv)
    features, seen = [], set()
    for path in a.inputs:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        for feat in data.get("features", []):
            fid = feat.get("properties", {}).get("id")
            if fid in seen:
                print(f"duplicate id {fid} in {path}", file=sys.stderr)
                return 1
            seen.add(fid)
            simplify_feature(feat, a.simplify)
            features.append(feat)
        print(f"{path}: {len(data.get('features', []))}", file=sys.stderr)
    with open(a.output, "w", encoding="utf-8") as f:
        json.dump({"type": "FeatureCollection", "name": "pomorsko_dobro", "features": features},
                  f, ensure_ascii=False, separators=(",", ":"))
    print(f"{len(features)} → {a.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
