#!/usr/bin/env python3
"""Pomorsko dobro – concession register importer.

Turns a CSV export of beach concessions (Registar koncesija, county or city
concession decisions, koncesijska odobrenja) into the GeoJSON the app reads.
Parcel shapes come from Državna geodetska uprava's anonymous INSPIRE WFS
(the same parcels as https://oss.uredjenazemlja.hr/map).

Standard library only (Python 3.9+). Examples:

    python3 tool/import_concessions.py koncesije.csv -o beaches.geojson
    python3 tool/import_concessions.py --template > koncesije.csv
    python3 tool/import_concessions.py koncesije.csv --offline   # cache only

DGU answers slowly (~15 s per request), so parcel lookups are batched per
cadastral municipality, scoped to its bounding box, and cached in
tool/.dgu_cache.json; re-runs only fetch what is new.
"""

from __future__ import annotations

import argparse
import csv
import io
import json
import os
import re
import ssl
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from datetime import date
from typing import Callable, Optional

WFS_URL = "https://api.uredjenazemlja.hr/services/inspire/cp/wfs"
HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_CACHE = os.path.join(HERE, ".dgu_cache.json")

# Croatia incl. islands, with a margin. Used to catch swapped/typo coordinates.
LAT_RANGE = (42.2, 46.7)
LON_RANGE = (13.0, 19.6)

# --------------------------------------------------------------------------
# Columns
# --------------------------------------------------------------------------

# Canonical field -> accepted header spellings (compared after normalising:
# lower case, no diacritics, only a-z0-9).
ALIASES: dict[str, list[str]] = {
    "id": ["id", "sifra", "oznaka"],
    "name": ["naziv", "name", "naziv_plaze", "plaza", "naziv_lokacije", "lokacija"],
    "status": ["status", "vrsta_upotrebe", "upotreba"],
    "place": ["mjesto", "place", "naselje"],
    "municipality": ["opcina_grad", "opcina", "grad", "jls", "municipality"],
    "county": ["zupanija", "county"],
    "beach_type": ["vrsta_plaze", "beach_type", "tip_plaze"],
    "facilities": ["sadrzaji", "facilities"],
    "holder": ["koncesionar", "holder", "ovlastenik", "nositelj", "korisnik"],
    "holder_oib": ["oib", "oib_koncesionara"],
    "activity": ["djelatnost", "activity", "namjena", "predmet_koncesije", "predmet"],
    "valid_from": ["vrijedi_od", "valid_from", "pocetak", "datum_pocetka", "od"],
    "valid_to": ["vrijedi_do", "valid_to", "istek", "datum_isteka", "do"],
    "area_m2": ["povrsina_m2", "povrsina", "area_m2", "area"],
    "grantor": ["davatelj", "grantor", "davatelj_koncesije"],
    "decision": ["odluka", "decision", "klasa", "broj_odluke", "urbroj"],
    "annual_fee": ["godisnja_naknada", "naknada", "annual_fee"],
    "ko": ["ko", "k_o", "katastarska_opcina", "kat_opcina", "maticni_broj_ko"],
    "kc": ["kc", "k_c", "katastarska_cestica", "cestice", "cestica", "kat_cestica"],
    "lat": ["lat", "latitude", "sirina", "geo_sirina"],
    "lon": ["lon", "lng", "longitude", "duzina", "geo_duzina"],
    "source": ["izvor", "source"],
    "permits": ["dozvole", "permits", "djelatnosti_dozvola", "plan_dozvola"],
    "note": ["napomena", "note", "biljeska", "notes"],
    "polygon": ["poligon", "polygon", "geometrija", "geometry"],
    "updated": ["azurirano", "updated", "datum_azuriranja"],
}

TEMPLATE_HEADER = [
    "id", "naziv", "status", "mjesto", "opcina_grad", "zupanija", "vrsta_plaze",
    "sadrzaji", "koncesionar", "oib", "djelatnost", "vrijedi_od", "vrijedi_do",
    "povrsina_m2", "davatelj", "odluka", "godisnja_naknada", "ko", "kc", "lat",
    "lon", "izvor", "azurirano", "dozvole", "napomena", "poligon",
]

TEMPLATE_ROWS = [
    ["", "PRIMJER – koncesija na česticama", "koncesija", "Bol", "Općina Bol",
     "Splitsko-dalmatinska županija", "uređena", "ležaljke, suncobrani",
     "Primjer d.o.o.", "", "iznajmljivanje ležaljki", "1.1.2024.", "31.12.2033.",
     "4.200", "Splitsko-dalmatinska županija", "KLASA: 342-01/24-01/1",
     "", "Bol", "753/1; 744/1", "", "", "primjer", "2026-12-01"],
    ["", "PRIMJER – javna plaža s koordinatama", "javno", "Brela", "Općina Brela",
     "Splitsko-dalmatinska županija", "prirodna", "", "", "", "", "", "", "", "",
     "", "", "", "", "43,3640", "16,9230", "primjer", ""],
]

STATUS_WORDS = {
    "permit": ["dozvola", "dozvole", "permit", "dozvola na pomorskom dobru",
               "koncesijsko odobrenje", "koncesijsko_odobrenje"],
    "concession": ["koncesija", "concession", "posebna upotreba", "gospodarsko koristenje"],
    "public": ["javno", "javna", "public", "opca upotreba", "opca", "opce dobro"],
}


def norm_key(s: str) -> str:
    s = unicodedata.normalize("NFKD", s.replace("đ", "d").replace("Đ", "D"))
    s = "".join(c for c in s if not unicodedata.combining(c)).lower()
    return re.sub(r"[^a-z0-9]+", "_", s).strip("_")


def map_headers(headers: list[str]) -> tuple[dict[str, str], list[str]]:
    """Returns {canonical: original header} and the headers we don't know."""
    lookup = {norm_key(a): canon for canon, al in ALIASES.items() for a in al}
    mapped: dict[str, str] = {}
    unknown = []
    for h in headers:
        canon = lookup.get(norm_key(h))
        if canon and canon not in mapped:
            mapped[canon] = h
        elif h.strip():
            unknown.append(h)
    return mapped, unknown


# --------------------------------------------------------------------------
# Value parsing
# --------------------------------------------------------------------------

def parse_date(v: str) -> Optional[str]:
    v = v.strip().rstrip(".")
    if not v:
        return None
    m = re.fullmatch(r"(\d{4})-(\d{1,2})-(\d{1,2})(?:[T ].*)?", v)
    if m:
        y, mo, d = map(int, m.groups())
    else:
        m = re.fullmatch(r"(\d{1,2})\s*[./]\s*(\d{1,2})\s*[./]\s*(\d{4})", v)
        if not m:
            raise ValueError(f"nepoznat format datuma '{v}' (koristite 31.12.2030. ili 2030-12-31)")
        d, mo, y = map(int, m.groups())
    try:
        return date(y, mo, d).isoformat()
    except ValueError:
        raise ValueError(f"nepostojeći datum '{v}'") from None


def parse_number(v: str) -> Optional[float]:
    v = v.strip().replace(" ", "").replace("\u00a0", "").replace("m2", "").replace("m²", "")
    if not v:
        return None
    if "," in v and "." in v:
        # The last separator is the decimal one: 4.200,50 or 4,200.50
        if v.rfind(",") > v.rfind("."):
            v = v.replace(".", "").replace(",", ".")
        else:
            v = v.replace(",", "")
    elif "," in v:
        v = v.replace(",", ".")
    elif re.fullmatch(r"\d{1,3}(\.\d{3})+", v):
        v = v.replace(".", "")  # 4.200 = four thousand two hundred
    return float(v)


def parse_status(v: str, has_holder: bool) -> str:
    n = norm_key(v).replace("_", " ")
    if not n:
        return "concession" if has_holder else "public"
    for status, words in STATUS_WORDS.items():
        if n in words:
            return status
    raise ValueError(f"nepoznat status '{v}' (koristite 'javno' ili 'koncesija')")


def split_list(v: str) -> list[str]:
    return [x.strip() for x in re.split(r"[;,\n]", v) if x.strip()]


def norm_parcel(v: str) -> str:
    return re.sub(r"\s+", "", v)


def ring_area(ring: list) -> float:
    """Planar shoelace area (degrees²); only used to compare parcels."""
    return abs(sum(x1 * y2 - x2 * y1 for (x1, y1, *_), (x2, y2, *_) in zip(ring, ring[1:] + ring[:1]))) / 2


def interior_point(ring: list) -> list:
    """A point guaranteed inside the polygon, away from its edges.

    Coastal parcels are often long curved strips whose centroid lies outside
    (in the sea). Scan horizontal lines and take the middle of the widest
    inside segment.
    """
    ys = [p[1] for p in ring]
    lo, hi = min(ys), max(ys)
    best, best_w = None, -1.0
    for k in range(1, 40):
        y = lo + (hi - lo) * k / 40
        xs = sorted(
            x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            for (x1, y1, *_), (x2, y2, *_) in zip(ring, ring[1:] + ring[:1])
            if (y1 > y) != (y2 > y))
        for a, b in zip(xs[::2], xs[1::2]):
            if b - a > best_w:
                best, best_w = [round((a + b) / 2, 7), round(y, 7)], b - a
    return best or [round(sum(p[0] for p in ring) / len(ring), 7), round((lo + hi) / 2, 7)]


def slug(*parts: str) -> str:
    return norm_key("-".join(p for p in parts if p)).replace("_", "-")[:60] or "plaza"


# --------------------------------------------------------------------------
# DGU client (with cache)
# --------------------------------------------------------------------------

class DguClient:
    """Thin WFS client. Uses HTTPS(_)PROXY / SSL_CERT_FILE from the environment."""

    def __init__(self, url: str = WFS_URL, timeout: float = 120, retries: int = 3,
                 log: Callable[[str], None] = lambda m: None):
        self.url, self.timeout, self.retries, self.log = url, timeout, retries, log
        cafile = os.environ.get("SSL_CERT_FILE") or os.environ.get("REQUESTS_CA_BUNDLE")
        self.ctx = ssl.create_default_context(cafile=cafile if cafile and os.path.exists(cafile) else None)

    def get(self, params: dict) -> dict:
        base = {"service": "WFS", "version": "2.0.0", "request": "GetFeature",
                "outputFormat": "application/json"}
        url = self.url + "?" + urllib.parse.urlencode({**base, **params})
        req = urllib.request.Request(url, headers={"User-Agent": "pomorsko-dobro-importer/1.0"})
        for attempt in range(1, self.retries + 1):
            try:
                with urllib.request.urlopen(req, timeout=self.timeout, context=self.ctx) as r:
                    return json.loads(r.read().decode("utf-8"))
            except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as e:
                if attempt == self.retries:
                    raise RuntimeError(f"DGU WFS nije odgovorio: {e}") from e
                wait = 5 * attempt
                self.log(f"  DGU greška ({e}); ponovni pokušaj za {wait} s…")
                time.sleep(wait)
        raise AssertionError("unreachable")


FES = 'xmlns:fes="http://www.opengis.net/fes/2.0"'


def _xml(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


class Cadastre:
    """Resolves cadastral municipalities and parcels, with a JSON cache."""

    def __init__(self, client: Optional[DguClient], cache_path: Optional[str],
                 batch: int = 40, log: Callable[[str], None] = print):
        self.client, self.cache_path, self.batch, self.log = client, cache_path, batch, log
        self.cache = {"ko": {}, "ko_bbox": {}, "parcels": {}}
        if cache_path and os.path.exists(cache_path):
            with open(cache_path, encoding="utf-8") as f:
                self.cache.update(json.load(f))
            self.cache.setdefault("ko_bbox", {})

    def save(self) -> None:
        if self.cache_path:
            tmp = self.cache_path + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                json.dump(self.cache, f, ensure_ascii=False)
            os.replace(tmp, self.cache_path)

    # -- cadastral municipalities ------------------------------------------
    def resolve_ko(self, ko: str) -> list[str]:
        """Name or code -> list of matching codes (maticni broj)."""
        ko = ko.strip()
        if re.fullmatch(r"\d{5,7}", ko):
            return [ko]
        key = ko.upper()
        if key in self.cache["ko"]:
            return self.cache["ko"][key]
        if not self.client:
            raise LookupError(f"k.o. '{ko}' nije u cacheu (pokrenite bez --offline)")
        name = key.replace("!", "!!").replace("*", "!*").replace(".", "!.")
        flt = (f'<fes:Filter {FES}><fes:PropertyIsLike wildCard="*" singleChar="." '
               f'escapeChar="!" matchCase="false"><fes:ValueReference>label</fes:ValueReference>'
               f"<fes:Literal>*-{_xml(name)}</fes:Literal></fes:PropertyIsLike></fes:Filter>")
        data = self.client.get({"typeNames": "cp:CadastralZoning", "count": "20", "FILTER": flt})
        codes = []
        for f in data.get("features", []):
            label = (f.get("properties") or {}).get("label", "")
            code, _, nm = label.partition("-")
            if nm.upper() == key and code not in codes:
                codes.append(code)
                self._remember_bbox(code, f.get("geometry"))
        self.cache["ko"][key] = codes
        return codes

    def ko_name(self, ko: str) -> str:
        """Display name for a k.o. given by name or code ("323748" -> "Poreč")."""
        if not re.fullmatch(r"\d{5,7}", ko.strip()):
            return ko
        for name, codes in self.cache["ko"].items():
            if ko.strip() in codes:
                return name.title()
        return ko

    def _remember_bbox(self, code: str, geom: Optional[dict]) -> None:
        """Stores the k.o. extent (native EPSG:3765) to scope parcel queries."""
        if not geom or not geom.get("coordinates"):
            return
        polys = [geom["coordinates"]] if geom["type"] == "Polygon" else geom["coordinates"]
        pts = [pt for poly in polys for ring in poly for pt in ring]
        xs, ys = [pt[0] for pt in pts], [pt[1] for pt in pts]
        self.cache["ko_bbox"][code] = [min(xs), min(ys), max(xs), max(ys)]

    def ko_bbox(self, code: str) -> Optional[list]:
        if code not in self.cache["ko_bbox"] and self.client:
            flt = (f'<fes:Filter {FES}><fes:PropertyIsLike wildCard="*" singleChar="." '
                   f'escapeChar="!"><fes:ValueReference>label</fes:ValueReference>'
                   f"<fes:Literal>{_xml(code)}-*</fes:Literal></fes:PropertyIsLike></fes:Filter>")
            try:
                data = self.client.get({"typeNames": "cp:CadastralZoning", "count": "5", "FILTER": flt})
            except RuntimeError:
                return None
            for f in data.get("features", []):
                if (f.get("properties") or {}).get("label", "").startswith(code + "-"):
                    self._remember_bbox(code, f.get("geometry"))
        return self.cache["ko_bbox"].get(code)

    # -- parcels -----------------------------------------------------------
    def fetch_parcels(self, refs: list[str]) -> None:
        """Loads every ref ("MB-k.č.") that is not cached yet."""
        todo = [r for r in dict.fromkeys(refs) if r not in self.cache["parcels"]]
        if not todo:
            return
        if not self.client:
            raise LookupError(f"{len(todo)} čestica nije u cacheu (pokrenite bez --offline)")
        # DGU answers a filter on parcel numbers slowly unless it is scoped to an
        # area, so query per cadastral municipality inside its bounding box.
        by_ko: dict[str, list[str]] = {}
        for r in todo:
            by_ko.setdefault(r.split("-", 1)[0], []).append(r)
        chunks = [(code, refs[i:i + self.batch]) for code, refs in by_ko.items()
                  for i in range(0, len(refs), self.batch)]
        for n, (code, chunk) in enumerate(chunks, 1):
            self.log(f"  DGU: čestice {n}/{len(chunks)} (k.o. {code}, {len(chunk)} kom.)…")
            terms = "".join(
                f"<fes:PropertyIsEqualTo><fes:ValueReference>nationalCadastralReference"
                f"</fes:ValueReference><fes:Literal>{_xml(r)}</fes:Literal></fes:PropertyIsEqualTo>"
                for r in chunk)
            bbox = self.ko_bbox(code)
            body = self._scoped(terms if len(chunk) == 1 else f"<fes:Or>{terms}</fes:Or>", bbox)
            data = self.client.get({
                "typeNames": "cp:CadastralParcel", "srsName": "EPSG:4326",
                "count": str(len(chunk) * 4),
                "FILTER": f"<fes:Filter {FES}>{body}</fes:Filter>",
            })
            found = self._parse(data)
            # A parcel split since the source was written ("8502" -> "8502/1".."8502/4"):
            # use all of its sub-parcels, and say so.
            whole = [r for r in chunk if r not in found and "/" not in r.split("-", 1)[1]]
            for k in range(0, len(whole), 10):  # pattern filters are long: small batches
                part = whole[k:k + 10]
                likes = "".join(
                    f'<fes:PropertyIsLike wildCard="*" singleChar="#" escapeChar="!">'
                    f"<fes:ValueReference>nationalCadastralReference</fes:ValueReference>"
                    f"<fes:Literal>{_xml(r)}/*</fes:Literal></fes:PropertyIsLike>" for r in part)
                sub = self._scoped(likes if len(part) == 1 else f"<fes:Or>{likes}</fes:Or>", bbox)
                try:
                    data = self.client.get({
                        "typeNames": "cp:CadastralParcel", "srsName": "EPSG:4326",
                        "count": str(len(part) * 40), "FILTER": f"<fes:Filter {FES}>{sub}</fes:Filter>",
                    })
                except RuntimeError as e:
                    self.log(f"  DGU: provjera podijeljenih čestica nije uspjela ({e})")
                    continue
                parts = self._parse(data)
                for r in part:
                    kids = sorted(k2 for k2 in parts if k2.startswith(r + "/"))
                    if kids:
                        found[r] = {
                            "polygons": [poly for k2 in kids for poly in parts[k2]["polygons"]],
                            "area": sum(parts[k2]["area"] or 0 for k2 in kids),
                            "split_into": [k2.split("-", 1)[1] for k2 in kids],
                        }
            for r in chunk:
                self.cache["parcels"][r] = found.get(r)  # None = does not exist
            self.save()

    @staticmethod
    def _scoped(condition: str, bbox: Optional[list]) -> str:
        """AND a filter condition with the k.o. bounding box (EPSG:3765)."""
        if not bbox:
            return condition
        return (f'<fes:And><fes:BBOX><fes:ValueReference>geometry</fes:ValueReference>'
                f'<gml:Envelope xmlns:gml="http://www.opengis.net/gml/3.2" '
                f'srsName="urn:ogc:def:crs:EPSG::3765">'
                f"<gml:lowerCorner>{bbox[0]:.0f} {bbox[1]:.0f}</gml:lowerCorner>"
                f"<gml:upperCorner>{bbox[2] + 1:.0f} {bbox[3] + 1:.0f}</gml:upperCorner>"
                f"</gml:Envelope></fes:BBOX>{condition}</fes:And>")

    @staticmethod
    def _parse(data: dict) -> dict:
        out = {}
        for f in data.get("features", []):
            p = f.get("properties") or {}
            ref = p.get("nationalCadastralReference")
            geom = f.get("geometry") or {}
            if not ref or geom.get("type") not in ("Polygon", "MultiPolygon"):
                continue
            polys = [geom["coordinates"]] if geom["type"] == "Polygon" else geom["coordinates"]
            out[ref] = {
                "polygons": [[[[round(x, 7), round(y, 7)] for x, y, *_ in ring] for ring in poly]
                             for poly in polys],
                "area": (p.get("areaValue") or {}).get("value"),
            }
        return out

    def parcel(self, ref: str) -> Optional[dict]:
        return self.cache["parcels"].get(ref)


# --------------------------------------------------------------------------
# Import
# --------------------------------------------------------------------------

@dataclass
class Issue:
    row: int
    level: str  # "greška" (row skipped) | "upozorenje"
    message: str
    name: str = ""


@dataclass
class Result:
    features: list = field(default_factory=list)
    issues: list = field(default_factory=list)
    rows: int = 0
    unknown_columns: list = field(default_factory=list)

    @property
    def errors(self):
        return [i for i in self.issues if i.level == "greška"]


def read_csv(path: str) -> tuple[list[str], list[dict]]:
    with open(path, "rb") as f:
        raw = f.read()
    for enc in ("utf-8-sig", "cp1250"):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    first = text.splitlines()[0] if text else ""
    delim = max([";", ",", "\t"], key=first.count)
    reader = csv.DictReader(io.StringIO(text), delimiter=delim)
    return list(reader.fieldnames or []), list(reader)


def import_rows(headers: list[str], rows: list[dict], cadastre: Cadastre,
                today: Optional[date] = None) -> Result:
    today = today or date.today()
    res = Result(rows=len(rows))
    cols, res.unknown_columns = map_headers(headers)
    if "name" not in cols:
        res.issues.append(Issue(0, "greška", "nedostaje stupac 'naziv'"))
        return res

    def get(row: dict, key: str) -> str:
        return (row.get(cols[key]) or "").strip() if key in cols else ""

    # Pass 1: parse rows, collect parcel refs.
    parsed = []
    for i, row in enumerate(rows, start=2):  # row 1 is the header
        if not any((v or "").strip() for v in row.values()):
            continue
        name = get(row, "name")
        rec: dict = {"row": i, "name": name, "refs": []}

        def err(msg: str, level: str = "greška"):
            res.issues.append(Issue(i, level, msg, name))

        if not name:
            err("prazan naziv")
            continue
        try:
            holder = get(row, "holder")
            rec["status"] = parse_status(get(row, "status"), bool(holder))
            rec["valid_from"] = parse_date(get(row, "valid_from"))
            rec["valid_to"] = parse_date(get(row, "valid_to"))
            rec["area"] = parse_number(get(row, "area_m2"))
            lat, lon = parse_number(get(row, "lat")), parse_number(get(row, "lon"))
        except ValueError as e:
            err(str(e))
            continue

        if (lat is None) != (lon is None):
            err("upisana je samo jedna koordinata (lat ili lon)")
            continue
        if lat is not None:
            if LAT_RANGE[0] <= lon <= LAT_RANGE[1] and LON_RANGE[0] <= lat <= LON_RANGE[1]:
                err("lat i lon su zamijenjeni – ispravljeno", "upozorenje")
                lat, lon = lon, lat
            if not (LAT_RANGE[0] <= lat <= LAT_RANGE[1] and LON_RANGE[0] <= lon <= LON_RANGE[1]):
                err(f"koordinate {lat}, {lon} nisu u Hrvatskoj")
                continue
        rec["pin"] = None if lat is None else [lon, lat]

        # Optional surveyed outline (e.g. coordinates listed in the concession decision):
        # a GeoJSON Polygon/MultiPolygon in WGS84 (lon, lat).
        rec["outline"] = []
        raw = get(row, "polygon")
        if raw:
            try:
                g = json.loads(raw)
                polys = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
                for poly in polys:
                    for ring in poly:
                        for lon_, lat_ in ring:
                            if not (LAT_RANGE[0] <= lat_ <= LAT_RANGE[1] and LON_RANGE[0] <= lon_ <= LON_RANGE[1]):
                                raise ValueError(f"točka {lon_}, {lat_} nije u Hrvatskoj")
                rec["outline"] = polys
            except (ValueError, KeyError, TypeError) as e:
                err(f"poligon nije ispravan GeoJSON (WGS84): {e}")
                continue

        if rec["status"] == "concession":
            if not holder:
                err("koncesija bez koncesionara")
                continue
            if rec["valid_to"] and rec["valid_from"] and rec["valid_to"] < rec["valid_from"]:
                err("'vrijedi do' je prije 'vrijedi od'")
                continue
            if not rec["valid_to"]:
                err("koncesija bez datuma isteka", "upozorenje")
            elif rec["valid_to"] < today.isoformat():
                err(f"koncesija je istekla {rec['valid_to']} – app je prikazuje kao javnu",
                    "upozorenje")

        # Parcels: "753/1; 744/1" with the row's k.o., or "3997@Dramalj; 9155@Crikvenica"
        # when one location spans several cadastral municipalities. "dio 1442/1" marks
        # a parcel only partly covered (kept for display and pin placement).
        row_ko = get(row, "ko")
        pairs = []
        for token in split_list(get(row, "kc")):
            kc, _, ko = token.partition("@")
            part = bool(re.match(r"^\s*dio\b", kc, re.I))
            kc = re.sub(r"^\s*dio\s*", "", kc, flags=re.I)
            pairs.append((norm_parcel(kc), ko.strip() or row_ko, part))
        if any(not ko for _, ko, _ in pairs):
            err("upisane su čestice, ali ne i k.o.")
            continue
        failed = False
        for kc, ko, part in pairs:
            try:
                codes = cadastre.resolve_ko(ko)
            except (LookupError, RuntimeError) as e:
                err(str(e))
                failed = True
                break
            if not codes:
                err(f"k.o. '{ko}' ne postoji u DGU – upišite matični broj k.o.")
                failed = True
                break
            if len(codes) > 1:
                err(f"k.o. '{ko}' je dvoznačna ({', '.join(codes)}) – upišite matični broj")
                failed = True
                break
            rec["refs"].append((f"{codes[0]}-{kc}", kc, cadastre.ko_name(ko), codes[0], part))
        if failed:
            continue
        rec["row_data"] = {k: get(row, k) for k in cols}
        parsed.append(rec)

    # Pass 2: fetch all parcels at once (batched + cached).
    try:
        cadastre.fetch_parcels([r[0] for rec in parsed for r in rec["refs"]])
    except (LookupError, RuntimeError) as e:
        res.issues.append(Issue(0, "greška", f"dohvat čestica nije uspio: {e}"))

    # Pass 3: build features.
    ids = set()
    for rec in parsed:
        i, name, d = rec["row"], rec["name"], rec["row_data"]
        polygons, whole_polygons, cadastre_refs, parcel_area = [], [], [], 0.0
        for ref, kc, ko_name, ko_code, part in dict.fromkeys(rec["refs"]):
            p = cadastre.parcel(ref) if ref in cadastre.cache["parcels"] else False
            if p is False:
                res.issues.append(Issue(i, "upozorenje", f"k.č. {kc} nije dohvaćena", name))
            elif p is None:
                res.issues.append(Issue(i, "upozorenje",
                                        f"k.č. {kc} ne postoji u k.o. {ko_name} ({ko_code})", name))
            else:
                polygons += p["polygons"]
                if not part:
                    whole_polygons += p["polygons"]
                parcel_area += p["area"] or 0
                if p.get("split_into"):
                    res.issues.append(Issue(i, "upozorenje",
                                            f"k.č. {kc} je u međuvremenu podijeljena na "
                                            f"{', '.join(p['split_into'])} – prikazane su sve", name))
            cadastre_refs.append({"ko": ko_name, "kc": kc, "ref": ref, **({"part": True} if part else {}),
                                  **({"splitInto": p["split_into"]} if p and p.get("split_into") else {})})

        # A surveyed outline is exact, so it counts like a fully covered parcel.
        polygons += rec["outline"]
        whole_polygons += rec["outline"]
        if polygons:
            geometry = {"type": "MultiPolygon", "coordinates": polygons}
        elif rec["pin"]:
            geometry = {"type": "Point", "coordinates": rec["pin"]}
        else:
            res.issues.append(Issue(i, "greška",
                                    "nema lokacije: upišite k.o. + k.č. (koje postoje), poligon ili lat/lon",
                                    name))
            continue

        fid = d.get("id") or slug(name, d.get("place", ""))
        base, n = fid, 2
        while fid in ids:
            fid = f"{base}-{n}"
            n += 1
        if fid != base and d.get("id"):
            res.issues.append(Issue(i, "upozorenje", f"id '{base}' se ponavlja – promijenjen u '{fid}'", name))
        ids.add(fid)

        props = {
            "id": fid, "name": name, "status": rec["status"],
            "place": d.get("place") or None, "municipality": d.get("municipality") or None,
            "county": d.get("county") or None, "beachType": d.get("beach_type") or None,
            "facilities": split_list(d.get("facilities", "")),
        }
        if rec["status"] == "concession":
            area = rec["area"]
            if area is None and parcel_area:
                area = round(parcel_area)
            props["concession"] = {k: v for k, v in {
                "holder": d.get("holder"), "activity": d.get("activity") or None,
                "validFrom": rec["valid_from"], "validTo": rec["valid_to"], "areaM2": area,
                "grantor": d.get("grantor") or None, "decision": d.get("decision") or None,
                "annualFee": d.get("annual_fee") or None,
            }.items() if v is not None}
        if cadastre_refs:
            props["cadastre"] = cadastre_refs
        props["permits"] = [x.strip() for x in d.get("permits", "").split("|") if x.strip()]
        props["note"] = d.get("note") or None
        if polygons:
            # Pin: the given coordinates, else a point inside the largest parcel.
            # Prefer parcels covered in full: a shared, partly covered parcel (often a
            # long coastal strip) would put several beaches' pins on the same spot.
            pick = whole_polygons or polygons
            props["pin"] = rec["pin"] or interior_point(max((poly[0] for poly in pick), key=ring_area))
        props["source"] = d.get("source") or None
        try:
            props["updated"] = parse_date(d.get("updated", "")) or today.isoformat()
        except ValueError:
            props["updated"] = today.isoformat()
        props = {k: v for k, v in props.items() if v not in (None, [], "")}
        res.features.append({"type": "Feature", "geometry": geometry, "properties": props})
    return res


def write_report(res: Result, path: str) -> None:
    lines = ["# Izvještaj o uvozu", "",
             f"- Redaka u CSV-u: {res.rows}",
             f"- Uvezeno plaža: {len(res.features)}",
             f"- Grešaka (redak preskočen): {len(res.errors)}",
             f"- Upozorenja: {len(res.issues) - len(res.errors)}", ""]
    if res.unknown_columns:
        lines += [f"Zanemareni stupci: {', '.join(res.unknown_columns)}", ""]
    if res.issues:
        lines += ["| Redak | Razina | Naziv | Poruka |", "|---|---|---|---|"]
        for x in sorted(res.issues, key=lambda x: (x.row, x.level)):
            lines.append(f"| {x.row or '–'} | {x.level} | {x.name} | {x.message} |")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def main(argv: Optional[list] = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("csv", nargs="?", help="CSV s koncesijama/plažama")
    ap.add_argument("-o", "--output", default="beaches.geojson")
    ap.add_argument("--report", help="izvještaj (Markdown); zadano: <output>.report.md")
    ap.add_argument("--cache", default=DEFAULT_CACHE, help="cache odgovora DGU-a")
    ap.add_argument("--offline", action="store_true", help="ne zovi DGU, koristi samo cache")
    ap.add_argument("--batch", type=int, default=40, help="čestica po DGU zahtjevu")
    ap.add_argument("--strict", action="store_true", help="izlazni kod 1 ako ima grešaka")
    ap.add_argument("--template", action="store_true", help="ispiši prazan CSV predložak")
    a = ap.parse_args(argv)

    if a.template:
        w = csv.writer(sys.stdout, delimiter=";", lineterminator="\n")
        w.writerow(TEMPLATE_HEADER)
        w.writerows(TEMPLATE_ROWS)
        return 0
    if not a.csv:
        ap.error("navedite CSV datoteku (ili --template)")

    log = lambda m: print(m, file=sys.stderr)
    headers, rows = read_csv(a.csv)
    log(f"Učitano {len(rows)} redaka iz {a.csv}")
    client = None if a.offline else DguClient(log=log)
    cad = Cadastre(client, a.cache, batch=a.batch, log=log)
    res = import_rows(headers, rows, cad)
    cad.save()

    with open(a.output, "w", encoding="utf-8") as f:
        json.dump({"type": "FeatureCollection", "name": "pomorsko_dobro",
                   "features": res.features}, f, ensure_ascii=False, indent=1)
    report = a.report or (os.path.splitext(a.output)[0] + ".report.md")
    write_report(res, report)

    counts = {k: sum(1 for f in res.features if f["properties"]["status"] == k)
              for k in ("concession", "permit", "public")}
    log(f"Gotovo: {len(res.features)} plaža ({counts['concession']} koncesija, {counts['permit']} s dozvolama, "
        f"{counts['public']} javnih) → {a.output}")
    log(f"Greške: {len(res.errors)}, upozorenja: {len(res.issues) - len(res.errors)} → {report}")
    for x in res.errors[:10]:
        log(f"  redak {x.row}: {x.message}")
    return 1 if a.strict and res.errors else 0


if __name__ == "__main__":
    sys.exit(main())
