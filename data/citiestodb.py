import sqlite3

db = sqlite3.connect("allcountries.db")
cur = db.cursor()

cur.execute("""
CREATE TABLE IF NOT EXISTS cities (
    id INTEGER PRIMARY KEY,
    name TEXT,
    name_lc TEXT,
    country TEXT,
    admin1 TEXT,
    lat REAL,
    lon REAL,
    population INTEGER
)
""")

cur.execute("DELETE FROM cities")

with open("allCountries.txt", "r", encoding="utf-8") as f:
    for line in f:
        if line.strip() == "" or line.startswith("#"):
            continue
        cols = line.split("\t")
        name = cols[1]
        lat = float(cols[4])
        lon = float(cols[5])
        country = cols[8]
        admin1 = cols[10] if len(cols) > 10 else ""
        population = int(cols[14]) if len(cols) > 14 and cols[14].isdigit() else 0

        cur.execute("""
            INSERT INTO cities (name, name_lc, country, admin1, lat, lon, population)
            VALUES (?, ?, ?, ?, ?, ?, ?)
        """, (
            name,
            name.lower(),
            country,
            admin1,
            lat, lon,
            population
        ))

db.commit()
db.close()
