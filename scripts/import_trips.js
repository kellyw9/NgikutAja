
const { initializeApp, cert } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const fs = require("fs");
const csv = require("csv-parser");

const serviceAccount = require("./serviceAccountKey.json");

initializeApp({
  credential: cert(serviceAccount),
});

const db = getFirestore();
const rows = [];

fs.createReadStream("matched_itinerary.csv")
  .pipe(csv({
    mapHeaders: ({ header }) => header.replace(/^\uFEFF/, "").trim()
    }))
  .on("data", row => {
    if (!row.template_id || !row.place_name) {
        console.error("Baris CSV tidak valid:", row);
        process.exit(1);
    }

    rows.push(row);
    })
  .on("end", async () => {
    try {
      const trips = {};

      for (const row of rows) {
        const id = row.template_id;

        if (!trips[id]) {
          trips[id] = {
            title: row.title,
            description: `Itinerary perjalanan ${row.title}`,
            destination: row.region,
            durationDays: Number(row.duration_days),
            days: {},
          };
        }

        const dayId = `day_${row.day}`;

        if (!trips[id].days[dayId]) {
          trips[id].days[dayId] = [];
        }

        trips[id].days[dayId].push({
          tripId: id,
          dayId,
          placeName: row.place_name,
          description: row.activity || "",
          category: null,
          startTime: row.start_time || null,
          durationMinutes: null,
          cost: null,
          note: row.source_url || null,
          location: null,
          order: Number(row.sequence),
        });
      }

      for (const [id, trip] of Object.entries(trips)) {
        const tripRef = db.collection("public_trips").doc(id);

        await tripRef.set({
          title: trip.title,
          description: trip.description,
          destination: trip.destination,
          durationDays: trip.durationDays,
          ownerId: "public",
          creatorId: "system",
          tripStatus: "template",
          memberIds: [],
          updatedAt: FieldValue.serverTimestamp(),
        });

        for (const [dayId, stops] of Object.entries(trip.days)) {
          const dayRef = tripRef.collection("days").doc(dayId);

          await dayRef.set({
            tripId: id,
            dayNumber: Number(dayId.replace("day_", "")),
          });

          for (const stop of stops) {
            await dayRef
              .collection("stops")
              .doc(`stop_${stop.order}`)
              .set(stop);
          }
        }

        console.log(`Berhasil: ${id} - ${trip.title}`);
      }

      console.log(`Selesai. Total ${Object.keys(trips).length} itinerary.`);
      process.exit(0);
    } catch (error) {
      console.error("Gagal mengimpor:", error);
      process.exit(1);
    }
  });
