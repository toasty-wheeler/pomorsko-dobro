"""Offline tests for the Istria overview converter."""

import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "sources"))

import import_concessions as ic  # noqa: E402
import istria_concessions as ist  # noqa: E402
from test_import_concessions import FakeDgu  # noqa: E402


def ev(kind, payload):
    return (0, 0, kind, payload)


EVENTS = [
    ev("text", "II. UZGOJ RIBA I ŠKOLJAKA"),
    ev("row", ["1.", "SARGUS", "09.04.2009. - 09.04.2029.", "uzgoj školjaka"]),
    ev("text", "III. MORSKE PLAŽE"),
    ev("text", "1. PLAVA LAGUNA d.d. POREČ"),
    ev("text", "– datum početka i isteka koncesije: 18.04.2013. - 18.04.2033."),
    ev("text", "– Odluka o davanju koncesije … („Službene novine"),
    ev("text", "Istarske županije“ broj 3/13, 10/15, 19/16 i 9/18)"),
    ev("row", ["Red. broj", "Područje pomorskog dobra (Grad/Općina)", "broj katastarske čestice", "površina u m²"]),
    ev("row", ["1.", "SOL UMAG (Umag) plaže hotela", "dio 1989 1990 1991 dio 1992", "1116 833 1799 1075"]),
    ev("row", ["", "privez za plovila gostiju", "dio 1992", "445"]),
    ev("text", "2. VALAMAR RIVIERA d.d."),
    ev("text", "– datum početka i isteka koncesije: 26.06.2013. - 26.06.2033."),
    ev("row", ["1.", "Morske plaže hotela „Pical“ i „Zagreb“ (Grad Poreč)",
               "3700, 3701, dio k.č. 3705, i dio 2778, sve k.o. Poreč", "12100"]),
    ev("row", ["1.", "plaža Bellevue II u TN Girandella (dio A i dio B) (Grad Labin/k.o. Rabac)", "dio 1075", "2.228,00"]),
    ev("text", "IV. OSTALE KONCESIJE"),
    ev("text", "1. AWA d.o.o. Pula"),
]


class ParseTest(unittest.TestCase):
    def setUp(self):
        self.contracts = ist.parse_events(EVENTS)

    def test_only_beach_section_with_dates_and_gazette(self):
        self.assertEqual([c.holder for c in self.contracts], ["PLAVA LAGUNA d.d. POREČ", "VALAMAR RIVIERA d.d."])
        c = self.contracts[0]
        self.assertEqual((c.valid_from, c.valid_to), ("2013-04-18", "2033-04-18"))
        self.assertEqual(c.decision, "Službene novine Istarske županije 3/13, 10/15, 19/16 i 9/18")

    def test_parcels_areas_parts_and_sub_items(self):
        loc = self.contracts[0].locations[0]
        self.assertEqual([(p.kc, p.area, p.part) for p in loc.parcels],
                         [("1989", 1116, True), ("1990", 833, False), ("1991", 1799, False), ("1992", 1075, True)])
        self.assertEqual(loc.town_hint, "Umag")
        self.assertEqual(loc.extras, ["privez za plovila gostiju (445 m²)"])
        self.assertEqual(loc.land_m2, 1116 + 833 + 1799 + 1075)

    def test_group_total_is_not_given_to_one_parcel(self):
        pical = self.contracts[1].locations[0]
        self.assertEqual([p.kc for p in pical.parcels], ["3700", "3701", "3705", "2778"])
        self.assertTrue(all(p.area is None for p in pical.parcels))
        self.assertEqual(pical.land_m2, 12100)
        self.assertEqual(pical.ko_hint, "Poreč")

    def test_town_parenthesis_wins_over_part_parenthesis(self):
        bellevue = self.contracts[1].locations[1]
        self.assertEqual(bellevue.ko_hint, "Rabac")
        self.assertEqual([(p.kc, p.area) for p in bellevue.parcels], [("1075", 2228)])

    def test_names_and_candidates(self):
        self.assertEqual(ist.beach_name(self.contracts[0].locations[0]), "Sol Umag – plaže hotela")
        self.assertEqual(ist.town_candidates("Umag", "X", "REZIDENCIJA SKIPER – Savudrija (Umag) plaže"),
                         ["Savudrija", "Umag"])
        self.assertEqual(ist.town_candidates("", "MAISTRA d.d. ROVINJ", "otok KATARINA plaže"), ["Rovinj"])


class ResolveTest(unittest.TestCase):
    """Uses the real DGU fixture: 753/1 (22,797 m²) and 744/1 in k.o. Bol (301558)."""

    def cad(self):
        return ic.Cadastre(FakeDgu(), None, log=lambda m: None)

    def loc(self, *parcels, hint="Bol", ko=""):
        return ist.Location(contract=1, name="X (Bol)", town_hint=hint, ko_hint=ko,
                            parcels=[ist.Parcel(*p) for p in parcels])

    def test_exact_area_confirms(self):
        code, name, note = ist.resolve_ko(self.cad(), self.loc(("753/1", 22797, False)), "H")
        self.assertEqual((code, name), ("301558", "Bol"))
        self.assertIn("1 od 1 površina točno", note)

    def test_granted_area_larger_than_parcel_rejects(self):
        code, _, note = ist.resolve_ko(self.cad(), self.loc(("753/1", 40000, False)), "H")
        self.assertEqual(code, "")
        self.assertIn("dano 40000 m²", note)

    def test_named_ko_is_trusted_but_differences_noted(self):
        code, _, note = ist.resolve_ko(self.cad(), self.loc(("753/1", 40000, True), ko="Bol"), "H")
        self.assertEqual(code, "301558")
        self.assertIn("navedena u popisu", note)
        self.assertIn("Razlike", note)


if __name__ == "__main__":
    unittest.main()
