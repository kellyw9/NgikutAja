// POST /api/push  Header: Authorization: Bearer <Firebase ID token pelaku>
// Isi: { "kind": "like", "itineraryId": "..." } | { "kind": "comment", "commentId": "..." }
//      | { "kind": "follow", "targetUid": "..." }
// Backend memeriksa kejadiannya benar ada di Firestore dan dibuat oleh pelaku, lalu mengirim
// push ke penerimanya. Kejadian yang sama dalam 10 menit hanya dikabarkan sekali
// (like lalu batal lalu like lagi tidak membanjiri HP penerima).
const { pushToUser, actorName } = require('../lib/push');

const DEDUPE_MS = 10 * 60 * 1000;
const okId = (v) => typeof v === 'string' && /^[A-Za-z0-9_.~-]{1,128}$/.test(v);

function createPushHandler({ firebase, now = () => Date.now() }) {
  return async function handler(req, res) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
    if (req.method === 'OPTIONS') return res.status(204).end();
    if (req.method !== 'POST') return res.status(405).json({ error: 'Gunakan POST.' });

    const admin = firebase();
    let uid;
    try {
      uid = (await admin.auth().verifyIdToken(String(req.headers.authorization || '').replace(/^Bearer\s+/i, ''))).uid;
    } catch (_) {
      return res.status(401).json({ error: 'Login tidak valid.' });
    }
    const db = admin.firestore();
    const b = req.body || {};

    // Cari penerima dan isi pesan sesuai jenis kejadian, setelah memastikan kejadiannya ada.
    let target;
    let key;
    let message;
    const name = () => actorName(admin, uid);

    if (b.kind === 'like' && okId(b.itineraryId)) {
      const like = await db.collection('users').doc(uid).collection('likes').doc(b.itineraryId).get();
      if (!like.exists) return res.status(404).json({ error: 'Like tidak ditemukan.' });
      const it = await db.collection('itineraries').doc(b.itineraryId).get();
      if (!it.exists) return res.status(200).json({ sent: 0, reason: 'itinerary contoh, tanpa pemilik' });
      target = it.data().creatorId;
      key = b.itineraryId;
      message = { kind: 'like', title: 'Suka baru', body: `${await name()} menyukai "${it.data().title}".`, data: { itineraryId: b.itineraryId } };
    } else if (b.kind === 'comment' && okId(b.commentId)) {
      const c = await db.collection('comments').doc(b.commentId).get();
      if (!c.exists || c.data().uid !== uid) return res.status(404).json({ error: 'Komentar tidak ditemukan.' });
      const it = await db.collection('itineraries').doc(String(c.data().itineraryId)).get();
      if (!it.exists) return res.status(200).json({ sent: 0, reason: 'itinerary contoh, tanpa pemilik' });
      target = it.data().creatorId;
      key = b.commentId;
      const text = String(c.data().text || '');
      message = {
        kind: 'comment',
        title: 'Komentar baru',
        body: `${await name()} berkomentar di "${it.data().title}": "${text.length > 80 ? `${text.slice(0, 77)}...` : text}"`,
        data: { itineraryId: String(c.data().itineraryId) },
      };
    } else if (b.kind === 'follow' && okId(b.targetUid)) {
      const f = await db.collection('users').doc(b.targetUid).collection('followers').doc(uid).get();
      if (!f.exists) return res.status(404).json({ error: 'Follow tidak ditemukan.' });
      target = b.targetUid;
      key = b.targetUid;
      message = { kind: 'follow', title: 'Pengikut baru', body: `${await name()} mulai mengikutimu.`, data: { followerUid: uid } };
    } else {
      return res.status(400).json({ error: 'Jenis kejadian tidak dikenal.' });
    }

    if (!target || target === uid) return res.status(200).json({ sent: 0, reason: 'penerima adalah pelaku sendiri' });

    const mark = db.collection('pushes').doc(`${b.kind}_${uid}_${key}`);
    const prev = await mark.get();
    const at = prev.exists ? Number(prev.data().at) : 0;
    if (at && now() - at < DEDUPE_MS) return res.status(200).json({ sent: 0, reason: 'sudah dikabarkan' });
    await mark.set({ at: now(), target });

    const out = await pushToUser(admin, target, message);
    return res.status(200).json(out);
  };
}

module.exports = (req, res) => createPushHandler({ firebase: require('../lib/admin').firebase })(req, res);
module.exports.createPushHandler = createPushHandler;
