#!/usr/bin/env python3
"""Writes the data of the world map: Map/countries.bin (address -> country) and Map/world.json (outlines).

Usage: tools/make_map.py <dbip-country-lite-YYYY-MM.csv.gz> <ne_50m_admin_0_countries.geojson>
  https://db-ip.com/db/download/ip-to-country-lite  (CC BY 4.0, the app must name DB-IP.com)
  https://github.com/nvkelso/natural-earth-vector    (public domain)

countries.bin, little endian: UInt32 count of IPv4 ranges, UInt32 count of IPv6 ranges, IPv4 starts (UInt32),
IPv6 starts (the upper UInt64), then two letters per range, IPv4 first. A range ends where the next one starts.
"""
import csv, gzip, ipaddress, json, math, struct, sys
from pathlib import Path

WIDTH = 10_000  # units of the map from west to east
TOLERANCE = 2.5
# Not in the outlines, but in the address data: longitude and latitude.
EXTRA = {"BQ": (-68.3, 12.2), "BV": (3.4, -54.4), "CC": (96.8, -12.2), "CX": (105.6, -10.5), "GF": (-53.1, 3.9), "GI": (-5.35, 36.1),
         "GP": (-61.5, 16.2), "MQ": (-61.0, 14.6), "RE": (55.5, -21.1), "SJ": (16.0, 78.0), "TK": (-171.8, -9.2), "UM": (166.6, 19.3), "YT": (45.2, -12.8)}


def natural_earth(longitude, latitude):
    l, p = math.radians(longitude), math.radians(latitude)
    p2, p4 = p * p, p ** 4
    return (l * (0.8707 - 0.131979 * p2 + p4 * (-0.013791 + p4 * (0.003971 * p2 - 0.001529 * p4))),
            p * (1.007226 + p2 * (0.015085 + p4 * (-0.044475 + 0.028874 * p2 - 0.005916 * p4))))


LEFT, TOP = natural_earth(-180, 0)[0], natural_earth(0, 84)[1]
SCALE = WIDTH / (-2 * LEFT)
HEIGHT = round((TOP - natural_earth(0, -57)[1]) * SCALE)


def project(point):
    x, y = natural_earth(point[0], max(point[1], -89))
    return round((x - LEFT) * SCALE), round((TOP - y) * SCALE)


def simplify(points):
    """Douglas-Peucker: drops points that are closer to the line than the tolerance."""
    keep, parts = {0, len(points) - 1}, [(0, len(points) - 1)]
    while parts:
        first, last = parts.pop()
        (ax, ay), (bx, by) = points[first], points[last]
        length = math.hypot(bx - ax, by - ay)
        far, index = 0, None
        for i in range(first + 1, last):
            x, y = points[i]
            d = abs((bx - ax) * (ay - y) - (ax - x) * (by - ay)) / length if length else math.hypot(x - ax, y - ay)
            if d > far:
                far, index = d, i
        if far > TOLERANCE:
            keep.add(index)
            parts += [(first, index), (index, last)]
    return [points[i] for i in sorted(keep)]


def area(ring):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:]))) / 2


def world(source):
    countries = []
    for feature in json.loads(Path(source).read_text())["features"]:
        properties, geometry = feature["properties"], feature["geometry"]
        code = properties["ISO_A2_EH"]
        if code == "AQ":
            continue
        polygons = geometry["coordinates"] if geometry["type"] == "MultiPolygon" else [geometry["coordinates"]]
        rings = sorted(([project(p) for p in ring] for polygon in polygons for ring in polygon), key=area, reverse=True)
        rings = [simplify(r) for i, r in enumerate(rings) if i == 0 or area(r) > 12]
        countries.append({"code": "" if code == "-99" else code, "center": project((properties["LABEL_X"], properties["LABEL_Y"])),
                          "rings": [[v for p in r for v in p] for r in rings if len(r) > 3]})
    countries += [{"code": code, "center": project(point), "rings": []} for code, point in EXTRA.items()]
    return {"width": WIDTH, "height": HEIGHT, "countries": countries}


def ranges(source):
    v4, v6 = [], []
    with gzip.open(source, "rt") as file:
        for first, last, code in csv.reader(file):
            address = ipaddress.ip_address(first)
            if address.version == 4:
                start, target, public = int(address), v4, int(address) < 224 << 24
            else:
                # Only 2000::/3 is public. The source has a country for some of the rest.
                start, target, public = int(address) >> 64, v6, int(address) >> 125 == 1
            code = code if public else "ZZ"
            if target and target[-1][0] == start:
                continue  # smaller than /64
            if not target or target[-1][1] != code:
                target.append((start, code))
    return v4, v6


if __name__ == "__main__":
    folder = Path(__file__).parent.parent / "Map"
    v4, v6 = ranges(sys.argv[1])
    with open(folder / "countries.bin", "wb") as file:
        file.write(struct.pack("<II", len(v4), len(v6)))
        file.write(struct.pack(f"<{len(v4)}I", *(r[0] for r in v4)))
        file.write(struct.pack(f"<{len(v6)}Q", *(r[0] for r in v6)))
        file.write("".join(r[1] for r in v4 + v6).encode("ascii"))
    (folder / "world.json").write_text(json.dumps(world(sys.argv[2]), separators=(",", ":")))
    print(len(v4), "IPv4 and", len(v6), "IPv6 ranges")
