
import csv
import json
import re
import unicodedata
from difflib import SequenceMatcher
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent

with open(BASE_DIR / "places.json", encoding="utf-8") as f:
    places = json.load(f)

with open(
    BASE_DIR / "unmatched_places.csv",
    encoding="utf-8-sig",
    newline=""
) as f:
    rows = list(csv.DictReader(f))


def normalize(text):
    text = unicodedata.normalize("NFKD", str(text or ""))
    text = "".join(
        c for c in text if not unicodedata.combining(c)
    )
    text = text.lower()
    text = re.sub(r"[^a-z0-9]+", " ", text)
    return " ".join(text.split())


def similarity(a, b):
    a = normalize(a)
    b = normalize(b)

    if not a or not b:
        return 0

    ratio = SequenceMatcher(None, a, b).ratio()

    words_a = set(a.split())
    words_b = set(b.split())

    overlap = len(words_a & words_b) / max(
        len(words_a), len(words_b)
    )

    return max(ratio, overlap)


unique_names = list(dict.fromkeys(
    row["place_name"] for row in rows
))

for query in unique_names:
    print("\n" + "=" * 65)
    print("NAMA ITINERARY:", query)

    candidates = []

    for place in places:
        score = similarity(query, place["name"])

        if score >= 0.25:
            candidates.append((score, place))

    candidates.sort(key=lambda x: x[0], reverse=True)

    if not candidates:
        print("Tidak ada kandidat yang cukup mirip.")
        continue

    for score, place in candidates[:5]:
        print(
            f"\nSkor       : {score:.0%}"
            f"\nNama       : {place['name']}"
            f"\nID         : {place['id']}"
            f"\nKategori   : {place['cat']}"
            f"\nKoordinat  : {place['lat']}, {place['lng']}"
            f"\nAlamat     : {place['address']}"
        )
