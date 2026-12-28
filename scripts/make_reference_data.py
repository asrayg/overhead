#!/usr/bin/env python3
"""Rebuild the compact tables in Shared/Resources from public sources.

Usage: python3 scripts/make_reference_data.py airports.csv airlines.csv
  airports.csv  https://davidmegginson.github.io/ourairports-data/airports.csv (public domain)
  airlines.csv  https://github.com/vradarserver/standing-data  airlines/schema-01 (CC0-1.0)
"""
import csv, pathlib, sys

out = pathlib.Path(__file__).resolve().parent.parent / "Shared" / "Resources"
clean = lambda s: " ".join((s or "").split())

rows = []
for r in csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")):
    kind = {"large_airport": "L", "medium_airport": "M", "small_airport": "S"}.get(r["type"])
    if not kind or (kind == "S" and r["scheduled_service"] != "yes"):
        continue
    icao = clean(r["icao_code"] or r["gps_code"] or r["ident"])
    rows.append([icao, clean(r["iata_code"]), clean(r["name"]), clean(r["municipality"]),
                 f'{float(r["latitude_deg"]):.4f}', f'{float(r["longitude_deg"]):.4f}', kind])
rows.sort()
(out / "airports.tsv").write_text("\n".join("\t".join(r) for r in rows) + "\n", encoding="utf-8")

airlines = {}
for r in csv.DictReader(open(sys.argv[2], encoding="utf-8-sig")):
    if len(r["ICAO"]) == 3 and r["Name"]:
        airlines.setdefault(r["ICAO"], [r["ICAO"], clean(r["IATA"]), clean(r["Name"])])
(out / "airlines.tsv").write_text("\n".join("\t".join(airlines[k]) for k in sorted(airlines)) + "\n", encoding="utf-8")
print(len(rows), "airports,", len(airlines), "airlines")
