import pandas as pd

path = "cities15000.txt"
df = pd.read_csv(path, sep="\t", header=None, dtype=str)

# Assign correct geonames columns (19 columns)
cols = [
    "geonameid","name","asciiname","alternatenames",
    "latitude","longitude","feature_class","feature_code",
    "country_code","cc2",
    "admin1_code","admin2_code","admin3_code","admin4_code",
    "population","elevation","dem","timezone","modification_date"
]
df.columns = cols

# Save TSV preserving all fields
tsv_path = "cities15000_full.tsv"
df.to_csv(tsv_path, sep="\t", index=False)

tsv_path

