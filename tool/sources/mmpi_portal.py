#!/usr/bin/env python3
"""Everything on the state maritime-domain portal (pomorsko-dobro.mmpi.hr).

    python3 tool/sources/mmpi_portal.py -o assets/data/maritime.geojson \
        --beaches data/mmpi/mmpi.geojson [--kml-dir saved/]

The portal (Ministarstvo mora, prometa i infrastrukture) is an OpenLayers map
over a GeoServer WMS at /services/wms. That proxy only passes GetMap and
GetFeatureInfo, but GetMap in KML format returns the vector features with all
their attributes, so four requests cover the whole coast:

  mppi_koncesija_podrucje       concession areas granted by the state
                                (marinas, fish farms, fuel stations, shipyards,
                                infrastructure, a few beaches ...)
  mppi_potkoncesija_podrucje    sub-concessions inside them
  mppi_lucko_podrucje           port areas
  mppi_pomorsko_dobro_podrucje  maritime-domain boundaries determined so far
                                (mostly the landward boundary line)

Output 1 (-o): every feature as a "maritime" overlay feature for the app.
Output 2 (--beaches): concessions whose purpose is a beach, in the beach
dataset format (status "concession"), for merge_geojson.py.
"""
from __future__ import annotations

import argparse
import html
import json
import os
import re
import sys
import urllib.parse
import urllib.request

WMS = "https://pomorsko-dobro.mmpi.hr/services/wms"
PORTAL = "https://pomorsko-dobro.mmpi.hr/"
UA = "beach-map-data-tool/1.0"
BBOX = "13.0,42.2,19.6,46.6"  # lon/lat, the whole Croatian coast
SOURCE = "Ministarstvo mora, prometa i infrastrukture – pomorsko-dobro.mmpi.hr"
LAYERS = {
    "mppi_koncesija_podrucje": "concession",
    "mppi_potkoncesija_podrucje": "subconcession",
    "mppi_lucko_podrucje": "port",
    "mppi_pomorsko_dobro_podrucje": "boundary",
}

# Concession purpose (namjena_koncesije) -> category code used by the app.
PURPOSE = [
    ("PLAŽA", "beach"),
    ("NAUTIČKOG TURIZMA", "marina"),
    ("SPORTSKA LUKA", "sport_port"),
    ("UZGOJ RIBE", "aquaculture"),
    ("BENZINSKA", "fuel"),
    ("BRODOGRADILIŠ", "shipyard"),
    ("INDUSTRIJSKA LUKA", "industrial_port"),
    ("RIBARSKA LUKA", "fishing_port"),
    ("JAVNI PROMET", "public_port"),
    ("NE OBAVLJAJU RADI STJECANJA DOBITI", "nonprofit"),
    ("INFRASTRUKTURE", "infrastructure"),
]


def fetch_kml(layer: str) -> str:
    q = urllib.parse.urlencode({
        "SERVICE": "WMS", "VERSION": "1.1.1", "REQUEST": "GetMap",
        "LAYERS": f"mppi:{layer}", "STYLES": "", "SRS": "EPSG:4326",
        "BBOX": BBOX, "WIDTH": 1024, "HEIGHT": 700,
        "FORMAT": "application/vnd.google-earth.kml+xml",
        "format_options": "KMSCORE:100;KMATTR:true;mode:download",
    })
    req = urllib.request.Request(f"{WMS}?{q}", headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=180) as r:
        return r.read().decode("utf-8")


def clean(s) -> str:
    return re.sub(r"\s+", " ", str(s or "")).strip()


def coords(text: str) -> list:
    out = []
    for c in text.split():
        x, y = c.split(",")[:2]
        out.append([round(float(x), 6), round(float(y), 6)])
    return out


def placemarks(kml: str):
    """(id, attributes, geometry) for each KML placemark."""
    for pm in re.findall(r"<Placemark\b.*?</Placemark>", kml, re.S):
        fid = re.search(r'<Placemark id="([^"]*)"', pm)
        desc = re.search(r"<description>(.*?)</description>", pm, re.S)
        attrs = {}
        if desc:
            d = html.unescape(desc.group(1))
            for k, v in re.findall(
                    r'atr-name">([^<]*)</span>:</strong>\s*<span class="atr-value">(.*?)</span>',
                    d, re.S):
                if not k.endswith((".keyword", ".raw")):
                    attrs[k] = html.unescape(v).strip()
        polys = []
        for poly in re.findall(r"<Polygon>(.*?)</Polygon>", pm, re.S):
            rings = [coords(r) for r in re.findall(r"<coordinates>(.*?)</coordinates>", poly, re.S)]
            if rings and len(rings[0]) >= 4:
                polys.append(rings)
        lines = [coords(l) for l in re.findall(
            r"<LineString>.*?<coordinates>(.*?)</coordinates>", pm, re.S)]
        lines = [l for l in lines if len(l) >= 2]
        if polys:
            geom = ({"type": "Polygon", "coordinates": polys[0]} if len(polys) == 1
                    else {"type": "MultiPolygon", "coordinates": polys})
        elif lines:
            geom = ({"type": "LineString", "coordinates": lines[0]} if len(lines) == 1
                    else {"type": "MultiLineString", "coordinates": lines})
        else:
            continue
        yield (fid.group(1) if fid else ""), attrs, geom


def category(kind: str, attrs: dict) -> str:
    if kind != "concession":
        return kind
    purpose = attrs.get("namjena_koncesije", "").upper()
    for key, code in PURPOSE:
        if key in purpose:
            return code
    return "other"


def decisions(raw: str) -> list[dict]:
    try:
        items = json.loads(raw or "[]")
    except json.JSONDecodeError:
        return []
    return [{"name": clean(i.get("naziv_odluke")), "url": i.get("link_odluke") or ""}
            for i in items if isinstance(i, dict) and i.get("naziv_odluke")]


def iso_date(s: str) -> str | None:
    m = re.match(r"(\d{1,2})\.(\d{1,2})\.(\d{4})", s or "")
    return f"{m[3]}-{int(m[2]):02d}-{int(m[1]):02d}" if m else None


LOWER = set("""za i u na do od s sa iz pod kod te dio dijela dio obale obala obalni
    kraja područje područja predio predjelu uvala uvali uvale otok otoku otoka grad grada
    općina općine luka luke lučko lučkog plaža plaže naselje naselja ispred iza između
    oko prema nasuprot cijelom dijelu duž rt rta poluotok poluotoku zaljev zaljevu
    lokacija lokaciji hotel hotela kampa kamp marina marine more mora pomorsko dobro
    pomorskog dobra granica granice zona zone sjeverni južni istočni zapadni
    sjeverno južno istočno zapadno dio""".split())
ABBR = {"lpn", "lp", "lnt", "lpp", "np", "zop", "ac", "tc", "tn", "hep", "ina"}


def title_case(s: str) -> str:
    """All-caps register names -> sentence case with place names capitalised:
    'K.O. SUKOŠAN, LPN - LUKA SUKOŠAN, OPĆINA SUKOŠAN' ->
    'K.o. Sukošan, LPN - luka Sukošan, općina Sukošan'."""
    s = clean(s)
    if s and s == s.upper() and any(c.isalpha() for c in s):
        s = _recase(s)
    return re.sub(r"K\.\s?O\.", "K.o.", s)


def _recase(s: str) -> str:
    # Capitalise every word except common nouns and particles, which read
    # better in lower case ("K.o. Gruž, predio Solitudo, grad Dubrovnik").
    def word(m):
        w = m[0].lower()
        if w in LOWER:
            return w
        if w in ABBR:
            return w.upper()
        return w[0].upper() + w[1:]
    s = re.sub(r"[^\W\d_]+", word, s)
    return s[0].upper() + s[1:]


def proper(s: str) -> str:
    """'MALI LOŠINJ' -> 'Mali Lošinj', 'PRIMORSKO-GORANSKA ŽUPANIJA' ->
    'Primorsko-goranska županija'."""
    s = clean(s)
    if not s or s != s.upper():
        return s
    if "ŽUPANIJ" in s:
        return s[0] + s[1:].lower()
    return " ".join(w.lower() if w in ("I", "U", "NA") else w[0] + w[1:].lower()
                    for w in s.split(" ") if w)


def maritime_feature(layer: str, fid: str, a: dict, geom: dict) -> dict:
    kind = LAYERS[layer]
    cat = category(kind, a)
    p = {
        "id": "mmpi-" + (fid.split(".")[-1] or a.get("unit_id", "")),
        "kind": kind,
        "category": cat,
        "name": clean(a.get("naziv_podrucja") or a.get("naziv_predmeta")
                      or a.get("naziv_lokacije") or a.get("naziv_koncesije")),
        "title": clean(a.get("naziv_koncesije")) or None,
        "purpose": clean(a.get("namjena_koncesije")) or None,
        "holder": clean(a.get("koncesionar") or a.get("potkoncesionar")) or None,
        "validTo": iso_date(a.get("datum_zavrsetka", "")),
        "decisions": decisions(a.get("odluke", "")),
        "file": clean(a.get("klasa_predmeta")) or None,
        "ko": clean(a.get("katastarska_opcina")) or None,
        "municipality": proper(a.get("opcina_grad", "")) or None,
        "county": proper(a.get("zupanija")) or None,
        "wholeArea": (a.get("pd_cijelom_povrsinom") or "").lower() in ("true", "1", "da") or None,
    }
    if kind == "boundary":
        p["name"] = title_case(a.get("naziv_predmeta") or a.get("naziv_lokacije"))
        p["place"] = clean(a.get("naziv_lokacije")) or None
    if kind == "port":
        p["name"] = title_case(a.get("naziv_predmeta"))
    return {"type": "Feature",
            "properties": {k: v for k, v in p.items() if v not in (None, [], "")},
            "geometry": geom}


def beach_feature(m: dict, updated: str) -> dict:
    """A concession beach from the portal, in the beach dataset format."""
    p = m["properties"]
    decs = p.get("decisions", [])
    props = {
        "id": p["id"],
        "name": p["name"],
        "status": "concession",
        "place": p.get("municipality"),
        "municipality": p.get("municipality"),
        "county": p.get("county"),
        "concession": {
            "holder": re.sub(r",\s*OIB:\s*\d+", "", p.get("holder", "")) or None,
            "activity": "Gospodarsko korištenje morske plaže",
            "validTo": p.get("validTo"),
            "grantor": "Vlada Republike Hrvatske",
            "decision": "; ".join(d["name"] for d in decs) or None,
        },
        "note": "Granica koncesije preuzeta s državnog portala pomorskog dobra (MMPI).",
        "source": SOURCE + (" – " + decs[-1]["url"] if decs and decs[-1]["url"] else ""),
        "updated": updated,
    }
    props["concession"] = {k: v for k, v in props["concession"].items() if v}
    return {"type": "Feature",
            "properties": {k: v for k, v in props.items() if v},
            "geometry": m["geometry"]}


def build(kmls: dict[str, str], updated: str) -> tuple[list, list]:
    out = []
    for layer in LAYERS:
        for fid, a, geom in placemarks(kmls.get(layer, "")):
            out.append(maritime_feature(layer, fid, a, geom))
    beaches = [beach_feature(m, updated) for m in out if m["properties"]["category"] == "beach"]
    return out, beaches


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("-o", "--output", required=True, help="overlay GeoJSON for the app")
    ap.add_argument("--beaches", help="concession beaches in the beach dataset format")
    ap.add_argument("--kml-dir", help="read <layer>.kml from here instead of fetching")
    ap.add_argument("--updated", default=None, help="date stamp (default: today)")
    a = ap.parse_args(argv)
    import datetime
    updated = a.updated or datetime.date.today().isoformat()
    kmls = {}
    for layer in LAYERS:
        if a.kml_dir:
            with open(os.path.join(a.kml_dir, layer + ".kml"), encoding="utf-8") as f:
                kmls[layer] = f.read()
        else:
            kmls[layer] = fetch_kml(layer)
    feats, beaches = build(kmls, updated)
    with open(a.output, "w", encoding="utf-8") as f:
        json.dump({"type": "FeatureCollection", "name": "maritime", "updated": updated,
                   "source": SOURCE, "features": feats},
                  f, ensure_ascii=False, separators=(",", ":"))
    if a.beaches:
        os.makedirs(os.path.dirname(a.beaches) or ".", exist_ok=True)
        with open(a.beaches, "w", encoding="utf-8") as f:
            json.dump({"type": "FeatureCollection", "name": "mmpi", "features": beaches},
                      f, ensure_ascii=False, indent=1)
    from collections import Counter
    c = Counter(x["properties"]["category"] for x in feats)
    print(f"{len(feats)} features ({dict(c)}), {len(beaches)} beaches -> {a.output}",
          file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
