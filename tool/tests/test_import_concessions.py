"""Offline tests for the importer. Run: python3 -m unittest discover -s tool/tests"""

import csv
import io
import json
import os
import sys
import tempfile
import unittest
import urllib.parse
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))

import import_concessions as ic  # noqa: E402

# Real DGU response for k.č. 744/1 and 753/1, k.o. Bol (301558).
with open(os.path.join(HERE, "fixtures", "dgu_parcels_bol_744_753.json"), encoding="utf-8") as _f:
    PARCELS = json.load(_f)
TODAY = date(2026, 12, 18)


class FakeDgu:
    """Answers like DGU's WFS, from the fixture, and counts requests."""

    zones = {"BOL": ["301558-BOL"], "SPLIT": ["329835-SPLIT"],
             "DOL": ["300001-DOL", "300002-DOL"]}

    def __init__(self):
        self.calls = []
        self.parcel_filters = []
        self.split = {"301558-900": ["301558-900/1", "301558-900/2"]}

    def get(self, params):
        self.calls.append(params)
        flt = params["FILTER"]
        if params["typeNames"] == "cp:CadastralZoning":
            lit = flt.split("<fes:Literal>")[1].split("<")[0]
            labels = [l for ls in self.zones.values() for l in ls]
            if lit.startswith("*-"):  # by name
                hits = self.zones.get(lit[2:].upper(), [])
            else:  # by code: "301558-*"
                hits = [l for l in labels if l.startswith(lit[:-1])]
            square = {"type": "Polygon", "coordinates": [[[0, 0], [10, 0], [10, 10], [0, 0]]]}
            return {"features": [{"properties": {"label": l}, "geometry": square} for l in hits]}
        refs = [p.split("</fes:Literal>")[0] for p in flt.split("<fes:Literal>")[1:]]
        self.parcel_filters.append(flt)
        if "PropertyIsLike" in flt:  # sub-parcels of a split parcel: "301558-900/*"
            geom = PARCELS["features"][0]["geometry"]
            return {"features": [
                {"geometry": geom, "properties": {"nationalCadastralReference": kid, "areaValue": {"value": 10}}}
                for r in refs for kid in self.split.get(r[:-2], [])]}
        return {"features": [f for f in PARCELS["features"]
                             if f["properties"]["nationalCadastralReference"] in refs]}


def run(rows, header=None, client=None):
    header = header or ic.TEMPLATE_HEADER
    dicts = [dict(zip(header, r + [""] * (len(header) - len(r)))) for r in rows]
    cad = ic.Cadastre(client or FakeDgu(), None, log=lambda m: None)
    return ic.import_rows(header, dicts, cad, today=TODAY), cad


def row(**kw):
    r = dict.fromkeys(ic.TEMPLATE_HEADER, "")
    r.update(kw)
    return [r[h] for h in ic.TEMPLATE_HEADER]


class ParsingTest(unittest.TestCase):
    def test_dates(self):
        self.assertEqual(ic.parse_date("31.12.2030."), "2030-12-31")
        self.assertEqual(ic.parse_date("1.1.2024"), "2024-01-01")
        self.assertEqual(ic.parse_date("2024-05-01"), "2024-05-01")
        self.assertIsNone(ic.parse_date(""))
        with self.assertRaises(ValueError):
            ic.parse_date("31.02.2030.")
        with self.assertRaises(ValueError):
            ic.parse_date("sutra")

    def test_numbers(self):
        self.assertEqual(ic.parse_number("4.200"), 4200)
        self.assertEqual(ic.parse_number("4.200,50"), 4200.5)
        self.assertEqual(ic.parse_number("4,200.50"), 4200.5)
        self.assertEqual(ic.parse_number("43,364"), 43.364)
        self.assertEqual(ic.parse_number("1 250 m2"), 1250)

    def test_status(self):
        self.assertEqual(ic.parse_status("Koncesija", False), "concession")
        self.assertEqual(ic.parse_status("Opća upotreba", False), "public")
        self.assertEqual(ic.parse_status("", True), "concession")
        self.assertEqual(ic.parse_status("", False), "public")
        self.assertEqual(ic.parse_status("Dozvola", False), "permit")
        # The pre-2023 name of a municipal permit.
        self.assertEqual(ic.parse_status("koncesijsko odobrenje", False), "permit")
        with self.assertRaises(ValueError):
            ic.parse_status("možda", False)

    def test_header_aliases(self):
        mapped, unknown = ic.map_headers(["Naziv plaže", "Koncesionar", "K.O.", "K.Č.", "Datum isteka", "Bilješka", "Interni broj"])
        self.assertEqual(mapped["name"], "Naziv plaže")
        self.assertEqual(mapped["ko"], "K.O.")
        self.assertEqual(mapped["kc"], "K.Č.")
        self.assertEqual(mapped["valid_to"], "Datum isteka")
        self.assertEqual(mapped["note"], "Bilješka")
        self.assertEqual(unknown, ["Interni broj"])


class ImportTest(unittest.TestCase):
    def test_template_rows(self):
        res, _ = run(ic.TEMPLATE_ROWS)
        self.assertEqual(res.issues, [])
        con, pub = res.features
        self.assertEqual(con["geometry"]["type"], "MultiPolygon")
        self.assertEqual(len(con["geometry"]["coordinates"]), 2)
        c = con["properties"]["concession"]
        self.assertEqual((c["validFrom"], c["validTo"], c["areaM2"]), ("2024-01-01", "2033-12-31", 4200))
        self.assertEqual([x["kc"] for x in con["properties"]["cadastre"]], ["753/1", "744/1"])
        self.assertEqual(pub["geometry"], {"type": "Point", "coordinates": [16.923, 43.364]})
        self.assertEqual(pub["properties"]["status"], "public")

    def test_pin_is_inside_the_largest_parcel(self):
        res, _ = run(ic.TEMPLATE_ROWS[:1])
        f = res.features[0]
        pin = f["properties"]["pin"]
        rings = [poly[0] for poly in f["geometry"]["coordinates"]]
        largest = max(rings, key=ic.ring_area)

        def inside(r, x, y):
            c, j = False, len(r) - 1
            for i in range(len(r)):
                (xi, yi), (xj, yj) = r[i], r[j]
                if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
                    c = not c
                j = i
            return c

        self.assertTrue(inside(largest, *pin))
        # One of these real parcels is concave: its vertex average lies outside
        # it, which is why the importer computes the pin. interior_point never does.
        avg_outside = []
        for r in rings:
            avg = [sum(p[0] for p in r) / len(r), sum(p[1] for p in r) / len(r)]
            avg_outside.append(not inside(r, *avg))
            self.assertTrue(inside(r, *ic.interior_point(r)))
        self.assertIn(True, avg_outside)

    def test_parcels_are_batched_and_cached(self):
        dgu = FakeDgu()
        rows = [row(naziv=f"P{i}", koncesionar="X", vrijedi_do="2030-01-01", ko="Bol", kc="753/1; 744/1")
                for i in range(3)]
        res, cad = run(rows, client=dgu)
        self.assertEqual(len(res.features), 3)
        parcel_calls = [c for c in dgu.calls if c["typeNames"] == "cp:CadastralParcel"]
        zone_calls = [c for c in dgu.calls if c["typeNames"] == "cp:CadastralZoning"]
        self.assertEqual((len(parcel_calls), len(zone_calls)), (1, 1))
        # Second run on the same cache: no requests at all.
        dgu2 = FakeDgu()
        cad.client = dgu2
        ic.import_rows(ic.TEMPLATE_HEADER, [dict(zip(ic.TEMPLATE_HEADER, r)) for r in rows], cad, TODAY)
        self.assertEqual(dgu2.calls, [])

    def test_permit_with_parcels_in_two_cadastral_municipalities(self):
        dgu = FakeDgu()
        r = row(naziv="Dozvole", status="dozvola", kc="753/1@Bol; 744/1@301558",
                dozvole="suncobrani, ležaljke (120 kom) | kiosk (1 kom)", napomena="Dio čestice.")
        res, _ = run([r], client=dgu)
        self.assertEqual(res.issues, [])
        p = res.features[0]["properties"]
        self.assertEqual(p["status"], "permit")
        self.assertNotIn("concession", p)
        self.assertEqual(p["permits"], ["suncobrani, ležaljke (120 kom)", "kiosk (1 kom)"])
        self.assertEqual(p["note"], "Dio čestice.")
        self.assertEqual([c["ref"] for c in p["cadastre"]], ["301558-753/1", "301558-744/1"])
        self.assertEqual(len(res.features[0]["geometry"]["coordinates"]), 2)

    def test_parcel_without_any_ko_is_an_error(self):
        res, _ = run([row(naziv="X", kc="753/1; 744/1@Bol")])
        self.assertIn("ne i k.o.", res.errors[0].message)

    def test_parcel_queries_are_scoped_to_the_cadastral_municipality(self):
        dgu = FakeDgu()
        res, cad = run([row(naziv="A", koncesionar="X", vrijedi_do="2030-01-01", ko="Bol", kc="753/1")], client=dgu)
        self.assertEqual(len(res.features), 1)
        flt = dgu.parcel_filters[0]
        self.assertIn("<fes:BBOX>", flt)
        self.assertIn("<gml:lowerCorner>0 0</gml:lowerCorner>", flt)
        self.assertEqual(cad.cache["ko_bbox"]["301558"], [0, 0, 10, 10])

    def test_split_parcel_uses_its_sub_parcels(self):
        res, cad = run([row(naziv="Podijeljena", status="dozvola", ko="Bol", kc="900; 753/1")])
        f = res.features[0]
        self.assertEqual(len(f["geometry"]["coordinates"]), 3)  # 900/1, 900/2, 753/1
        self.assertEqual(f["properties"]["cadastre"][0]["splitInto"], ["900/1", "900/2"])
        self.assertIn("podijeljena na 900/1, 900/2", " ".join(i.message for i in res.issues))
        # A sub-numbered parcel that doesn't exist is not guessed.
        res, _ = run([row(naziv="Nema", status="dozvola", ko="Bol", kc="7807/6")])
        self.assertIn("7807/6 ne postoji", " ".join(i.message for i in res.issues))

    def test_partial_parcels_are_marked_and_pin_prefers_whole_parcels(self):
        res, cad = run([row(naziv="Kamp", status="koncesija", koncesionar="X", vrijedi_do="2030-01-01",
                            ko="Bol", kc="dio 753/1; 744/1")])
        f = res.features[0]
        refs = f["properties"]["cadastre"]
        self.assertEqual([(r["kc"], r.get("part", False)) for r in refs], [("753/1", True), ("744/1", False)])
        # The pin sits in the whole parcel (744/1), not the partly covered one.
        whole = [p for p in PARCELS["features"]
                 if p["properties"]["nationalCadastralReference"] == "301558-744/1"][0]
        self.assertEqual(f["properties"]["pin"], ic.interior_point(whole["geometry"]["coordinates"][0]))

    def test_numeric_ko_is_shown_by_name(self):
        res, _ = run([row(naziv="A", status="dozvola", ko="301558", kc="753/1"), row(naziv="B", status="dozvola", ko="Bol", kc="744/1")])
        # First row: code not yet seen by name in this fresh cache -> stays a code;
        # once "Bol" was resolved, the code maps back to the name.
        cad = ic.Cadastre(FakeDgu(), None, log=lambda m: None)
        cad.resolve_ko("Bol")
        self.assertEqual(cad.ko_name("301558"), "Bol")
        self.assertEqual(cad.ko_name("999999"), "999999")

    def test_surveyed_outline_is_used_with_or_without_parcels(self):
        ring = [[14.91, 44.54], [14.912, 44.54], [14.912, 44.542], [14.91, 44.54]]
        poly = json.dumps({"type": "Polygon", "coordinates": [ring]})
        res, _ = run([row(naziv="Samo koordinate", status="dozvola", poligon=poly),
                      row(naziv="Oboje", status="dozvola", ko="Bol", kc="dio 753/1", poligon=poly)])
        self.assertEqual(res.issues, [])
        only, both = res.features
        self.assertEqual(only["geometry"]["coordinates"], [[ring]])
        self.assertEqual(len(both["geometry"]["coordinates"]), 2)
        # The exact outline beats a partly covered parcel for the pin.
        self.assertEqual(both["properties"]["pin"], ic.interior_point(ring))

    def test_bad_outline_is_an_error(self):
        res, _ = run([row(naziv="X", poligon='{"type":"Polygon","coordinates":[[[0,0],[1,0],[1,1],[0,0]]]}')])
        self.assertIn("nije u Hrvatskoj", res.errors[0].message)

    def test_area_falls_back_to_parcel_area(self):
        res, _ = run([row(naziv="A", koncesionar="X", vrijedi_do="2030-01-01", ko="301558", kc="753/1")])
        self.assertEqual(res.features[0]["properties"]["concession"]["areaM2"], 22797)

    def test_problems_are_reported(self):
        rows = [
            row(naziv="Bez koncesionara", status="koncesija", lat="43.3", lon="16.4"),
            row(naziv="Kriva k.o.", koncesionar="X", ko="Nepostojeće", kc="1/1"),
            row(naziv="Dvoznačna k.o.", koncesionar="X", ko="Dol", kc="1/1"),
            row(naziv="Loš datum", koncesionar="X", vrijedi_do="31.02.2030.", lat="43.3", lon="16.4"),
            row(naziv="Izvan HR", lat="48.1", lon="11.5"),
            row(naziv="Bez lokacije"),
            row(naziv="Obrnuti datumi", koncesionar="X", vrijedi_od="2030-01-01", vrijedi_do="2020-01-01", lat="43.3", lon="16.4"),
        ]
        res, _ = run(rows)
        self.assertEqual(res.features, [])
        msgs = {i.name: i.message for i in res.errors}
        self.assertIn("bez koncesionara", msgs["Bez koncesionara"])
        self.assertIn("ne postoji", msgs["Kriva k.o."])
        self.assertIn("300001, 300002", msgs["Dvoznačna k.o."])
        self.assertIn("31.02.2030", msgs["Loš datum"])
        self.assertIn("nisu u Hrvatskoj", msgs["Izvan HR"])
        self.assertIn("nema lokacije", msgs["Bez lokacije"])
        self.assertIn("prije", msgs["Obrnuti datumi"])

    def test_warnings_keep_the_row(self):
        rows = [
            row(id="a", naziv="Zamijenjene koord.", lat="16.4", lon="43.3"),
            row(id="a", naziv="Isti id", lat="43.3", lon="16.4"),
            row(naziv="Istekla", koncesionar="X", vrijedi_do="2024-05-31", lat="43.3", lon="16.4"),
            row(naziv="Jedna ne postoji", koncesionar="X", vrijedi_do="2030-01-01", ko="Bol", kc="753/1; 99999/9"),
        ]
        res, _ = run(rows)
        self.assertEqual(len(res.features), 4)
        self.assertEqual(res.errors, [])
        text = " | ".join(i.message for i in res.issues)
        self.assertIn("zamijenjeni", text)
        self.assertIn("se ponavlja", text)
        self.assertIn("istekla", text)
        self.assertIn("99999/9 ne postoji", text)
        self.assertEqual(res.features[0]["geometry"]["coordinates"], [16.4, 43.3])
        self.assertEqual(res.features[1]["properties"]["id"], "a-2")
        self.assertEqual(len(res.features[3]["geometry"]["coordinates"]), 1)

    def test_offline_without_cache_reports_instead_of_crashing(self):
        cad = ic.Cadastre(None, None, log=lambda m: None)
        r = dict(zip(ic.TEMPLATE_HEADER, row(naziv="X", koncesionar="Y", ko="Bol", kc="1/1")))
        res = ic.import_rows(ic.TEMPLATE_HEADER, [r], cad, TODAY)
        self.assertIn("cacheu", res.errors[0].message)


class FileTest(unittest.TestCase):
    def test_cp1250_comma_separated_export_with_croatian_headers(self):
        text = ("Naziv plaže,Koncesionar,Datum isteka,Geo širina,Geo dužina\n"
                "Plaža Čiovo,Đurđa d.o.o.,30.4.2031.,\"43,49\",\"16,27\"\n")
        with tempfile.TemporaryDirectory() as d:
            src, out = os.path.join(d, "in.csv"), os.path.join(d, "out.geojson")
            with open(src, "wb") as f:
                f.write(text.encode("cp1250"))
            code = ic.main([src, "-o", out, "--offline", "--cache", os.path.join(d, "c.json"), "--strict"])
            self.assertEqual(code, 0)
            with open(out, encoding="utf-8") as fh:
                f = json.load(fh)["features"][0]
            self.assertEqual(f["properties"]["name"], "Plaža Čiovo")
            self.assertEqual(f["properties"]["concession"]["holder"], "Đurđa d.o.o.")
            self.assertEqual(f["geometry"]["coordinates"], [16.27, 43.49])
            self.assertTrue(os.path.exists(os.path.join(d, "out.report.md")))

    def test_strict_exit_code(self):
        with tempfile.TemporaryDirectory() as d:
            src = os.path.join(d, "in.csv")
            with open(src, "w", encoding="utf-8") as f:
                f.write("naziv;lat;lon\nBez lokacije;;\n")
            code = ic.main([src, "-o", os.path.join(d, "o.geojson"), "--offline", "--strict",
                            "--cache", os.path.join(d, "c.json")])
            self.assertEqual(code, 1)


if __name__ == "__main__":
    unittest.main()
