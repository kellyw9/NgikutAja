const { initializeApp, cert } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const fs = require("fs");
const csv = require("csv-parser");

const serviceAccount = require("./serviceAccountKey.json");

initializeApp({ credential: cert(serviceAccount) });

const db = getFirestore();
const only = process.argv.slice(2);

// Katalog tempat dipakai untuk mengisi lat/lng, placeId, dan kategori stop.
// Tanpa ini check-in GPS di Travel Mode tidak punya titik untuk dicocokkan.
const places = {};
for (const p of JSON.parse(fs.readFileSync("places.json", "utf-8"))) {
  places[p.id] = p;
}

// Kategori di app: makan, budaya, alam, sosial, lainnya.
const CATS = new Set(["makan", "budaya", "alam", "sosial", "lainnya"]);

const toTime = (value) => (value || "08:00").replace(":", ".");

const rows = [];

fs.createReadStream("matched_itinerary.csv")
  .pipe(csv({
    mapHeaders: ({ header }) => header.replace(/^\uFEFF/, "").trim(),
  }))
  .on("data", (row) => rows.push(row))
  .on("end", async () => {
    try {
      const itineraries = {};
      let withPoint = 0;
      let withoutPoint = 0;

      for (const row of rows) {
        if (!row.template_id || !row.place_name) {
          throw new Error("Ada baris CSV yang tidak valid.");
        }

        const id = row.template_id;
        if (only.length && !only.includes(id)) continue;

        if (!itineraries[id]) {
          itineraries[id] = {
            title: row.title,
            city: row.city || row.region,
            region: row.region,
            days: Number(row.duration_days),
            cover: null,
            plan: [],
          };
        }

        const dayIndex = Number(row.day) - 1;
        while (itineraries[id].plan.length <= dayIndex) {
          itineraries[id].plan.push({ stops: [] });
        }

        const place = row.place_id ? places[row.place_id] : null;
        if (place) withPoint++;
        else withoutPoint++;

        const stopPhoto = row.photo_url || (place ? place.photo : null) || null;

        // Pakai foto stop pertama yang valid sebagai cover itinerary
        if (!itineraries[id].cover && stopPhoto) {
          itineraries[id].cover = stopPhoto;
        }

        itineraries[id].plan[dayIndex].stops.push({
          start: toTime(row.start_time),
          end: toTime(row.end_time),
          name: row.place_name,
          cat: place && CATS.has(place.cat) ? place.cat : "lainnya",
          cost: 0,
          photo: stopPhoto,
          note: null,
          desc: row.activity || "",
          address: row.city || row.region || null,
          lat: place ? place.lat : null,
          lng: place ? place.lng : null,
          placeId: place ? place.id : null,
        });
      }

      const ids = Object.keys(itineraries);
      if (!ids.length) throw new Error("Tidak ada template yang cocok dengan filter.");

      const batch = db.batch();

      for (const id of ids) {
        const item = itineraries[id];
        const ref = db.collection("itineraries").doc(id);
        const existing = await ref.get();

        const content = {
          title: item.title,
          city: item.city,
          region: item.region,
          days: item.days,
          cover: item.cover || null,
          desc: `Itinerary perjalanan ${item.title}`,
          plan: item.plan,
        };

        if (existing.exists) {
          // Template lama: perbarui isinya saja, jangan reset likes, adopted, atau tanggal publish.
          batch.update(ref, content);
        } else {
          batch.set(ref, {
            creatorId: "system",
            creatorName: "NgikutAja",
            creatorHandle: "ngikutaja",
            cover: item.cover || null,
            video: null,
            music: null,
            adopted: 0,
            likes: 0,
            tags: [],
            dayTitles: [],
            lodging: 0,
            publishedAt: FieldValue.serverTimestamp(),
            ...content,
          });
        }
      }

      await batch.commit();

      console.log(`Berhasil mengimpor ${ids.length} itinerary: ${ids.join(", ")}`);
      console.log(`Stop dengan titik GPS: ${withPoint}, tanpa titik: ${withoutPoint}`);
      process.exit(0);
    } catch (error) {
      console.error("Gagal mengimpor:", error);
      process.exit(1);
    }
  });