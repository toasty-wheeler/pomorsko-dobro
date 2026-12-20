"""Offline test for the pomorsko-dobro.mmpi.hr KML converter."""

import html
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "sources"))

import mmpi_portal as mp  # noqa: E402


def placemark(fid, attrs, geom):
    items = "".join(
        f'<li><strong><span class="atr-name">{k}</span>:</strong> '
        f'<span class="atr-value">{v}</span></li>' for k, v in attrs.items())
    return (f'<Placemark id="{fid}"><name>x</name><description>'
            f'{html.escape("<ul>" + items + "</ul>")}</description>'
            f'<MultiGeometry><Point><coordinates>16.4,43.5</coordinates></Point>{geom}'
            f'</MultiGeometry></Placemark>')


SQUARE = ("<Polygon><outerBoundaryIs><LinearRing><coordinates>16.40,43.50 16.41,43.50 "
          "16.41,43.51 16.40,43.51 16.40,43.50</coordinates></LinearRing></outerBoundaryIs>"
          "</Polygon>")
LINE = "<LineString><coordinates>14.31,44.51 14.32,44.52</coordinates></LineString>"


class MmpiPortalTest(unittest.TestCase):
    def test_layers_become_overlay_and_beach_features(self):
        kmls = {
            "mppi_koncesija_podrucje": placemark("mppi_koncesija_podrucje.1", {
                "naziv_podrucja": "Plaža Žnjan",
                "naziv_koncesije": "Koncesija ... plaže Žnjan",
                "namjena_koncesije": "JAVNA MORSKA PLAŽA – PRIRODNA MORSKA PLAŽA",
                "koncesionar": "Žnjan d.o.o., OIB:12345678901",
                "datum_zavrsetka": "14.11.2062.",
                "odluke": '[{"naziv_odluke":"Odluka","link_odluke":"https://nn.hr/1"}]',
                "zupanija": "Splitsko-dalmatinska županija", "opcina_grad": "Split",
            }, SQUARE) + placemark("mppi_koncesija_podrucje.2", {
                "naziv_podrucja": "Marina X", "namjena_koncesije": "LUKA NAUTIČKOG TURIZMA",
            }, SQUARE),
            "mppi_pomorsko_dobro_podrucje": placemark("mppi_pomorsko_dobro_podrucje.3", {
                "naziv_predmeta": "K.O. SUSAK, ZA PODRUČJE NASELJA SUSAK",
                "opcina_grad": "MALI LOŠINJ", "zupanija": "PRIMORSKO-GORANSKA ŽUPANIJA",
            }, LINE),
        }
        feats, beaches = mp.build(kmls, "2026-12-20")
        cats = [f["properties"]["category"] for f in feats]
        self.assertEqual(cats, ["beach", "marina", "boundary"])
        znjan = feats[0]["properties"]
        self.assertEqual(znjan["validTo"], "2062-11-14")
        self.assertEqual(znjan["decisions"], [{"name": "Odluka", "url": "https://nn.hr/1"}])
        self.assertEqual(feats[0]["geometry"]["type"], "Polygon")
        b = feats[2]["properties"]
        self.assertEqual(b["name"], "K.o. Susak, za područje naselja Susak")
        self.assertEqual(b["municipality"], "Mali Lošinj")
        self.assertEqual(b["county"], "Primorsko-goranska županija")
        self.assertEqual(feats[2]["geometry"]["type"], "LineString")
        self.assertEqual(len(beaches), 1)
        bp = beaches[0]["properties"]
        self.assertEqual(bp["status"], "concession")
        self.assertEqual(bp["concession"]["holder"], "Žnjan d.o.o.")
        self.assertIn("https://nn.hr/1", bp["source"])


if __name__ == "__main__":
    unittest.main()
