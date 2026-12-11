import csv
import json
import re
import time
import unicodedata
from difflib import get_close_matches
import requests

HEADERS = {"User-Agent": "NgikutAjaBot/1.0 (contact@ngikutaja.app)"}

def normalize(text):
    if not text:
        return ""
    text = str(text).lower().strip()
    text = unicodedata.normalize("NFKD", text)
    text = "".join(c for c in text if not unicodedata.combining(c))
    text = re.sub(r"[^a-z0-9 ]", " ", text)
    return re.sub(r"\s+", " ", text).strip()

def fetch_wikimedia_photo(query):
    """Mencari foto tempat wisata di Wikimedia Commons / Wikipedia API."""
    search_terms = [query, f"{query} Sumatera Utara", f"{query} Medan"]
    for term in search_terms:
        try:
            url = "https://commons.wikimedia.org/w/api.php"
            params = {
                "action": "query",
                "generator": "search",
                "gsrsearch": f"filetype:bitmap {term}",
                "gsrnamespace": 6,
                "gsrlimit": 3,
                "prop": "imageinfo",
                "iiprop": "url|size",
                "iiurlwidth": 800,
                "format": "json"
            }
            res = requests.get(url, params=params, headers=HEADERS, timeout=10).json()
            pages = res.get("query", {}).get("pages", {})
            for page in pages.values():
                info = page.get("imageinfo", [{}])[0]
                thumb = info.get("thumburl") or info.get("url")
                w = info.get("width", 0)
                h = info.get("height", 0)
                # Filter gambar yang layak (bukan ikon kecil/peta/logo)
                if thumb and w >= 500 and h >= 350 and not any(x in thumb.lower() for x in ["map", "logo", "icon", "flag", "locator"]):
                    return thumb
        except Exception:
            pass
    return None

# 1. Load katalog places.json & manual_matches.csv
with open("places.json", "r", encoding="utf-8") as f:
    places = json.load(f)

places_by_id = {p["id"]: p for p in places}
place_index = {normalize(p["name"]): p for p in places if p.get("name")}

manual_map = {}
try:
    with open("manual_matches.csv", "r", encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            if r.get("place_name") and r.get("place_id"):
                manual_map[normalize(r["place_name"])] = r["place_id"].strip()
except FileNotFoundError:
    pass

# 2. Load itinerary_source.csv
with open("itinerary_source.csv", "r", encoding="utf-8-sig") as f:
    rows = list(csv.DictReader(f))

matched_rows = []
unmatched_rows = []
photo_cache = {}
places_updated = False

for row in rows:
    raw_name = row.get("place_name", "").strip()
    key = normalize(raw_name)

    place = None
    if key in manual_map and manual_map[key] in places_by_id:
        place = places_by_id[manual_map[key]]
    elif key in place_index:
        place = place_index[key]
    else:
        candidates = get_close_matches(key, list(place_index.keys()), n=1, cutoff=0.72)
        if candidates:
            place = place_index[candidates[0]]

    # Scrape foto jika tempat belum punya foto
    photo_url = place.get("photo") if place else None
    if not photo_url:
        if key not in photo_cache:
            print(f"Mencari foto untuk: {raw_name}...")
            photo_cache[key] = fetch_wikimedia_photo(raw_name)
            time.sleep(0.3)
        photo_url = photo_cache[key]
        if place and photo_url:
            place["photo"] = photo_url
            places_updated = True

    row["place_id"] = place["id"] if place else ""
    row["photo_url"] = photo_url or ""
    row["match_status"] = "matched" if place else "unmatched"

    if not place:
        unmatched_rows.append(row.copy())
    matched_rows.append(row)

# Simpan update foto ke places.json
if places_updated:
    with open("places.json", "w", encoding="utf-8") as f:
        json.dump(places, f, ensure_ascii=False, indent=2)

# Simpan matched_itinerary.csv
fieldnames = list(matched_rows[0].keys()) if matched_rows else []
with open("matched_itinerary.csv", "w", newline="", encoding="utf-8-sig") as f:
    writer = csv.DictWriter(f, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(matched_rows)

with open("unmatched_places.csv", "w", newline="", encoding="utf-8-sig") as f:
    writer = csv.DictWriter(f, fieldnames=fieldnames)
    writer.writeheader()
    writer.writerows(unmatched_rows)

print(f"Selesai! Total baris: {len(matched_rows)}, Unmatched: {len(unmatched_rows)}")