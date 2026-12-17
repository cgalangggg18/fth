"""Build one pin per Region III barangay that passes the backend's own check.

Uses the listed center when the live rule accepts it (that is where the website
centers its map); otherwise searches the barangay's boundary for the point
farthest from its edges that the full check accepts. Every pin is verified
with farmers.web_views.check_address exactly as the live server runs it.

The app sends the pin for the barangay the buyer picks, so buyer registration
passes the backend's "Confirm pin" rule without a map. The point is somewhere
inside the barangay, not the buyer's exact house.

Rerun it whenever the backend's Region III files change. From a checkout of
the backend's fth-web-v2 branch, with its requirements installed (Python 3.14):

    PYTHONPATH=. python <path-to-app>/tool/build_region3_pins.py \
        <path-to-app>/assets/data/region3_pins.json
"""
import json
import math
import os
import sys

import django

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "fth_backend.settings")
django.setup()

from dashboard.region3 import (  # noqa: E402
    geography,
    geometry_contains,
    lookup_index,
    postal_codes,
)
from farmers.web_views import check_address  # noqa: E402

provinces, _ = geography()
zips = postal_codes()
geometries = {
    barangay["code"]: (geometry, bounds)
    for _, _, _, _, barangays in lookup_index()
    for barangay, geometry, bounds in barangays
}


def fmt(lat, lng):
    return f"{lat:.6f}, {lng:.6f}"


def passes(province, city, barangay, gps):
    return check_address({
        "street_address": "x",
        "barangay": barangay["name"],
        "municipality_city": city["name"],
        "province": province["name"],
        "postal_code": zips.get(city["code"], "1234"),
        "country": "Philippines",
        "gps_coordinates": gps,
    }) is None


def rings(geometry):
    polygons = geometry["coordinates"]
    if geometry["type"] == "Polygon":
        polygons = [polygons]
    for polygon in polygons:
        yield from polygon


def edge_distance(geometry, x, y):
    best = math.inf
    for ring in rings(geometry):
        for i in range(len(ring)):
            x1, y1 = ring[i - 1]
            x2, y2 = ring[i]
            dx, dy = x2 - x1, y2 - y1
            length = dx * dx + dy * dy
            t = 0 if length == 0 else max(0, min(1, ((x - x1) * dx + (y - y1) * dy) / length))
            px, py = x1 + t * dx - x, y1 + t * dy - y
            best = min(best, px * px + py * py)
    return math.sqrt(best)


def search(province, city, barangay):
    geometry, (min_x, min_y, max_x, max_y) = geometries[barangay["code"]]
    for steps in (16, 40, 100):
        inside = []
        for i in range(steps + 1):
            for j in range(steps + 1):
                x = min_x + (max_x - min_x) * (i + 0.5) / (steps + 1)
                y = min_y + (max_y - min_y) * (j + 0.5) / (steps + 1)
                if geometry_contains(geometry, x, y):
                    inside.append((edge_distance(geometry, x, y), x, y))
        inside.sort(reverse=True)
        for _, x, y in inside[:60]:
            gps = fmt(y, x)
            if passes(province, city, barangay, gps):
                return gps
    return None


pins, how, missing = {}, {"center": 0, "searched": 0}, []
for province in provinces:
    for city in province["cities"]:
        for barangay in city["barangays"]:
            center = barangay.get("center")
            gps = fmt(*center) if center else None
            if gps and passes(province, city, barangay, gps):
                how["center"] += 1
            else:
                gps = search(province, city, barangay)
                if gps is None:
                    missing.append((province["name"], city["name"], barangay["name"]))
                    continue
                how["searched"] += 1
            pins[barangay["code"]] = gps

out = sys.argv[1]
with open(out, "w", encoding="utf-8", newline="\n") as file:
    json.dump(
        {
            "source": "Built from the FTH backend's Region III data (fth-web-v2). "
            "One point per barangay that passes the backend's address check.",
            "pins": pins,
        },
        file,
        separators=(",", ":"),
    )
print(f"pins: {len(pins)}  from center: {how['center']}  searched: {how['searched']}  none: {len(missing)}")
for item in missing:
    print("NO VALID POINT:", item)
