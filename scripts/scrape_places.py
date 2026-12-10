
import requests
import json
import os

# Endpoint Overpass yang kamu gunakan sebelumnya.
# Sebaiknya gunakan API key milikmu sendiri.
URL = "https://overpass.nextgis.com/my-BshnZtnm7k36ViJMbWNzwSMxXVULwoGt/api/interpreter"

# Cari batas administrasi Provinsi Sumatera Utara.
query = """
[out:json][timeout:180];

area["name"="Sumatera Utara"]
    ["boundary"="administrative"]
    ["admin_level"="4"]->.north_sumatra;

(
    nwr["tourism"~"attraction|museum|viewpoint|artwork"](area.north_sumatra);

    nwr["historic"](area.north_sumatra);

    nwr["amenity"~"restaurant|cafe"](area.north_sumatra);

    nwr["leisure"~"park|nature_reserve"](area.north_sumatra);

    nwr["natural"~"waterfall|beach|hot_spring"](area.north_sumatra);

    nwr["place"~"island|village"](area.north_sumatra);
);

out center tags;
"""

print("Mengambil data seluruh Sumatera Utara...")

try:
    response = requests.post(
        URL,
        data={"data": query},
        headers={"User-Agent": "NgikutAja/1.0"},
        timeout=240
    )

    print("Status HTTP:", response.status_code)
    print("Content-Type:", response.headers.get("Content-Type"))

    response.raise_for_status()

    data = response.json()
    results = data.get("elements", [])

except requests.exceptions.RequestException as e:
    print("Kesalahan koneksi/API:", e)
    raise SystemExit(1)

except ValueError as e:
    print("Respons server bukan JSON:", e)
    raise SystemExit(1)

print("Jumlah data dari OpenStreetMap:", len(results))

# Baca data lama agar tidak kehilangan 696 tempat Medan.
if os.path.exists("places.json"):
    with open("places.json", "r", encoding="utf-8") as file:
        old_places = json.load(file)
else:
    old_places = []

# Gunakan ID OSM sebagai kunci agar tidak duplikat.
places_dict = {
    place["id"]: place
    for place in old_places
}

new_count = 0

for item in results:
    tags = item.get("tags", {})
    name = tags.get("name")

    if not name:
        continue

    lat = item.get("lat")
    lon = item.get("lon")

    if lat is None:
        center = item.get("center", {})
        lat = center.get("lat")
        lon = center.get("lon")

    if lat is None or lon is None:
        continue

    amenity = tags.get("amenity")
    tourism = tags.get("tourism")
    historic = tags.get("historic")
    leisure = tags.get("leisure")

    if amenity in ["restaurant", "cafe"]:
        category = "makan"
    elif leisure in ["park", "nature_reserve"]:
        category = "alam"
    elif tourism or historic:
        category = "budaya"
    else:
        category = "lainnya"

    # Ambil informasi wilayah dari tag alamat OSM.
    city = (
        tags.get("addr:city")
        or tags.get("addr:town")
        or tags.get("addr:municipality")
        or tags.get("addr:district")
        or tags.get("addr:county")
        or "Sumatera Utara"
    )

    address_parts = [
        tags.get("addr:street"),
        tags.get("addr:suburb"),
        city
    ]

    address = ", ".join(
        part for part in address_parts if part
    )

    place_id = f"osm_{item['type']}_{item['id']}"

    place = {
        "id": place_id,
        "name": name,
        "city": city,
        "cat": category,
        "entryPrice": None,
        "desc": "",
        "photo": None,
        "address": address or "Sumatera Utara",
        "lat": lat,
        "lng": lon
    }

    if place_id not in places_dict:
        new_count += 1

    places_dict[place_id] = place

# Simpan gabungan data lama dan data baru.
places = list(places_dict.values())

with open("places.json", "w", encoding="utf-8") as file:
    json.dump(places, file, ensure_ascii=False, indent=2)

print("\nSelesai!")
print("Data lama:", len(old_places))
print("Data baru:", new_count)
print("Total tempat:", len(places))
print("Data tersimpan di places.json")
