"""Build the app's offline area catalog from the supplied workbook and GASTAT."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import gzip
import json
from pathlib import Path
import time
from urllib.parse import urlencode
from urllib.request import urlopen

from openpyxl import load_workbook

SERVICE = (
    "https://services7.arcgis.com/co15Y7Q02mBEZqnK/ArcGIS/rest/services/"
    "Map_WFL2/FeatureServer"
)


def query(layer, **params):
    url = f"{SERVICE}/{layer}/query?" + urlencode({"f": "json", "where": "1=1", **params})
    for attempt in range(4):
        try:
            with urlopen(url, timeout=55) as response:
                data = json.load(response)
            if "error" in data:
                raise ValueError(data["error"])
            return data
        except (OSError, ValueError):
            if attempt == 3:
                raise
            time.sleep(attempt + 1)


def download(layer, fields, **options):
    ids = sorted(query(layer, returnIdsOnly="true")["objectIds"])
    groups = [(i, ids[i:i + 350]) for i in range(0, len(ids), 350)]

    def chunk(batch):
        offset, expected = batch
        features = query(
            layer, resultOffset=offset, resultRecordCount=len(expected),
            orderByFields="OBJECTID", outFields=fields, **options
        )["features"]
        if [f["attributes"]["OBJECTID"] for f in features] != expected:
            raise ValueError(f"Incomplete GASTAT batch starting at offset {offset}")
        for feature in features:
            feature["area"] = area_km2(feature.pop("geometry", None))
        return features

    with ThreadPoolExecutor(max_workers=5) as pool:
        return [feature for batch in pool.map(chunk, groups) for feature in batch]



def integer(value):
    if value is None or str(value).strip() in ("", "-", "—"):
        return None
    try:
        return int(value)
    except (ValueError, TypeError):
        return None


def clean(value):
    return str(value).strip() if value is not None else None


def area_km2(geometry):
    rings = (geometry or {}).get("rings", [])
    total = 0.0
    for ring in rings:
        if len(ring) < 3:
            continue
        x0, y0 = ring[0]
        total += sum(
            (x - x0) * (next_y - y0) - (next_x - x0) * (y - y0)
            for (x, y), (next_x, next_y) in zip(ring, ring[1:] + ring[:1])
        )
    return round(abs(total) / 2_000_000, 6) or None


def unique_by_hara(features):
    ids = Counter(f["attributes"]["HARA_ID"] for f in features)
    return {
        f["attributes"]["HARA_ID"]: f
        for f in features
        if f["attributes"]["HARA_ID"] and ids[f["attributes"]["HARA_ID"]] == 1
    }


def build(workbook, output, cache):
    if cache and cache.exists():
        population, housing = json.loads(cache.read_text())
    else:
        population = download(
            10, "OBJECTID,HARA_ID,POPULATION,POINT_X,POINT_Y",
            returnGeometry="true", outSR="6933", maxAllowableOffset="2",
            geometryPrecision="1",
        )
        housing = download(9, "OBJECTID,HARA_ID,NO_OF_HOUSINGS", returnGeometry="false")
        if cache:
            cache.write_text(json.dumps([population, housing], separators=(",", ":")))
    pop = unique_by_hara(population)
    homes = unique_by_hara(housing)
    book = load_workbook(workbook, read_only=True, data_only=True)
    districts = []
    for key, hara, name, city, gov, region, center_key, city_key, gov_key, region_key in (
        book["الأحياء"].iter_rows(min_row=2, values_only=True)
    ):
        if not (key and name and region_key):
            continue
        hara = integer(hara)
        feature = pop.get(hara, {})
        attrs = feature.get("attributes", {})
        house = homes.get(hara, {}).get("attributes", {})
        districts.append([
            key, hara, name, clean(city), clean(gov), clean(region), center_key,
            city_key, gov_key, region_key, integer(attrs.get("POPULATION")),
            feature.get("area"), integer(house.get("NO_OF_HOUSINGS")),
        ])
    branches = []
    for row in book["فروع أسواق النخبة"].iter_rows(min_row=2, values_only=True):
        if not row[0]:
            continue
        name = row[1] or row[2] or row[6] or row[5] or row[0]
        branches.append([row[0], name, *[row[i] for i in (3, 4, 5, 6, 7, 8, 9, 10, 12, 28)]])
    places = [
        list(row[:7]) for row in book["المدن والقرى والتجمعات"].iter_rows(
            min_row=2, values_only=True
        ) if row[0] and row[1]
    ]
    centers = [
        [*row, None] for row in book["المراكز الإدارية"].iter_rows(
            min_row=2, values_only=True
        ) if row[0] and row[1]
    ]
    book.close()
    for description, index in [("population", 10), ("area", 11), ("housing", 12)]:
        print(description, sum(d[index] is not None for d in districts), flush=True)
    print("total", len(districts), "branches", len(branches), flush=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    data = {"districts": districts, "branches": branches, "places": places, "centers": centers}
    output.write_bytes(gzip.compress(
        json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode(), mtime=0
    ))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--cache", type=Path)
    args = parser.parse_args()
    build(args.workbook, args.output, args.cache)
