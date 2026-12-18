#!/usr/bin/env python3
"""Istria County: "Pregled važećih koncesija … na pomorskom dobru" -> importer CSV.

Reads section III "Morske plaže" (beach concessions granted by the county):
one row per beach location, with concessionaire, dates, decision and parcels.

    pip install pdfplumber
    python3 tool/sources/istria_concessions.py pregled.pdf -o istra.csv
    python3 tool/import_concessions.py istra.csv -o istra.geojson

Source (September 2026 edition):
https://www.istra-istria.hr/media/filer_public/d6/02/d602d5e6-30d9-4216-ab56-2c24589b8674/260903_iz_pregled_vazecih_koncesija_i_posebne_upotrebe_na_pomorskom_dobru_rujan_2026.pdf

Cadastral municipality (k.o.): older contracts give only the town ("SOL UMAG
(Umag)"), and parcel numbers repeat across municipalities. Each candidate
k.o. is checked against DGU: every listed parcel must exist there, and none
may be smaller than the area granted on it. Exact area matches confirm the
choice. Neighbouring municipalities are tried when the town's own fails. The
chosen k.o. code and the evidence go into the CSV.
"""

from __future__ import annotations

import argparse
import csv
import os
import re
import sys
from dataclasses import dataclass, field
from typing import Optional

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import import_concessions as ic  # noqa: E402

SOURCE_URL = ("https://www.istra-istria.hr/media/filer_public/d6/02/d602d5e6-30d9-4216-ab56-2c24589b8674/"
              "260903_iz_pregled_vazecih_koncesija_i_posebne_upotrebe_na_pomorskom_dobru_rujan_2026.pdf")
SOURCE_DATE = "2026-09-03"

CONTRACT = re.compile(r"^(\d+)\.\s+(\S.*)$")
DATES = re.compile(r"datum početka i isteka koncesije:\s*(\d{1,2}\.\d{1,2}\.\d{4})\.?\s*[-–]\s*(\d{1,2}\.\d{1,2}\.\d{4})")
GAZETTE = re.compile(r"„Službene novine Istarske županije“\s*broj\s*([^)]+)\)")
AREA = re.compile(r"^\d{1,3}(?:\.\d{3})*(?:,\d+)?$|^\d+(?:,\d+)?$")


def clean(s: Optional[str]) -> str:
    return re.sub(r"\s+", " ", (s or "").replace("\n", " ")).strip()


def num(s: str) -> float:
    return float(s.replace(".", "").replace(",", "."))


@dataclass
class Parcel:
    kc: str
    area: Optional[float]
    part: bool  # "dio" – only part of the parcel is under concession


@dataclass
class Location:
    contract: int
    name: str
    town_hint: str
    ko_hint: str = ""
    parcels: list = field(default_factory=list)
    extras: list = field(default_factory=list)  # "privez za plovila gostiju (445 m²)", sea areas…
    sea_m2: float = 0
    land_m2: float = 0


@dataclass
class Contract:
    no: int
    holder: str
    valid_from: str = ""
    valid_to: str = ""
    decision: str = ""
    locations: list = field(default_factory=list)


def _iso(d: str) -> str:
    day, month, year = d.split(".")[:3]
    return f"{year}-{int(month):02d}-{int(day):02d}"


def parse_parcel_cells(parcels_cell: str, areas_cell: str) -> tuple[list[Parcel], float, str, float]:
    """'dio 1989 1990 1991 dio 1992' + '1116 833 1799 1075' -> parcels.
    Sea surfaces ('morska površina', 'more') take an area but no parcel.
    When the areas don't line up with the parcels (one total for a group),
    no parcel gets an area and the total is returned instead.
    Returns parcels, sea area, explicit k.o. if the cell names one, land area."""
    text = parcels_cell.replace(",", " ").replace("k.č.br.", " ").replace("k.č.", " ")
    ko = ""
    m = re.search(r"k\.\s*o\.\s*([A-ZČĆŠŽa-zčćšž]+)", text)
    if m:
        ko = m.group(1)
        text = text[:m.start()]
    text = re.sub(r"\bsve\b|\bi\b|\bbr\.", " ", text)
    tokens = re.findall(r"dio|Dio|morska površina|more|\d+(?:/\d+)?\*?", text)
    areas = [num(a) for a in areas_cell.replace("m²", " ").split() if AREA.match(a)]
    entries = [t for t in tokens if t.lower() != "dio"]
    aligned = len(areas) == len(entries)
    total = sum(areas)
    if not aligned:
        areas = []
    parcels, sea, part = [], 0.0, False
    for t in tokens:
        if t.lower() == "dio":
            part = True
            continue
        area = areas.pop(0) if areas else None
        if t in ("morska površina", "more"):
            sea += area or 0
        else:
            parcels.append(Parcel(t.rstrip("*"), area, part))
        part = False
    land = sum(p.area or 0 for p in parcels) if aligned else total
    return parcels, sea, ko, land


def extract(pdf_path: str) -> list[Contract]:
    """Walks the PDF in reading order: contract header lines and table rows."""
    import pdfplumber

    events = []  # (page, top, kind, payload)
    with pdfplumber.open(pdf_path) as pdf:
        for pno, page in enumerate(pdf.pages):
            tables = page.find_tables()
            boxes = [t.bbox for t in tables]
            for t in tables:
                for r in t.extract():
                    events.append((pno, t.bbox[1], "row", [clean(c) for c in r]))
            for line in page.extract_text_lines():
                if any(b[1] - 1 <= line["top"] <= b[3] + 1 and b[0] - 1 <= line["x0"] <= b[2] for b in boxes):
                    continue
                events.append((pno, line["top"], "text", clean(line["text"])))
    events.sort(key=lambda e: (e[0], e[1], 0 if e[2] == "text" else 1))
    return parse_events(events)


def parse_events(events: list) -> list[Contract]:
    contracts: list[Contract] = []
    in_beaches = False
    pending_text = ""
    for _, _, kind, payload in events:
        if kind == "text":
            line = payload
            if line.startswith("III. MORSKE PLAŽE"):
                in_beaches = True
                continue
            if line.startswith("IV. OSTALE"):
                break
            if not in_beaches:
                continue
            m = CONTRACT.match(line)
            if m and not contracts or (m and int(m.group(1)) == len(contracts) + 1):
                contracts.append(Contract(no=int(m.group(1)), holder=m.group(2)))
                pending_text = ""
                continue
            if contracts:
                pending_text += " " + line
                c = contracts[-1]
                d = DATES.search(pending_text)
                if d and not c.valid_from:
                    c.valid_from, c.valid_to = _iso(d.group(1)), _iso(d.group(2))
                g = GAZETTE.search(pending_text)
                if g and not c.decision:
                    c.decision = f"Službene novine Istarske županije {g.group(1).strip()}"
            continue
        if not in_beaches or not contracts:
            continue
        cells = [c for c in payload]
        if any(c.startswith("Red. broj") for c in cells):
            continue
        cells += [""] * (4 - len(cells))
        rb, name, kcs, areas = cells[0], cells[1], cells[2], cells[3]
        if not (name or kcs):
            continue
        parcels, sea, ko, land = parse_parcel_cells(kcs, areas)
        c = contracts[-1]
        if re.match(r"^\d+\.$", rb) or not c.locations:
            # Use the parenthesis that names the town / k.o., not e.g. "(dio A i dio B)".
            groups = re.findall(r"\(([^)]*)\)", name)
            hint = next((g for g in reversed(groups) if "/" in g or "k.o." in g), None)
            if hint is None:
                hint = next((g for g in groups if not g.lower().startswith("dio")), "")
            if "/" in hint:  # "Grad Labin/k.o. Rabac"
                hint, _, kopart = hint.partition("/")
                ko = ko or re.sub(r"^k\.o\.\s*", "", kopart).strip()
            c.locations.append(Location(contract=c.no, name=name, town_hint=hint, ko_hint=ko))
            loc = c.locations[-1]
            loc.parcels += parcels
            loc.sea_m2 += sea
            loc.land_m2 += land
        else:  # sub-item of the previous location (mooring, terrace, sea surface…)
            loc = c.locations[-1]
            loc.parcels += [p for p in parcels if p.kc not in {q.kc for q in loc.parcels}]
            loc.sea_m2 += sea
            total = sum(p.area or 0 for p in parcels) + sea
            loc.extras.append(f"{name} ({total:.0f} m²)" if total else name)
            loc.ko_hint = loc.ko_hint or ko
    return contracts


# --------------------------------------------------------------------------
# Cadastral municipality check
# --------------------------------------------------------------------------

def town_candidates(hint: str, holder: str, name: str = "") -> list[str]:
    names = []
    # A place written into the name comes first: "REZIDENCIJA SKIPER – Savudrija (Umag)".
    m = re.search(r"\s[–-]\s*([A-ZČĆŠŽ][a-zčćšž]+)\s*\(", name)
    if m:
        names.append(m.group(1))
    names += [n.strip() for n in re.split(r"\bi\b|,", hint) if n.strip()]
    names = [re.sub(r"^(Grad|Općina)\s+", "", n) for n in names]
    if not names:  # "otok KATARINA plaže hotela" – fall back to the holder's town
        names = [holder.split()[-1].title()]
    return names


def score(cad: ic.Cadastre, code: str, parcels: list[Parcel], strict: bool = True) -> tuple[bool, int, str]:
    """Do these parcels fit k.o. `code`? -> (fits, exact area matches, problems).
    Non-strict (the source names the k.o. itself): only existence counts."""
    refs = [f"{code}-{p.kc}" for p in parcels]
    cad.fetch_parcels(refs)
    exact, problems = 0, []
    for p, r in zip(parcels, refs):
        got = cad.parcel(r)
        if not got:
            problems.append(f"k.č. {p.kc} ne postoji")
            continue
        dgu = got["area"] or 0
        # Boundaries get resurveyed: allow 10 % before calling it a mismatch.
        if p.area and dgu and p.area > dgu * 1.10 + 2:
            problems.append(f"k.č. {p.kc}: dano {p.area:.0f} m², a čestica ima {dgu:.0f} m²")
        elif p.area and dgu and abs(p.area - dgu) <= max(2, dgu * 0.01):
            exact += 1
    missing = [x for x in problems if x.endswith("ne postoji")]
    return (not problems if strict else not missing), exact, "; ".join(problems)


def resolve_ko(cad: ic.Cadastre, loc: Location, holder: str, log=print) -> tuple[str, str, str]:
    """-> (k.o. code, k.o. name, evidence note). Empty code when unresolved."""
    if not loc.parcels:
        return "", "", "Lokacija nema brojeve čestica (samo morska površina)."
    names = [loc.ko_hint] if loc.ko_hint else town_candidates(loc.town_hint, holder, loc.name)
    tried, best = [], None
    named = bool(loc.ko_hint)
    for name in names:
        for code in cad.resolve_ko(name):
            ok, exact, why = score(cad, code, loc.parcels, strict=not named)
            tried.append(f"{name} ({code}): {why or 'u redu'}")
            if ok and (best is None or exact > best[2]):
                best = (code, name, exact, why)
    if best is None and not loc.ko_hint:
        # Neighbouring municipalities of the first candidate.
        first = next((c for n in names for c in cad.resolve_ko(n)), None)
        for code, name in neighbours(cad, first) if first else []:
            ok, exact, why = score(cad, code, loc.parcels)
            tried.append(f"{name} ({code}): {why or 'u redu'}")
            # A municipality the source doesn't mention needs positive evidence:
            # parcel numbers repeat everywhere, so "exists" alone proves nothing.
            if ok and exact == 0:
                tried[-1] += " (nijedna površina se ne podudara – odbačeno)"
                continue
            if ok and (best is None or exact > best[2]):
                best = (code, name, exact, why)
    if best is None:
        return "", "", "k.o. nije utvrđena: " + " | ".join(tried)
    code, name, exact, why = best
    whole = sum(1 for p in loc.parcels if not p.part)
    how = "navedena u popisu" if named else "utvrđena provjerom čestica u DGU"
    note = (f"k.o. {name.title()} {how}: sve čestice postoje, "
            f"{exact} od {len(loc.parcels)} površina točno se podudara"
            f"{'' if whole else ' (sve su djelomične)'}.")
    if why:
        note += f" Razlike u odnosu na DGU: {why}."
    return code, name.title(), note


def neighbours(cad: ic.Cadastre, code: str) -> list[tuple[str, str]]:
    """Cadastral municipalities around `code`.

    DGU's WFS fails on spatial *filters* for CadastralZoning (server-side
    ClassCastException), but accepts the plain `bbox` parameter in WGS84.
    So: fetch the k.o. outline in WGS84, then list zonings in its bbox.
    """
    if not cad.client:
        return []
    key = f"nb-{code}"
    if key in cad.cache.setdefault("ko_neighbours", {}):
        return [tuple(x) for x in cad.cache["ko_neighbours"][key]]
    flt = (f'<fes:Filter {ic.FES}><fes:PropertyIsLike wildCard="*" singleChar="#" escapeChar="!">'
           f"<fes:ValueReference>label</fes:ValueReference><fes:Literal>{code}-*</fes:Literal>"
           f"</fes:PropertyIsLike></fes:Filter>")
    try:
        own = cad.client.get({"typeNames": "cp:CadastralZoning", "count": "3", "srsName": "EPSG:4326",
                              "FILTER": flt})
        geom = own["features"][0]["geometry"]
        polys = [geom["coordinates"]] if geom["type"] == "Polygon" else geom["coordinates"]
        pts = [pt for poly in polys for ring in poly for pt in ring]
        lon0, lat0 = min(p[0] for p in pts), min(p[1] for p in pts)
        lon1, lat1 = max(p[0] for p in pts), max(p[1] for p in pts)
        data = cad.client.get({"typeNames": "cp:CadastralZoning", "count": "50",
                               "bbox": f"{lat0},{lon0},{lat1},{lon1},urn:ogc:def:crs:EPSG::4326"})
    except (RuntimeError, KeyError, IndexError):
        return []
    out = []
    for f in data.get("features", []):
        c, _, n = (f.get("properties") or {}).get("label", "").partition("-")
        if c and c != code:
            cad.cache["ko"].setdefault(n.upper(), [c])
            out.append((c, n))
    cad.cache["ko_neighbours"][key] = out
    return out


# --------------------------------------------------------------------------

COLUMNS = ["id", "naziv", "status", "mjesto", "opcina_grad", "zupanija", "vrsta_plaze", "koncesionar",
           "djelatnost", "vrijedi_od", "vrijedi_do", "povrsina_m2", "davatelj", "odluka", "ko", "kc",
           "napomena", "izvor", "azurirano"]


def beach_name(loc: Location) -> str:
    """'SOL UMAG (Umag) plaže hotela' -> 'Sol Umag – plaže hotela'."""
    name = re.sub(r"\s*\(([^)]*)\)\s*", " – ", loc.name, count=1).strip(" –")
    head, sep, tail = name.partition(" – ")
    if head.isupper():
        head = head.title()
    return f"{head}{sep}{tail}" if sep else head


def prefetch(contracts: list[Contract], cad: ic.Cadastre) -> None:
    """One batched DGU request per candidate k.o. instead of one per beach."""
    refs = []
    for c in contracts:
        for loc in c.locations:
            names = [loc.ko_hint] if loc.ko_hint else town_candidates(loc.town_hint, c.holder, loc.name)
            for name in names:
                for code in cad.resolve_ko(name):
                    refs += [f"{code}-{p.kc}" for p in loc.parcels]
    cad.fetch_parcels(refs)
    cad.save()


def to_rows(contracts: list[Contract], cad: ic.Cadastre, log=print) -> list[dict]:
    prefetch(contracts, cad)
    rows = []
    for c in contracts:
        for i, loc in enumerate(c.locations, 1):
            code, ko_name, evidence = resolve_ko(cad, loc, c.holder, log)
            land = loc.land_m2
            notes = [evidence]
            if any(p.part for p in loc.parcels):
                notes.append("Koncesija obuhvaća dio čestice – na karti je prikazana cijela čestica.")
            if loc.extras:
                notes.append("Uključuje i: " + "; ".join(loc.extras) + ".")
            if loc.sea_m2:
                notes.append(f"Uz kopno i {loc.sea_m2:.0f} m² morske površine.")
            town = (loc.town_hint.split(" i ")[0].replace("Grad ", "").replace("Općina ", "").strip()
                    or ko_name)
            rows.append({
                "id": f"istra-k{c.no:02d}-{i:02d}",
                "naziv": beach_name(loc),
                "status": "koncesija",
                "mjesto": town,
                "zupanija": "Istarska županija",
                "vrsta_plaze": "uređena",
                "koncesionar": c.holder,
                "djelatnost": "Gospodarsko korištenje morske plaže",
                "vrijedi_od": c.valid_from,
                "vrijedi_do": c.valid_to,
                "povrsina_m2": f"{land:.0f}" if land else "",
                "davatelj": "Istarska županija",
                "odluka": c.decision,
                "ko": code,
                "kc": "; ".join(dict.fromkeys(("dio " if p.part else "") + p.kc for p in loc.parcels)) if code else "",
                "napomena": " ".join(n for n in notes if n),
                "izvor": f"Istarska županija, Pregled važećih koncesija na pomorskom dobru (rujan 2026.), "
                         f"III. Morske plaže, ugovor {c.no}. {SOURCE_URL}",
                "azurirano": SOURCE_DATE,
            })
    return rows


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("pdf")
    ap.add_argument("-o", "--output", default="istra.csv")
    ap.add_argument("--cache", default=ic.DEFAULT_CACHE)
    a = ap.parse_args(argv)
    log = lambda m: print(m, file=sys.stderr)
    contracts = extract(a.pdf)
    log(f"{len(contracts)} ugovora, {sum(len(c.locations) for c in contracts)} lokacija")
    cad = ic.Cadastre(ic.DguClient(log=log), a.cache, log=log)
    rows = to_rows(contracts, cad, log)
    cad.save()
    with open(a.output, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, COLUMNS, delimiter=";")
        w.writeheader()
        w.writerows(rows)
    bad = [r for r in rows if not r["ko"]]
    log(f"{len(rows)} plaža → {a.output}; k.o. nije utvrđena za {len(bad)}")
    for r in bad:
        log(f"  {r['id']} {r['naziv']}: {r['napomena'][:160]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
