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

# Optional: runways.csv (OurAirports) and a folder of VRS model-type/schema-01 CSVs.
if len(sys.argv) > 4:
    ident = {}
    for r in csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")):
        ident[r["ident"]] = (clean(r["icao_code"] or r["gps_code"] or r["ident"]), r["elevation_ft"])
    known = {r[0] for r in rows}
    lines = []
    for r in csv.DictReader(open(sys.argv[3], encoding="utf-8-sig")):
        icao = ident.get(r["airport_ident"], ("", ""))[0]
        ends = [r[k] for k in ("le_latitude_deg", "le_longitude_deg", "he_latitude_deg", "he_longitude_deg")]
        if icao not in known or r["closed"] == "1" or not r["length_ft"] or r["le_ident"].startswith("H"):
            continue
        pos = [f"{float(e):.5f}" for e in ends] if all(ends) else [""] * 4
        lines.append([icao, clean(r["le_ident"]), clean(r["he_ident"]), r["length_ft"], clean(r["surface"])[:12], r["le_heading_degT"], *pos])
    lines.sort()
    (out / "runways.tsv").write_text("\n".join("\t".join(x) for x in lines) + "\n", encoding="utf-8")
    types = {}
    for f in sorted(pathlib.Path(sys.argv[4]).glob("*.csv")):
        for r in csv.DictReader(open(f, encoding="utf-8-sig")):
            if r["ICAO"]:
                types.setdefault(r["ICAO"], [r["ICAO"], f'{clean(r["Manufacturer"])} {clean(r["Model"])}', r["Engines"], r["EngineTypeCode"], r["SpeciesCode"], r["WakeTurbulenceCode"]])
    (out / "types.tsv").write_text("\n".join("\t".join(types[k]) for k in sorted(types)) + "\n", encoding="utf-8")
    (out / "elevations.tsv").write_text("\n".join(f"{i}\t{e}" for i, e in sorted(ident.values()) if i in known and e) + "\n", encoding="utf-8")
    print(len(lines), "runways,", len(types), "types")
