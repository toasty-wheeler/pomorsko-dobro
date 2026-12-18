#!/usr/bin/env python3
"""Every known beach on the Croatian coast, without legal status.

    python3 tool/sources/coast_beaches.py --sea assets/data/sea_quality.json \
        -o data/obala/obala.geojson [--overpass-json saved.json]

Two sources:
  * OpenStreetMap: natural=beach within 250 m of the coastline (Overpass API,
    ODbL). Outlines for ways and multipolygon relations, points for nodes.
  * IZOR bathing-water testing sites (see sea_quality.py): each is a named
    swimming spot; those with no OSM beach within MATCH_M become point beaches.

All features get status "unknown" = nothing registered here. Only concessions
and permits are registered, so the app shows these as public (general use),
with a note that its concession/permit data is not complete. merge_geojson.py
drops them where a beach with a known status already covers the spot.
Town/county come from the nearest IZOR site, since OSM beaches rarely carry
addresses.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
import urllib.parse
import urllib.request

OVERPASS = "https://overpass-api.de/api/interpreter"
UA = "pomorsko-dobro-data-tool (+https://github.com/toasty-wheeler/pomorsko-dobro)"
QUERY = """[out:json][timeout:240];
area["ISO3166-1"="HR"][admin_level=2]->.a;
way[natural=coastline](area.a)->.c;
nwr[natural=beach](area.a)(around.c:250);
out geom;"""

MATCH_M = 200      # IZOR site this close to an OSM beach = same beach
PLACE_M = 3000     # nearest IZOR site within this gives the town
COUNTY_M = 25000   # ... and within this the county
SOURCE_OSM = "OpenStreetMap (© suradnici OSM, ODbL)"
SOURCE_IZOR = "IZOR – točka ispitivanja kakvoće mora"

SURFACE = {
    "sand": "pješčana", "fine_gravel": "sitni šljunak", "gravel": "šljunčana",
    "pebblestone": "šljunčana", "shingle": "šljunčana", "rock": "stjenovita",
    "rocky": "stjenovita", "stone": "kamena", "concrete": "betonirana",
    "paving_stones": "uređena (popločena)", "grass": "travnata",
}


# Filter codes the app understands (lib/models/beach.dart, BeachFeature).
SURFACE_CODE = {
    "sand": "sand",
    "pebblestone": "pebble", "gravel": "pebble", "fine_gravel": "pebble", "shingle": "pebble",
    "rock": "rock", "rocky": "rock", "stone": "rock", "bare_rock": "rock",
    "concrete": "paved", "paving_stones": "paved", "paved": "paved",
    "cobblestone": "paved", "asphalt": "paved",
}


def features_of(tags: dict) -> tuple[list[str], list[str]]:
    """OSM tags -> (filter codes, facility labels shown in the panel)."""
    codes, labels = [], []
    for part in (tags.get("surface") or "").split(";"):
        code = SURFACE_CODE.get(part.strip())
        if code and code not in codes:
            codes.append(code)
    if tags.get("nudism") in ("yes", "designated", "customary", "obligatory"):
        codes.append("naturist"); labels.append("naturistička")
    if tags.get("dog") in ("yes", "designated", "leashed"):
        codes.append("dogs"); labels.append("psi dopušteni")
    if tags.get("wheelchair") in ("yes", "designated"):
        codes.append("wheelchair"); labels.append("pristup za invalidska kolica")
    elif tags.get("wheelchair") == "limited":
        codes.append("wheelchair"); labels.append("djelomično pristupačna za kolica")
    if tags.get("lifeguard") == "yes" or tags.get("supervised") == "yes":
        codes.append("lifeguard"); labels.append("spasilac")
    if tags.get("shower") == "yes":
        codes.append("shower"); labels.append("tuš")
    return codes, labels


def fetch_overpass() -> dict:
    body = urllib.parse.urlencode({"data": QUERY}).encode()
    req = urllib.request.Request(OVERPASS, data=body, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=300) as r:
        return json.loads(r.read().decode("utf-8"))


def metres(a: tuple, b: tuple) -> float:
    """Equirectangular distance between (lon, lat) pairs, fine below ~50 km."""
    kx = 111320 * math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * kx, (a[1] - b[1]) * 110540)


def ring_contains(ring: list, p: tuple) -> bool:
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        (xi, yi), (xj, yj) = ring[i][:2], ring[j][:2]
        if (yi > p[1]) != (yj > p[1]) and p[0] < (xj - xi) * (p[1] - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def join_rings(segments: list[list]) -> list[list]:
    """Join open member ways of a multipolygon into closed rings."""
    segs = [s[:] for s in segments if len(s) >= 2]
    rings = []
    while segs:
        ring = segs.pop(0)
        changed = True
        while ring[0] != ring[-1] and changed:
            changed = False
            for i, s in enumerate(segs):
                if s[0] == ring[-1]:
                    ring += s[1:]
                elif s[-1] == ring[-1]:
                    ring += s[-2::-1]
                elif s[-1] == ring[0]:
                    ring = s[:-1] + ring
                elif s[0] == ring[0]:
                    ring = s[:0:-1] + ring
                else:
                    continue
                segs.pop(i)
                changed = True
                break
        if ring[0] == ring[-1] and len(ring) >= 4:
            rings.append(ring)
    return rings


def geometry(el: dict) -> dict | None:
    ll = lambda pts: [[round(p["lon"], 6), round(p["lat"], 6)] for p in pts]
    if el["type"] == "node":
        return {"type": "Point", "coordinates": [round(el["lon"], 6), round(el["lat"], 6)]}
    if el["type"] == "way":
        pts = ll(el.get("geometry") or [])
        if len(pts) >= 4 and pts[0] == pts[-1]:
            return {"type": "Polygon", "coordinates": [pts]}
        if pts:  # an open way (beach drawn as a line): use its middle point
            return {"type": "Point", "coordinates": pts[len(pts) // 2]}
        return None
    if el["type"] == "relation":
        outers = [ll(m.get("geometry") or []) for m in el.get("members", [])
                  if m.get("type") == "way" and m.get("role") in ("outer", "")]
        rings = join_rings(outers)
        if rings:
            return {"type": "MultiPolygon", "coordinates": [[r] for r in rings]}
    return None


def anchor(geom: dict) -> tuple:
    """A representative (lon, lat) of a geometry: point, or largest ring's centroid."""
    if geom["type"] == "Point":
        return tuple(geom["coordinates"])
    rings = [geom["coordinates"][0]] if geom["type"] == "Polygon" else [p[0] for p in geom["coordinates"]]
    ring = max(rings, key=len)
    pts = ring[:-1] or ring
    return (sum(p[0] for p in pts) / len(pts), sum(p[1] for p in pts) / len(pts))


def outer_rings(geom: dict) -> list:
    if geom["type"] == "Polygon":
        return [geom["coordinates"][0]]
    if geom["type"] == "MultiPolygon":
        return [p[0] for p in geom["coordinates"]]
    return []


def near_geom(geom: dict, p: tuple, within: float) -> bool:
    """True when p is inside the outline or within `within` m of its anchor/vertices."""
    if any(ring_contains(r, p) for r in outer_rings(geom)):
        return True
    if metres(anchor(geom), p) <= within:
        return True
    return any(metres(tuple(v[:2]), p) <= within for r in outer_rings(geom) for v in r[::3])


class SiteIndex:
    """Nearest IZOR site lookup on a coarse grid (about 5 km cells)."""

    def __init__(self, sites: list[dict]):
        self.cells: dict = {}
        for s in sites:
            self.cells.setdefault(self._key(s["lng"], s["lat"]), []).append(s)

    @staticmethod
    def _key(lon, lat):
        return (int(lon * 20), int(lat * 20))

    def nearest(self, p: tuple, radius_m: float):
        kx, ky = self._key(*p)
        r = int(radius_m / 5000) + 1
        best, best_d = None, radius_m
        for dx in range(-r, r + 1):
            for dy in range(-r, r + 1):
                for s in self.cells.get((kx + dx, ky + dy), ()):
                    d = metres(p, (s["lng"], s["lat"]))
                    if d <= best_d:
                        best, best_d = s, d
        return best, best_d


def osm_feature(el: dict, sites: SiteIndex) -> dict | None:
    geom = geometry(el)
    if geom is None:
        return None
    tags = el.get("tags", {})
    p = anchor(geom)
    site, d = sites.nearest(p, COUNTY_M)
    codes, facilities = features_of(tags)
    props = {
        "id": f"osm-{el['type'][0]}{el['id']}",
        "name": tags.get("name:hr") or tags.get("name") or "Plaža bez imena",
        "status": "unknown",
        "beachType": SURFACE.get((tags.get("surface") or "").split(";")[0].strip()),
        "facilities": facilities,
        "features": codes,
        "source": SOURCE_OSM,
        "osm": f"https://www.openstreetmap.org/{el['type']}/{el['id']}",
    }
    if site:
        if d <= PLACE_M:
            props["place"] = site["place"] or site["town"]
            props["municipality"] = site["town"]
        props["county"] = site["county"]
    return {"type": "Feature", "properties": {k: v for k, v in props.items() if v not in (None, [])},
            "geometry": geom}


def izor_feature(s: dict) -> dict:
    return {
        "type": "Feature",
        "properties": {
            "id": f"izor-{s['id']}",
            "name": s["name"] or "Plaža bez imena",
            "status": "unknown",
            "place": s["place"] or s["town"],
            "municipality": s["town"],
            "county": s["county"],
            "source": SOURCE_IZOR,
        },
        "geometry": {"type": "Point", "coordinates": [s["lng"], s["lat"]]},
    }


def build(overpass: dict, sites_list: list[dict]) -> list[dict]:
    sites = SiteIndex(sites_list)
    feats = [f for el in overpass.get("elements", []) if (f := osm_feature(el, sites))]
    # Grid of OSM features for the IZOR matching step.
    grid: dict = {}
    for f in feats:
        lon, lat = anchor(f["geometry"])
        grid.setdefault((int(lon * 100), int(lat * 100)), []).append(f)
    for s in sites_list:
        p = (s["lng"], s["lat"])
        kx, ky = int(p[0] * 100), int(p[1] * 100)
        nearby = [f for dx in (-1, 0, 1) for dy in (-1, 0, 1) for f in grid.get((kx + dx, ky + dy), ())]
        if not any(near_geom(f["geometry"], p, MATCH_M) for f in nearby):
            feats.append(izor_feature(s))
    return feats


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--sea", required=True, help="sea_quality.json snapshot")
    ap.add_argument("--overpass-json", help="use a saved Overpass response instead of fetching")
    ap.add_argument("-o", "--output", required=True)
    a = ap.parse_args(argv)
    if a.overpass_json:
        with open(a.overpass_json, encoding="utf-8") as f:
            overpass = json.load(f)
    else:
        overpass = fetch_overpass()
    with open(a.sea, encoding="utf-8") as f:
        sites = json.load(f)["sites"]
    feats = build(overpass, sites)
    with open(a.output, "w", encoding="utf-8") as f:
        json.dump({"type": "FeatureCollection", "name": "obala", "features": feats},
                  f, ensure_ascii=False, separators=(",", ":"))
    n_izor = sum(1 for x in feats if x["properties"]["id"].startswith("izor-"))
    print(f"{len(feats) - n_izor} OSM + {n_izor} IZOR-only beaches -> {a.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
