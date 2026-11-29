#!/usr/bin/env python3
"""Reduce a Geofabrik GCC OSM extract to Saudi POIs for on-device studies."""

import argparse
import gzip
import json

import osmium
from shapely import Point, prepare
from shapely.geometry import shape

SHOP = set("supermarket convenience grocery general wholesale greengrocer bakery butcher dairy frozen_food food deli confectionery department_store".split())
AMENITY = set("school college university hospital clinic bank place_of_worship fuel marketplace bus_station community_centre pharmacy parking".split())
NAMES = ("name:ar", "name", "name:en", "brand", "brand:ar", "brand:en", "alt_name", "operator")
FIELDS = (*NAMES, "shop", "amenity", "office", "public_transport", "leisure", "disused", "abandoned", "opening_hours")


class SaudiPois(osmium.SimpleHandler):
    def __init__(self, country):
        super().__init__()
        self.country = country
        self.rows = []

    @staticmethod
    def relevant(tags):
        shop = tags.get("shop")
        return (
            shop in SHOP
            or tags.get("amenity") in AMENITY
            or tags.get("office") == "government"
            or tags.get("public_transport") == "station"
            or tags.get("leisure") in ("fitness_centre", "sports_centre")
            or (shop and any(tags.get(name) for name in NAMES))
        ) and tags.get("disused") != "yes" and tags.get("abandoned") != "yes"

    def append(self, obj, kind, lon, lat):
        if not (34 < lon < 57 and 16 < lat < 33 and self.country.covers(Point(lon, lat))):
            return
        self.rows.append({
            "type": kind, "id": obj.id, "lat": round(lat, 6), "lon": round(lon, 6),
            "tags": {field: obj.tags[field] for field in FIELDS if field in obj.tags},
        })

    def node(self, node):
        if self.relevant(node.tags) and node.location.valid():
            self.append(node, "node", node.location.lon, node.location.lat)

    def way(self, way):
        if self.relevant(way.tags):
            points = [node.location for node in way.nodes if node.location.valid()]
            if points:
                lon = (min(p.lon for p in points) + max(p.lon for p in points)) / 2
                lat = (min(p.lat for p in points) + max(p.lat for p in points)) / 2
                self.append(way, "way", lon, lat)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("gcc_pbf")
    parser.add_argument("natural_earth_geojson")
    parser.add_argument("output")
    args = parser.parse_args()
    with open(args.natural_earth_geojson, encoding="utf-8") as source:
        country = shape(next(f["geometry"] for f in json.load(source)["features"]
                             if f["properties"]["ADM0_A3"] == "SAU"))
    prepare(country)
    handler = SaudiPois(country)
    with osmium.io.Reader(args.gcc_pbf) as reader:
        stamp = reader.header().get("osmosis_replication_timestamp")
    handler.apply_file(args.gcc_pbf, locations=True, idx="flex_mem")
    handler.rows.sort(key=lambda r: (r["type"], r["id"]))
    with open(args.output, "wb") as raw, gzip.GzipFile(filename="", fileobj=raw, mode="wb", mtime=0) as result:
        result.write(json.dumps({"stamp": stamp, "elements": handler.rows}, ensure_ascii=False,
                                separators=(",", ":")).encode("utf-8"))
    print(f"{len(handler.rows)} POIs from {stamp}")


if __name__ == "__main__":
    main()
