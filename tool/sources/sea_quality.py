#!/usr/bin/env python3
"""Bathing-water quality on the Croatian coast (IZOR, Institut za oceanografiju
i ribarstvo, for the Ministry of Environment).

    python3 tool/sources/sea_quality.py --year 2026 -o assets/data/sea_quality.json

Source: https://vrtlac.izor.hr/kakvoca/ (the public map). Its data comes from
the ORDS endpoint `ords/kakvoca/kakvoce_sve_json`; `p_ciklus=-1` returns the
annual grade under the Croatian regulation (Uredba o kakvoći mora za kupanje),
one marker per testing site:

    {"lat", "lng", "lsta": site id, "locj": grade 1-4, "lkad": year,
     "lpla": beach name, "lgrad": town/municipality, "lpodr": place,
     "lzup": index into the response's "zup" county list}

Grades: 1 izvrsna, 2 dobra, 3 zadovoljavajuća, 4 nezadovoljavajuća.
The app fetches the same endpoint live; this snapshot is the offline fallback.
Only coastal counties are kept (inland lakes and rivers are not maritime
domain).
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
import urllib.parse
import urllib.request

ENDPOINT = "https://vrtlac.izor.hr/ords/kakvoca/kakvoce_sve_json"
SITE_URL = "https://vrtlac.izor.hr/kakvoca/index.html"
UA = "pomorsko-dobro-data-tool (+https://github.com/toasty-wheeler/pomorsko-dobro)"

# County names as IZOR spells them -> short name used in the app.
COASTAL = {
    "ISTARSKA ŽUPANIJA": "Istarska",
    "PRIMORSKO - GORANSKA ŽUPANIJA": "Primorsko-goranska",
    "LIČKO - SENJSKA ŽUPANIJA": "Ličko-senjska",
    "ZADARSKA ŽUPANIJA": "Zadarska",
    "ŠIBENSKO - KNINSKA ŽUPANIJA": "Šibensko-kninska",
    "SPLITSKO - DALMATINSKA ŽUPANIJA": "Splitsko-dalmatinska",
    "DUBROVAČKO - NERETVANSKA ŽUPANIJA": "Dubrovačko-neretvanska",
}


def fetch(year: int, cycle: int = -1) -> dict:
    q = urllib.parse.urlencode(
        {"p_jezik": "hr", "p_god": year, "p_usif": "", "p_ciklus": cycle})
    req = urllib.request.Request(f"{ENDPOINT}?{q}", headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.loads(r.read().decode("utf-8"))


def convert(data: dict) -> list[dict]:
    """Markers -> compact site records, coastal counties only."""
    zup = data.get("zup") or []
    # The first occurrence of each county name is the sea list; later
    # duplicates are that county's inland waters.
    first = {}
    for i, z in enumerate(zup):
        first.setdefault(z.get("ime"), i)
    out = []
    for m in data.get("markers") or []:
        i = m.get("lzup")
        if not isinstance(i, int) or i >= len(zup):
            continue
        name = zup[i].get("ime")
        if name not in COASTAL or first[name] != i:
            continue
        grade = m.get("locj")
        if grade not in (1, 2, 3, 4):
            continue
        out.append({
            "id": m["lsta"],
            "name": (m.get("lpla") or "").strip(),
            "town": (m.get("lgrad") or "").strip(),
            "place": (m.get("lpodr") or "").strip(),
            "county": COASTAL[name],
            "lat": round(float(m["lat"]), 6),
            "lng": round(float(m["lng"]), 6),
            "grade": grade,
        })
    return out


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--year", type=int, default=dt.date.today().year)
    ap.add_argument("-o", "--output", required=True)
    a = ap.parse_args(argv)
    year = a.year
    sites = convert(fetch(year))
    if not sites:  # before the season starts, use last year's grades
        year -= 1
        sites = convert(fetch(year))
    snapshot = {
        "source": "IZOR – kakvoća mora za kupanje (vrtlac.izor.hr/kakvoca)",
        "year": year,
        "grading": "godišnja ocjena (Uredba)",
        "fetched": dt.date.today().isoformat(),
        "sites": sites,
    }
    with open(a.output, "w", encoding="utf-8") as f:
        json.dump(snapshot, f, ensure_ascii=False, separators=(",", ":"))
    print(f"{len(sites)} sites ({year}) -> {a.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
