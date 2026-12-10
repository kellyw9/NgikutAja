
import csv
import json
import re
import unicodedata
from collections import Counter
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent

PLACES_FILE = BASE_DIR / "places.json"
ITINERARY_FILE = BASE_DIR / "itinerary_source.csv"
MANUAL_FILE = BASE_DIR / "manual_matches.csv"

OUTPUT_FILE = BASE_DIR / "matched_itinerary.csv"
UNMATCHED_FILE = BASE_DIR / "unmatched_places.csv"


def normalize(text):
    text = unicodedata.normalize("NFKD", str(text or ""))
    text = "".join(c for c in text if not unicodedata.combining(c))
    text = text.lower()
    text = re.sub(r"[^a-z0-9]+", " ", text)
    return " ".join(text.split())


# 1. Baca katalog tempat
with open(PLACES_FILE, encoding="utf-8") as f:
    places = json.load(f)

place_ids = {p["id"] for p in places}

# Buat indeks berdasarkan nama
name_index = {}

for place in places:
    key = normalize(place["name"])
    if key:
        name_index.setdefault(key, []).append(place["id"])


# 2. Baca pencocokan manual
manual_matches = {}

with open(MANUAL_FILE, encoding="utf-8-sig", newline="") as f:
    reader = csv.DictReader(f)

    for row in reader:
        name = normalize(row["place_name"])
        place_id = row["place_id"].strip()

        if not name or not place_id:
            continue

        if place_id not in place_ids:
            raise ValueError(
                f"ID {place_id} untuk {row['place_name']} "
                "tidak ditemukan di places.json"
            )

        manual_matches[name] = place_id


# 3. Baca itinerary dan lakukan pencocokan
with open(ITINERARY_FILE, encoding="utf-8-sig", newline="") as f:
    reader = csv.DictReader(f)
    rows = list(reader)
    original_fields = reader.fieldnames

if not original_fields or "place_name" not in original_fields:
    raise ValueError("Kolom place_name tidak ditemukan di itinerary_source.csv")

matched_rows = []
unmatched_rows = []

methods = Counter()

for row in rows:
    place_name = row["place_name"]
    key = normalize(place_name)

    place_id = ""
    method = ""

    # Prioritas pertama: pencocokan manual
    if key in manual_matches:
        place_id = manual_matches[key]
        method = "manual"

    # Prioritas kedua: nama persis sama
    elif key in name_index:
        candidates = list(set(name_index[key]))

        if len(candidates) == 1:
            place_id = candidates[0]
            method = "exact"
        else:
            method = "ambiguous"

    # Tambahkan hasil ke baris itinerary
    result = row.copy()
    result["place_id"] = place_id
    result["match_method"] = method

    matched_rows.append(result)

    if place_id:
        methods[method] += 1
    else:
        unmatched_rows.append(result)


# 4. Simpan hasil pencocokan
output_fields = original_fields + ["place_id", "match_method"]

with open(OUTPUT_FILE, "w", encoding="utf-8-sig", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=output_fields)
    writer.writeheader()
    writer.writerows(matched_rows)


# 5. Simpan tempat yang belum cocok
with open(UNMATCHED_FILE, "w", encoding="utf-8-sig", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=output_fields)
    writer.writeheader()
    writer.writerows(unmatched_rows)


# 6. Tampilkan laporan
print("\n=== HASIL PENCOCOKAN ITINERARY ===")
print(f"Total stop itinerary : {len(rows)}")
print(f"Cocok manual         : {methods['manual']}")
print(f"Cocok otomatis       : {methods['exact']}")
print(f"Belum cocok          : {len(unmatched_rows)}")
print(f"Total berhasil       : {len(rows) - len(unmatched_rows)}")

ambiguous_count = sum(
    1 for row in unmatched_rows
    if row["match_method"] == "ambiguous"
)

print(f"Kandidat ambigu      : {ambiguous_count}")

print("\nFile berhasil dibuat:")
print(f"- {OUTPUT_FILE.name}")
print(f"- {UNMATCHED_FILE.name}")
