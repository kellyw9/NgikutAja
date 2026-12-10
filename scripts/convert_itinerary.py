
import csv
import json
from collections import defaultdict

itineraries = {}

with open(
    "itinerary_source.csv",
    "r",
    encoding="utf-8-sig"
) as file:

    reader = csv.DictReader(file)

    for row in reader:
        template_id = row["template_id"]

        if template_id not in itineraries:
            itineraries[template_id] = {
                "id": template_id,
                "title": row["title"],
                "region": row["region"],
                "durationDays": int(row["duration_days"]),
                "days": defaultdict(list)
            }

        day_number = int(row["day"])

        stop = {
            "sequence": int(row["sequence"]),
            "placeName": row["place_name"],
            "city": row["city"],
            "start": row["start_time"],
            "end": row["end_time"],
            "activity": row["activity"],
            "sourceUrl": row["source_url"]
        }

        itineraries[template_id]["days"][day_number].append(stop)

output = []

for itinerary in itineraries.values():
    days = []

    for day_number, stops in sorted(
        itinerary["days"].items()
    ):
        stops.sort(key=lambda x: x["sequence"])

        days.append({
            "day": day_number,
            "stops": stops
        })

    itinerary["days"] = days
    output.append(itinerary)

with open(
    "itineraries.json",
    "w",
    encoding="utf-8"
) as file:
    json.dump(
        output,
        file,
        ensure_ascii=False,
        indent=2
    )

print(f"Berhasil membuat {len(output)} itinerary.")
print("File tersimpan: itineraries.json")
