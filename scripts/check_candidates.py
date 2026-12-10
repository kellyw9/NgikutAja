
import json
import unicodedata
import re

with open("places.json", encoding="utf-8") as f:
    places = json.load(f)

def normalize(text):
    text = unicodedata.normalize("NFKD", text.lower())
    text = "".join(
        c for c in text
        if not unicodedata.combining(c)
    )
    return re.sub(r"[^a-z0-9]", "", text)

keywords = [
    "istana maimun",
    "masjid raya",
    "soto kesawan",
    "taman selfie",
    "taman merdeka",
    "pasar buah",
    "bukit gundaling",
    "taman alam lumbini",
    "gunung sibayak",
    "sipiso",
    "parapat",
    "tomok",
    "sidabutar",
    "ambarita",
    "batu hoda",
    "menara tele",
    "air terjun efrata",
    "silalahi center",
    "pantai lumban bulbul",
    "bukit lawang",
    "tangkahan",
    "bawomataluo",
    "pantai sorake",
    "pantai lagundri",
    "pantai pandan",
    "pulau mursala",
    "batang gadis",
    "danau siais"
]

for keyword in keywords:
    print("\nPENCARIAN:", keyword)

    key = normalize(keyword)

    found = [
        p for p in places
        if len(normalize(p["name"])) >= 5
        and (
            key in normalize(p["name"])
            or normalize(p["name"]) in key
        )
    ]

    if not found:
        print("Tidak ditemukan")
        continue

    for p in found:
        print(
            p["name"],
            "|", p["city"],
            "|", p["id"],
            "|", p["lat"],
            "|", p["lng"]
        )
