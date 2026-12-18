#!/usr/bin/env python3
"""Merges per-area GeoJSON files into the app's dataset.

    python3 tool/merge_geojson.py data/*/*.geojson -o assets/data/beaches.geojson

Feature ids must be unique across areas (each source prefixes its own).
Beaches with status "unknown" (data/obala: every beach on the coast, no legal
status) are dropped where a beach with a known status already covers the spot,
so the same beach never shows twice.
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


DUPLICATE_M = 150


def _anchor(g: dict):
    if g.get("type") == "Point":
        return tuple(g["coordinates"][:2])
    rings = _rings(g)
    if not rings:
        return None
    ring = max(rings, key=len)
    pts = ring[:-1] or ring
    return (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))


def _rings(g: dict) -> list:
    if g.get("type") == "Polygon":
        return [g["coordinates"][0]]
    if g.get("type") == "MultiPolygon":
        return [p[0] for p in g["coordinates"]]
    return []


def _inside(ring: list, p) -> bool:
    inside, j = False, len(ring) - 1
    for i in range(len(ring)):
        (xi, yi), (xj, yj) = ring[i][:2], ring[j][:2]
        if (yi > p[1]) != (yj > p[1]) and p[0] < (xj - xi) * (p[1] - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def _metres(a, b) -> float:
    kx = 111320 * math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * kx, (a[1] - b[1]) * 110540)


def _anchors(feat: dict) -> list:
    """Pin plus outline centroid(s): where the app could show this beach."""
    g = feat.get("geometry") or {}
    pts = [tuple(feat["properties"]["pin"][:2])] if feat["properties"].get("pin") else []
    a = _anchor(g)
    return pts + ([a] if a else [])


def overlaps(unknown: dict, known: dict) -> bool:
    ug, kg = unknown.get("geometry") or {}, known.get("geometry") or {}
    ua, ka = _anchors(unknown), _anchors(known)
    if any(_metres(a, b) <= DUPLICATE_M for a in ua for b in ka):
        return True
    if any(_inside(r, p) for r in _rings(ug) for p in ka):
        return True
    return any(_inside(r, p) for r in _rings(kg) for p in ua)


def drop_duplicates(features: list) -> tuple[list, int]:
    known = [f for f in features if f["properties"].get("status") != "unknown"]
    grid: dict = {}
    for f in known:
        for a in _anchors(f):
            grid.setdefault((int(a[0] * 50), int(a[1] * 50)), []).append(f)
    out, dropped = [], 0
    for f in features:
        if f["properties"].get("status") == "unknown":
            cand = {id(k): k for a in _anchors(f)
                    for dx in (-2, -1, 0, 1, 2) for dy in (-2, -1, 0, 1, 2)
                    for k in grid.get((int(a[0] * 50) + dx, int(a[1] * 50) + dy), ())}
            same = next((k for k in cand.values() if overlaps(f, k)), None)
            if same is not None:
                _inherit(same["properties"], f["properties"])
                dropped += 1
                continue
        out.append(f)
    return out, dropped


def _inherit(known: dict, unknown: dict) -> None:
    """The known beach keeps its own data but gains the mapped beach's
    surface and amenities (used by the app's filters)."""
    for key in ("features", "facilities"):
        extra = [v for v in unknown.get(key) or [] if v not in (known.get(key) or [])]
        if extra:
            known[key] = list(known.get(key) or []) + extra
    if unknown.get("beachType") and not known.get("beachType"):
        known["beachType"] = unknown["beachType"]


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
    features, dropped = drop_duplicates(features)
    if dropped:
        print(f"{dropped} unknown-status beaches dropped (covered by known ones)", file=sys.stderr)
    with open(a.output, "w", encoding="utf-8") as f:
        json.dump({"type": "FeatureCollection", "name": "pomorsko_dobro", "features": features},
                  f, ensure_ascii=False, separators=(",", ":"))
    print(f"{len(features)} → {a.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
