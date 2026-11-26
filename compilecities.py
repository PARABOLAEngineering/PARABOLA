#!/usr/bin/env python3
import csv
import struct
import sys
from pathlib import Path

INPUT = "location.tsv"
OUTPUT = "location.soa.bin"

if not Path(INPUT).exists():
    print("ERROR: Could not find:", INPUT)
    sys.exit(1)

with open(INPUT, "r", encoding="utf-8") as f:
    # sniff delimiter
    sample = f.read(2048)
    if "\t" in sample:
        delim = "\t"
    else:
        print("ERROR: No tab characters detected — file may not be TSV.")
        sys.exit(1)

    f.seek(0)
    reader = csv.DictReader(f, delimiter=delim)

    # Print header for debugging
    print("Detected headers:", reader.fieldnames)

    # Validate required fields
    required = ["name", "latitude", "longitude", "timezone", "population", "country_code", "admin1_code"]
    for r in required:
        if r not in reader.fieldnames:
            print(f"ERROR: Missing column '{r}' in TSV.")
            sys.exit(1)

    lat = []
    lon = []
    pop = []
    cc = []
    name_offsets = []
    name_lengths = []
    tz_offsets = []
    admin1_offsets = []

    names_blob = bytearray()
    tz_blob = bytearray()
    tz_index_map = {}
    
    admin1_blob = bytearray()
    admin1_index_map = {}

    count_rows = 0

    for row in reader:
        count_rows += 1

        name = row["name"]
        la = float(row["latitude"])
        lo = float(row["longitude"])
        tz = row["timezone"]
        p = int(row["population"]) if row["population"] else 0
        c = row["country_code"]
        if len(c) > 2: c = c[:2]
        if len(c) < 2: c = c.ljust(2)
        
        a1 = row["admin1_code"] if row["admin1_code"] else ""

        # Append numeric columns
        lat.append(la)
        lon.append(lo)
        pop.append(p)
        cc.append(c.encode("ascii", "ignore"))

        # Names
        name_b = name.encode("utf-8")
        name_offsets.append(len(names_blob))
        name_lengths.append(len(name_b))
        names_blob.extend(name_b)

        # Timezone dedupe
        if tz not in tz_index_map:
            tz_index_map[tz] = len(tz_blob)
            tz_blob.extend(tz.encode("utf-8") + b'\0')

        tz_offsets.append(tz_index_map[tz])
        
        # Admin1 dedupe
        if a1 not in admin1_index_map:
            admin1_index_map[a1] = len(admin1_blob)
            admin1_blob.extend(a1.encode("utf-8") + b'\0')
            
        admin1_offsets.append(admin1_index_map[a1])

    print("Rows processed:", count_rows)

# Write output file
count = len(lat)

with open(OUTPUT, "wb") as out:
    out.write(struct.pack("<IIII",
        count,
        len(names_blob),
        len(tz_blob),
        len(admin1_blob) # Use reserved for admin1_len
    ))
    for v in lat:
        out.write(struct.pack("<f", v))
    for v in lon:
        out.write(struct.pack("<f", v))
    for v in pop:
        out.write(struct.pack("<I", v))
    for v in cc:
        out.write(v) # 2 bytes
    for o in name_offsets:
        out.write(struct.pack("<I", o))
    for l in name_lengths:
        out.write(struct.pack("<H", l))
    for t in tz_offsets:
        out.write(struct.pack("<H", t))
    for a in admin1_offsets:
        out.write(struct.pack("<H", a))
        
    out.write(names_blob)
    out.write(tz_blob)
    out.write(admin1_blob)

print(f"Wrote {OUTPUT} successfully.")
