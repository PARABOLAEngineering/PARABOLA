import pandas as pd

# The Geonames cities500.txt has tab-separated fields with many columns.
# Load with no header, then assign standard geonames schema.
path = "allcountries.txt"
df = pd.read_csv(path, sep="\t", header=None, dtype=str)

# Geonames cities500 fields (19 columns)
cols = [
    "geonameid","name","asciiname","alternatenames",
    "latitude","longitude","feature_class","feature_code",
    "country_code","cc2","admin1_code","admin2_code","admin3_code","admin4_code",
    "population","elevation","dem","timezone","modification_date"
]
df.columns = cols

# Keep needed fields for PARABOLA location DB
out = df[["name","admin1_code","country_code","latitude","longitude","population"]]

# Write TSV
tsv_path = "allcountries.tsv"
out.to_csv(tsv_path, sep="\t", index=False)

tsv_path
