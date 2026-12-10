
import csv
import json
import re
import unicodedata
from difflib import get_close_matches

def normalize(text):
    if not text:
        return ""

    text = str(text).lower().strip()
    text = unicodedata.normalize("NFKD", text)
    text = "".join(c for c in text if not unicodedata.combining(c))
    text = re.sub(r"[^a-z0-9 ]", " ", text)
    text = re.sub(r"\s+", " ", text)

    return text.strip()


# Baca katalog tempat
with open("places.json", "r", encoding="utf-8") as file:
    places = json.load(file)

# Buat indeks nama tempat
place_index = {}

for place in places:
    key = normalize(place.get("name", ""))

    if key:
        place_index[key] = place


# Baca data itinerary
with open("itinerary_source.csv", "r", encoding="utf-8-sig") as file:
    reader = csv.DictReader(file)
    rows = list(reader)

matched_rows = []
unmatched_rows = []

for row in rows:
    place_name = row.get("place_name", "").strip()
    key = normalize(place_name)

    place = place_index.get(key)

    if place:
        row["place_id"] = place["id"]
        row["match_status"] = "matched"
        row["suggested_place"] = place["name"]
    else:
        row["place_id"] = ""
        row["match_status"] = "unmatched"

        candidates = get_close_matches(
            key,
            list(place_index.keys()),
            n=1,
            cutoff=0.65
        )

        if candidates:
            suggestion = place_index[candidates[0]]
            row["suggested_place"] = suggestion["name"]
        else:
            row["suggested_place"] = ""

        unmatched_rows.append(row.copy())

    matched_rows.append(row)


# Simpan hasil pencocokan
fieldnames = list(matched_rows[0].keys()) if matched_rows else []

with open("itinerary_matched.csv", "w", newline="", encoding="utf-8-sig") as file:
    writer = csv.DictWriter(file, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(matched_rows)


# Simpan tempat yang belum cocok
with open("unmatched_places.csv", "w", newline="", encoding="utf-8-sig") as file:
    writer = csv.DictWriter(file, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(unmatched_rows)


# Tampilkan ringkasan
total = len(matched_rows)
matched = total - len(unmatched_rows)

print("=== HASIL PENCOCOKAN ITINERARY ===")
print(f"Total tempat       : {total}")
print(f"Berhasil cocok     : {matched}")
print(f"Belum cocok        : {len(unmatched_rows)}")

print("\nFile berhasil dibuat:")
print("- itinerary_matched.csv")
print("- unmatched_places.csv")
