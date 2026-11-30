"""Package Overture Places from GeoParquet as small offline slippy tiles."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from itertools import groupby
import gzip
import json
from pathlib import Path
from urllib.request import urlopen

import duckdb

STAC = "https://stac.overturemaps.org"
BORDER = "https://raw.githubusercontent.com/johan/world.geo.json/master/countries/SAU.geo.json"
ZOOM = 9


def get(url):
    with urlopen(url, timeout=30) as f:
        return json.load(f)


def build(release, directory, extensions):
    collection = get(f"{STAC}/{release}/places/place/collection.json")
    items = [link["href"] for link in collection["links"] if link["rel"] == "item"]
    with ThreadPoolExecutor(max_workers=5) as pool:
        urls = [
            item["assets"]["aws"]["href"] for item in pool.map(get, items)
            if item["bbox"][0] <= 56.5 and item["bbox"][2] >= 34
            and item["bbox"][1] <= 32.3 and item["bbox"][3] >= 16
        ]
    border = json.dumps(get(BORDER)["features"][0]["geometry"])
    conn = duckdb.connect(config={"extension_directory": str(extensions), "threads": 3})
    conn.execute("INSTALL httpfs")
    conn.execute("LOAD httpfs")
    conn.execute("INSTALL spatial")
    conn.execute("LOAD spatial")
    conn.execute("SET enable_geoparquet_conversion=false")
    cursor = conn.execute(
        f"""
        WITH candidates AS (
          SELECT id, names, basic_category, taxonomy, brand, addresses,
                 confidence, operating_status, websites,
                 list_distinct(list_transform(
                    list_filter(sources, lambda s: s.property IS NULL OR s.property = ''),
                    lambda s: s.dataset
                 )) AS contributors,
                 bbox.ymin AS lat, bbox.xmin AS lon
          FROM read_parquet(?)
          WHERE bbox.xmin BETWEEN 34 AND 56.5 AND bbox.ymin BETWEEN 16 AND 32.3
        ), region AS (
          SELECT ST_Buffer(ST_GeomFromGeoJSON(?), 0.03) AS geometry
        )
        SELECT floor((lon + 180) / 360 * {2**ZOOM})::INT AS x,
               floor((1 - asinh(tan(radians(lat))) / pi()) / 2 * {2**ZOOM})::INT AS y,
               id, round(lat, 7), round(lon, 7), names, basic_category, taxonomy,
               brand, addresses, round(confidence, 3), operating_status,
               websites, contributors
        FROM candidates, region
        WHERE ST_Intersects(region.geometry, ST_Point(lon, lat))
           OR list_contains(list_transform(addresses, lambda a: a.country), 'SA')
        ORDER BY x, y, id
        """,
        [urls, border],
    )
    directory.mkdir(parents=True, exist_ok=True)

    def rows():
        while batch := cursor.fetchmany(2048):
            yield from batch

    manifest = {"release": release, "zoom": ZOOM, "tiles": [], "rows": 0}
    for (x, y), group in groupby(rows(), key=lambda r: r[:2]):
        name = f"{x}-{y}"
        compact = [r[2:] for r in group]
        (directory / f"{name}.gz").write_bytes(gzip.compress(
            json.dumps(compact, ensure_ascii=False, separators=(",", ":")).encode(), mtime=0,
        ))
        manifest["tiles"].append(name)
        manifest["rows"] += len(compact)
    (directory / "catalog.json").write_text(json.dumps(manifest, separators=(",", ":")))
    print(release, manifest["rows"], len(manifest["tiles"]), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release")
    parser.add_argument("directory", type=Path)
    parser.add_argument("extensions", type=Path)
    args = parser.parse_args()
    build(args.release, args.directory, args.extensions)
