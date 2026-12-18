"""Offline tests for the Crikvenica plan converter (rows copied from the real PDF)."""

import os
import sys
import unittest
from datetime import date

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "sources"))

import crikvenica_plan as cp  # noqa: E402

ROWS = [
    ["", "UKUPNO", "1.454.284,00"],
    ["JADRANOVO", "", "", "", "", "", ""],
    ["1. Plaža Grabrova –pješčana plaža na nasipu (k.č.br. 8502 k.o. Jadranovo)", "", "", "", "", "", ""],
    ["Oznaka lokacije", "Djelatnost", "Sredstvo", "Količina /broj sredstava/", "Rok", "Godina", "Broj dozvola"],
    ["1.1.1", "", "Iznajmljivanje sredstava", "gliser za vuču, sa opremom", "1 kom", "5 godina", "2024", "1", ""],
    ["1.2.6", "", "Ugostiteljstvo i trgovina", "montažni objekt do 15 m2-bar", "1 kom", "", "", "", ""],
    ["", "", "", "pripadajuća terasa objekta", "20 m2", "", "", "", ""],
    ["1.3.3", "", "Komercijalno - rekreacijski sadržaji", "suncobrani, ležaljke", "120 kom", "", "", "", ""],
    ["DRAMALJ", "", "", "", "", "", "", "", "", ""],
    ["", "5. Plaža Kačjak", "", "", "", "", "", "", "", ""],
    ["", "(k.č. br. 5556/9, 8390 i dr., K.O.Jadranovo)", "", "", "", "", "", "", "", ""],
    ["5.3.3", "", "Komercijalno", "suncobrani, ležaljke", "", "240 kom", "5 godina", "13.07. 2028", "1", ""],
    ["", "11. Plaža Vrh Omorike", "", "", "", "", "", "", ""],
    ["", "(k.č.br. 3997, 3882/1, k.o. Dramalj i k.č.br. 9155, k.o.Crikvenica)", "", "", "", "", "", "", ""],
    ["11.2.6a", "", "Ugostiteljstvo i trgovina", "Kiosk ili montažni objekt do 15 m2", "1 kom / trgovačka djelatnost", "5 godina", "2024", "1", ""],
    ["CRIKVENICA", "", "", "", "", "", "", "", "", ""],
    ["", "16. GRADSKA PLAŽA CRIKVENICA", "", "", "", "", "", "", "", "", ""],
    ["", "/predio od plave gljive do aquagana/", "", "", "", "", "", "", "", "", ""],
    ["", "(k.č.br., 9195 dio, 1136/1, 1140/3 i dr. k.o. Crikvenica)", "", "", "", "", "", "", "", "", ""],
    ["", "Rok izdavanja dozvole je do potpisivanja ugovora o koncesiji, a najduže dvije godine", "", "", ""],
    ["16.3.3", "", "Komercijalno", "suncobrani, ležaljke", "", "150 kom", "2 godine", "2024", "", "1", ""],
    ["", "19. Plaža hotela Kaštel", "", "", "", "", "", "", ""],
    ["", "(k.č.br. 9517 i dr., k.o. Crikvenica)", "", "", "", "", "", "", ""],
    ["19.3.3", "", "Komercijalno", "suncobrani, ležaljke", "60 kom", "5 godina", "22.11. 2025", "1", ""],
    ["5-pribor i oprema za ronjenje"],
]
TODAY = date(2026, 12, 18)


class ParcelsTest(unittest.TestCase):
    def test_single_ko(self):
        parcels, partial, incomplete = cp.parse_parcels("(k.č.br. 3887, 732/19 k.o. Dramalj)")
        self.assertEqual(parcels, [("3887", "Dramalj"), ("732/19", "Dramalj")])
        self.assertFalse(partial or incomplete)

    def test_two_kos_partial_and_incomplete(self):
        parcels, _, _ = cp.parse_parcels("(k.č.br. 3997, 3882/1, k.o. Dramalj i k.č.br. 9155, k.o.Crikvenica)")
        self.assertEqual(parcels, [("3997", "Dramalj"), ("3882/1", "Dramalj"), ("9155", "Crikvenica")])
        _, partial, incomplete = cp.parse_parcels("(k.č.br. 9195 dio, 1136/1 i dr. k.o. Crikvenica)")
        self.assertTrue(partial and incomplete)
        _, partial, _ = cp.parse_parcels("(k.č.br. 8502-dio, K.O.Jadranovo)")
        self.assertTrue(partial)


class PlanTest(unittest.TestCase):
    def setUp(self):
        self.locs = cp.parse_rows(ROWS)
        self.rows = {r["id"]: r for r in cp.to_csv_rows(self.locs, today=TODAY)}

    def test_locations_and_settlements(self):
        self.assertEqual([l.no for l in self.locs], [1, 5, 11, 16, 19])
        self.assertEqual(self.locs[0].name, "Plaža Grabrova –pješčana plaža na nasipu")
        self.assertEqual(self.locs[0].settlement, "JADRANOVO")
        self.assertEqual(self.locs[3].settlement, "CRIKVENICA")

    def test_items_skip_terrace_rows_and_legend(self):
        r = self.rows["crikvenica-01"]
        self.assertEqual(r["dozvole"].split(" | "), [
            "gliser za vuču, sa opremom (1 kom, 5 godina)",
            "montažni objekt do 15 m2-bar (1 kom)",
            "suncobrani, ležaljke (120 kom)",
        ])
        self.assertEqual((r["ko"], r["kc"]), ("Jadranovo", "8502"))

    def test_future_date_means_active_concession(self):
        r = self.rows["crikvenica-05"]
        self.assertEqual(r["status"], "koncesija")
        self.assertEqual(r["vrijedi_do"], "2028-07-13")
        self.assertIn("Nije navedeno", r["koncesionar"])

    def test_past_concession_date_means_permit_with_note(self):
        r = self.rows["crikvenica-19"]
        self.assertEqual(r["status"], "dozvola")
        self.assertIn("istekla je 22.11.2025", r["napomena"])

    def test_multi_ko_uses_kc_at_ko(self):
        r = self.rows["crikvenica-11"]
        self.assertEqual(r["ko"], "")
        self.assertEqual(r["kc"], "3997@Dramalj; 3882/1@Dramalj; 9155@Crikvenica")

    def test_area_note_and_caveats(self):
        r = self.rows["crikvenica-16"]
        self.assertEqual(r["naziv"], "Gradska plaža Crikvenica – predio od plave gljive do aquagana")
        self.assertIn("do potpisivanja ugovora o koncesiji", r["napomena"])
        self.assertIn("dio čestice", r["napomena"])
        self.assertIn("'i dr.'", r["napomena"])
        self.assertIn("lokacija 16", r["izvor"])


if __name__ == "__main__":
    unittest.main()
