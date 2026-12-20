#!/usr/bin/env python3
"""Bundle the zoomed-out OpenStreetMap tiles, so the country overview shows
instantly and offline.

    python3 tool/fetch_overview_tiles.py -o assets/tiles

For each zoom up to MAX_ZOOM it saves every tile the camera can show while its
centre stays inside the app's pan limit (lib/ui/map_limits.dart), plus a
portrait phone's half screen around it. Tiles are named z_x_y.png in one
folder (Flutter asset folders are not recursive) and listed in index.json,
which the app reads to know which tiles it has. About 120 tiles: a one-off
download that stays within the OSM tile usage policy (it is not bulk
scraping, and the app then asks the tile server for fewer tiles).
"""
from __future__ import annotations

import argparse
import json
import math
import os
import sys
import time
import urllib.request

URL = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
UA = "beach-map-data-tool/1.0"
MIN_ZOOM, MAX_ZOOM = 6, 8
# Box around the pan limit's polygon (west, south, east, north).
CENTRE_BOX = (13.0, 42.2, 19.6, 46.7)
# Half a portrait phone screen in pixels (430 x 950 logical, generous).
HALF_W, HALF_H = 230, 500


def tile_xy(lon: float, lat: float, z: int) -> tuple[float, float]:
    n = 2 ** z
    x = (lon + 180) / 360 * n
    r = math.radians(lat)
    y = (1 - math.asinh(math.tan(r)) / math.pi) / 2 * n
    return x, y


def ranges(z: int) -> tuple[int, int, int, int]:
    w, s, e, n = CENTRE_BOX
    x0, y0 = tile_xy(w, n, z)
    x1, y1 = tile_xy(e, s, z)
    dx, dy = HALF_W / 256, HALF_H / 256
    lim = 2 ** z - 1
    return (max(0, int(x0 - dx)), min(lim, int(x1 + dx)),
            max(0, int(y0 - dy)), min(lim, int(y1 + dy)))


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("-o", "--out", required=True)
    a = ap.parse_args(argv)
    os.makedirs(a.out, exist_ok=True)
    index = {"minZoom": MIN_ZOOM, "maxZoom": MAX_ZOOM, "source": URL,
             "attribution": "© OpenStreetMap contributors", "ranges": {}}
    total = 0
    for z in range(MIN_ZOOM, MAX_ZOOM + 1):
        x0, x1, y0, y1 = ranges(z)
        index["ranges"][str(z)] = [x0, x1, y0, y1]
        for x in range(x0, x1 + 1):
            for y in range(y0, y1 + 1):
                path = os.path.join(a.out, f"{z}_{x}_{y}.png")
                total += 1
                if os.path.exists(path):
                    continue
                req = urllib.request.Request(URL.format(z=z, x=x, y=y),
                                             headers={"User-Agent": UA})
                with urllib.request.urlopen(req, timeout=60) as r:
                    data = r.read()
                with open(path, "wb") as f:
                    f.write(data)
                time.sleep(0.3)
    with open(os.path.join(a.out, "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, indent=1)
    print(f"{total} tiles in {a.out}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
