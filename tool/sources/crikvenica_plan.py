#!/usr/bin/env python3
"""Crikvenica: "Plan upravljanja pomorskim dobrom 2024-2028" -> importer CSV.

Reads chapter VII "Plan davanja dozvola na pomorskom dobru" (numbered beach
micro-locations with k.č. + k.o. and a table of permitted activities) and
writes a CSV for tool/import_concessions.py.

    pip install pdfplumber
    python3 tool/sources/crikvenica_plan.py plan.pdf -o crikvenica.csv
    python3 tool/import_concessions.py crikvenica.csv -o crikvenica.geojson

Source PDF:
https://www.crikvenica.hr/wp-content/uploads/2024/05/7.-Plan-upravljanja-pomorskim-dobrom-na-podrucju-Grada-Crikvenice-za-razdo.godine.pdf

How a micro-location gets its status:
- The column "Godina /datum/ početka obavljanja djelatnosti / datum isteka
  post. koncesije" sometimes holds a full date. A date still in the future is
  the expiry of an existing county concession, so the spot is a concession
  until then (the plan doesn't name the holder).
- Everything else is a municipal permit (dozvola) planned by the city. The
  plan lists what may be permitted, not who won the tender.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from dataclasses import dataclass, field
from datetime import date
from typing import Optional

SOURCE_URL = ("https://www.crikvenica.hr/wp-content/uploads/2024/05/7.-Plan-upravljanja-pomorskim-"
              "dobrom-na-podrucju-Grada-Crikvenice-za-razdo.godine.pdf")
SETTLEMENTS = {"JADRANOVO", "DRAMALJ", "CRIKVENICA", "SELCE"}
# Middle digit of the location code (e.g. 10.3.3) = activity group.
GROUPS = {
    "1": "Iznajmljivanje sredstava",
    "2": "Ugostiteljstvo i trgovina",
    "3": "Komercijalno-rekreacijski sadržaji",
}

CODE = re.compile(r"^(\d+)\.(\d)\.(\d+[a-z]?)\.?$")
HEADER = re.compile(r"^(\d+)\.\s+(\S.*)$")
DATE = re.compile(r"(\d{1,2})\.\s*(\d{1,2})\.\s*(\d{4})")
QTY = re.compile(r"^(max\s*)?\d+[\d.,]*\s*(kom|m2|m²)", re.I)


def clean(s: Optional[str]) -> str:
    return re.sub(r"\s+", " ", (s or "").replace("\n", " ")).strip()


@dataclass
class Item:
    code: str
    group: str
    equipment: str = ""
    quantity: str = ""
    term: str = ""
    count: str = ""

    def describe(self) -> str:
        what = self.equipment or self.group
        extra = ", ".join(x for x in (self.quantity, self.term) if x)
        return f"{what} ({extra})" if extra else what


@dataclass
class Location:
    no: int
    name: str
    settlement: str
    parcels_text: str = ""
    area_note: str = ""
    notes: list = field(default_factory=list)
    items: list = field(default_factory=list)
    concession_until: Optional[date] = None
    start_dates: list = field(default_factory=list)


def parse_parcels(text: str) -> tuple[list[tuple[str, str]], bool, bool]:
    """'(k.č.br. 3997, 3882/1, k.o. Dramalj i k.č.br. 9155, k.o.Crikvenica)'
    -> [('3997','Dramalj'), ('3882/1','Dramalj'), ('9155','Crikvenica')],
       partial ('dio'), incomplete ('i dr.')"""
    t = text.replace("–", "-")
    out = []
    for m in re.finditer(r"k\.\s*č\.?\s*(?:br\.?)?(.*?)k\.\s*o\.\s*([A-Za-zČĆŠŽĐčćšžđ]+)", t, re.I | re.S):
        body, ko = m.group(1), m.group(2).capitalize()
        for kc in re.findall(r"\b\d+(?:/\d+)?\b", body):
            out.append((kc, ko))
    partial = bool(re.search(r"\bdio\b|dijelovi|-dio", t, re.I))
    incomplete = bool(re.search(r"i\s+dr\.", t, re.I))
    return out, partial, incomplete


def extract_rows(pdf_path: str) -> list[list[str]]:
    import pdfplumber  # imported here so the parser can be tested without it

    rows = []
    with pdfplumber.open(pdf_path) as pdf:
        for page in pdf.pages:
            for table in page.extract_tables():
                rows.extend([clean(c) for c in r] for r in table)
    return rows


def parse_rows(rows: list[list[str]]) -> list[Location]:
    locs: list[Location] = []
    settlement = ""
    started = False
    for raw in rows:
        cells = [c for c in raw if c]
        if not cells:
            continue
        first = cells[0]
        if len(cells) == 1 and first in SETTLEMENTS:
            settlement, started = first, True
            continue
        if not started or first.startswith("Oznaka"):
            continue
        if re.match(r"^\d+-\S", first):  # legend of equipment codes at the end
            continue
        m = CODE.match(first)
        if m and locs:
            loc = locs[-1]
            item = Item(code=first.rstrip("."), group=GROUPS.get(m.group(2), ""))
            for c in cells[1:]:
                d = DATE.search(c)
                if d:
                    when = date(int(d.group(3)), int(d.group(2)), int(d.group(1)))
                    loc.start_dates.append(when)
                elif re.fullmatch(r"\d{4}", c):
                    loc.start_dates.append(date(int(c), 1, 1))
                elif "godin" in c.lower():
                    item.term = c
                elif QTY.search(c) and not item.quantity:
                    item.quantity = c
                elif re.fullmatch(r"\d+", c):
                    item.count = c
                elif any(w in c for w in ("Iznajmljivanje", "Ugostiteljstvo", "Komercijalno", "rekreacijsk")):
                    continue  # group label (merged cell); taken from the code
                elif not item.equipment:
                    item.equipment = c
            loc.items.append(item)
            continue
        if len(cells) == 1:
            h = HEADER.match(first)
            if h and not first.startswith("("):
                # Some cells hold the name and the parcels together: "1. Plaža X (k.č.br. …)"
                name, _, rest = h.group(2).partition("(k")
                loc = Location(no=int(h.group(1)), name=name.strip(), settlement=settlement)
                if rest:
                    loc.parcels_text = "(k" + rest
                locs.append(loc)
                continue
            if not locs:
                continue
            if first.startswith("(k"):
                locs[-1].parcels_text += " " + first
            elif first.startswith("/"):
                locs[-1].area_note = first.strip("/ ")
            else:
                locs[-1].notes.append(first)
            continue
        # Continuation row (e.g. "pripadajuća terasa objekta | 20 m2"): attach to last item.
        if locs and locs[-1].items:
            extra = " ".join(c for c in cells if not QTY.search(c))
            qty = next((c for c in cells if QTY.search(c)), "")
            if extra:
                locs[-1].items.append(Item(code=locs[-1].items[-1].code + "+", group=locs[-1].items[-1].group,
                                           equipment=extra, quantity=qty))
    # Deduplicate the header the PDF repeats inside some tables.
    seen, unique = set(), []
    for l in locs:
        if l.no in seen:
            prev = next(u for u in unique if u.no == l.no)
            prev.items += l.items
            prev.parcels_text = prev.parcels_text or l.parcels_text
            continue
        seen.add(l.no)
        unique.append(l)
    for l in unique:
        future = [d for d in l.start_dates if d.year >= 2025]
        l.concession_until = max(future) if future else None
    return unique


def title_case(s: str) -> str:
    return s if not s.isupper() else s.capitalize().replace("crikvenica", "Crikvenica")


def to_csv_rows(locs: list[Location], today: Optional[date] = None) -> list[dict]:
    today = today or date.today()
    out = []
    for l in locs:
        parcels, partial, incomplete = parse_parcels(l.parcels_text)
        kos = sorted({ko for _, ko in parcels})
        name = title_case(l.name)
        if l.area_note:
            name += f" – {l.area_note}"
        notes = list(l.notes)
        if partial:
            notes.append("Plan navodi dio čestice – na karti je prikazana cijela čestica.")
        if incomplete:
            notes.append("Plan navodi 'i dr.' – nisu navedene sve čestice.")
        if not parcels:
            notes.append("Plan ne navodi čestice.")
        active_concession = l.concession_until and l.concession_until > today
        if l.concession_until and not active_concession:
            notes.append(f"Prethodna koncesija istekla je {l.concession_until:%d.%m.%Y}.")
        permits = [i.describe() for i in l.items if not i.code.endswith("+")]
        groups = sorted({i.group for i in l.items if i.group})
        row = {
            "id": f"crikvenica-{l.no:02d}",
            "naziv": name,
            "mjesto": l.settlement.capitalize(),
            "opcina_grad": "Grad Crikvenica",
            "zupanija": "Primorsko-goranska županija",
            "vrsta_plaze": "uređena",
            "sadrzaji": "; ".join(groups),
            "ko": kos[0] if len(kos) == 1 else "",
            # Several k.o. in one entry: "kc@ko" overrides the row's k.o.
            "kc": "; ".join(kc if len(kos) == 1 else f"{kc}@{ko}" for kc, ko in parcels),
            "dozvole": " | ".join(permits),
            "napomena": " ".join(notes),
            "izvor": f"Plan upravljanja pomorskim dobrom Grada Crikvenice 2024.–2028., čl. 7, lokacija {l.no}. {SOURCE_URL}",
            "azurirano": "2024-05-01",
        }
        if active_concession:
            row.update({
                "status": "koncesija",
                "koncesionar": "Nije navedeno u planu (županijska koncesija)",
                "vrijedi_do": l.concession_until.isoformat(),
                "davatelj": "Primorsko-goranska županija",
                "djelatnost": "; ".join(groups) or None,
            })
        else:
            row["status"] = "dozvola"
        out.append(row)
    return out


COLUMNS = ["id", "naziv", "status", "mjesto", "opcina_grad", "zupanija", "vrsta_plaze", "sadrzaji",
           "koncesionar", "djelatnost", "vrijedi_do", "davatelj", "ko", "kc", "dozvole", "napomena",
           "izvor", "azurirano"]


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("pdf")
    ap.add_argument("-o", "--output", default="crikvenica.csv")
    a = ap.parse_args(argv)
    locs = parse_rows(extract_rows(a.pdf))
    rows = to_csv_rows(locs)
    with open(a.output, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, COLUMNS, delimiter=";", extrasaction="ignore")
        w.writeheader()
        w.writerows(rows)
    con = sum(r["status"] == "koncesija" for r in rows)
    print(f"{len(rows)} mikrolokacija ({con} koncesija, {len(rows) - con} dozvola) → {a.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
