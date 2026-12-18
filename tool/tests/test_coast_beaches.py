"""Offline tests for the sea-quality and coast-beaches sources and the merge."""

import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "sources"))

import coast_beaches as cb  # noqa: E402
import merge_geojson as mg  # noqa: E402
import sea_quality as sq  # noqa: E402

IZOR = {
    "god": "2026",
    "zup": [
        {"ime": "ISTARSKA ŽUPANIJA"},
        {"ime": "GRAD ZAGREB"},
        {"ime": "PRIMORSKO - GORANSKA ŽUPANIJA"},
        {"ime": "PRIMORSKO - GORANSKA ŽUPANIJA"},  # its lakes
    ],
    "markers": [
        {"lat": 45.42, "lng": 13.51, "lsta": 1, "locj": 1, "lpla": " Kravlji rt ",
         "lgrad": "Umag", "lpodr": "Umag", "lzup": 0},
        {"lat": 45.8, "lng": 15.9, "lsta": 2, "locj": 2, "lpla": "Jarun",
         "lgrad": "Zagreb", "lpodr": "", "lzup": 1},
        {"lat": 45.3, "lng": 14.4, "lsta": 3, "locj": 4, "lpla": "Kantrida",
         "lgrad": "Rijeka", "lpodr": "", "lzup": 2},
        {"lat": 45.4, "lng": 14.8, "lsta": 4, "locj": 1, "lpla": "Jezero",
         "lgrad": "Lokve", "lpodr": "", "lzup": 3},
        {"lat": 45.3, "lng": 14.4, "lsta": 5, "locj": 0, "lpla": "bez ocjene",
         "lgrad": "Rijeka", "lpodr": "", "lzup": 2},
    ],
}


def square(lon, lat, d=0.001):
    return [[lon, lat], [lon + d, lat], [lon + d, lat + d], [lon, lat + d], [lon, lat]]


class SeaQualityTest(unittest.TestCase):
    def test_keeps_graded_coastal_sites_only(self):
        sites = sq.convert(IZOR)
        self.assertEqual([s["id"] for s in sites], [1, 3])
        self.assertEqual(sites[0]["name"], "Kravlji rt")
        self.assertEqual(sites[0]["county"], "Istarska")
        self.assertEqual(sites[1]["grade"], 4)
        self.assertEqual(sites[1]["county"], "Primorsko-goranska")


class CoastBeachesTest(unittest.TestCase):
    def test_join_rings_closes_split_outline(self):
        a = [[0, 0], [1, 0], [1, 1]]
        b = [[0, 1], [1, 1]]  # reversed piece
        c = [[0, 1], [0, 0]]
        rings = cb.join_rings([a, b, c])
        self.assertEqual(len(rings), 1)
        self.assertEqual(rings[0][0], rings[0][-1])
        self.assertEqual(len(rings[0]), 5)

    def test_osm_way_and_izor_site_become_unknown_beaches(self):
        overpass = {"elements": [{
            "type": "way", "id": 7, "tags": {"natural": "beach", "surface": "pebblestone"},
            "geometry": [{"lon": x, "lat": y} for x, y in square(13.51, 45.42)],
        }]}
        sites = [
            # inside the OSM beach: same beach, no extra feature
            {"id": 1, "name": "Kravlji rt", "town": "Umag", "place": "Umag",
             "county": "Istarska", "lat": 45.4205, "lng": 13.5105, "grade": 1},
            # 10 km away: a beach OSM does not have
            {"id": 9, "name": "Plaža X", "town": "Novigrad", "place": "",
             "county": "Istarska", "lat": 45.32, "lng": 13.56, "grade": 2},
        ]
        feats = cb.build(overpass, sites)
        ids = [f["properties"]["id"] for f in feats]
        self.assertEqual(ids, ["osm-w7", "izor-9"])
        osm = feats[0]["properties"]
        self.assertEqual(osm["status"], "unknown")
        self.assertEqual(osm["name"], "Plaža bez imena")
        self.assertEqual(osm["beachType"], "šljunčana")
        self.assertEqual(osm["municipality"], "Umag")
        self.assertEqual(feats[1]["properties"]["place"], "Novigrad")
        self.assertEqual(osm["features"], ["pebble"])

    def test_features_from_tags(self):
        codes, labels = cb.features_of({
            "surface": "pebblestone;sand", "nudism": "customary", "dog": "no",
            "wheelchair": "limited", "supervised": "yes"})
        self.assertEqual(codes, ["pebble", "sand", "naturist", "wheelchair", "lifeguard"])
        self.assertIn("djelomično pristupačna za kolica", labels)
        self.assertNotIn("psi dopušteni", labels)


class MergeTest(unittest.TestCase):
    def feat(self, fid, status, geom, **props):
        return {"type": "Feature", "properties": {"id": fid, "status": status, **props},
                "geometry": geom}

    def test_unknown_beach_under_a_known_one_is_dropped(self):
        known = self.feat("istra-1", "concession",
                          {"type": "Polygon", "coordinates": [square(13.6, 45.0, 0.0005)]})
        covering = self.feat("osm-w1", "unknown",
                             {"type": "Polygon", "coordinates": [square(13.599, 44.999, 0.003)]})
        nearby_point = self.feat("izor-1", "unknown",
                                 {"type": "Point", "coordinates": [13.6012, 45.0003]})
        far = self.feat("osm-w2", "unknown",
                        {"type": "Point", "coordinates": [13.7, 45.1]})
        covering["properties"].update(features=["sand", "dogs"], beachType="pješčana",
                                      facilities=["psi dopušteni"])
        out, dropped = mg.drop_duplicates([known, covering, nearby_point, far])
        self.assertEqual([f["properties"]["id"] for f in out], ["istra-1", "osm-w2"])
        self.assertEqual(dropped, 2)
        # the concession keeps its status but gains the mapped beach's amenities
        self.assertEqual(out[0]["properties"]["status"], "concession")
        self.assertEqual(out[0]["properties"]["features"], ["sand", "dogs"])
        self.assertEqual(out[0]["properties"]["beachType"], "pješčana")


if __name__ == "__main__":
    unittest.main()
