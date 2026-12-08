// Kirim notifikasi push FCM ke semua HP milik satu akun, sesuai pilihan notifikasinya.
// Token HP ada di users/{uid}.fcmTokens dan pilihan di users/{uid}.pushPrefs (diisi aplikasi).

// Token yang sudah tidak berlaku dihapus supaya tidak dicoba terus.
const DEAD_TOKEN = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/invalid-argument',
]);

/**
 * kind 'payment' mengikuti pilihan "Status transaksi" (bawaan nyala);
 * jenis lain mengikuti "Interaksi sosial" (bawaan mati, sama dengan aplikasi).
 */
function allowed(prefs, kind) {
  const p = prefs || {};
  return kind === 'payment' ? p.payments !== false : p.social === true;
}

async function pushToUser(admin, uid, { kind, title, body, data = {} }) {
  const ref = admin.firestore().collection('users').doc(uid);
  const doc = await ref.get();
  if (!doc.exists) return { sent: 0, reason: 'akun tidak ditemukan' };
  const u = doc.data();
  if (!allowed(u.pushPrefs, kind)) return { sent: 0, reason: 'dimatikan di pengaturan penerima' };
  const tokens = Array.isArray(u.fcmTokens) ? u.fcmTokens.filter((t) => typeof t === 'string' && t.length > 0) : [];
  if (tokens.length === 0) return { sent: 0, reason: 'penerima belum punya HP terdaftar' };

  // Data FCM harus berupa string.
  const strData = Object.fromEntries(Object.entries({ kind, ...data }).map(([k, v]) => [k, String(v)]));
  const res = await admin.messaging().sendEachForMulticast({
    tokens,
    notification: { title, body },
    data: strData,
    android: { priority: 'high', notification: { channelId: 'account_activity' } },
  });
  const dead = tokens.filter((_, i) => {
    const e = res.responses[i] && res.responses[i].error;
    return e && DEAD_TOKEN.has(e.code);
  });
  if (dead.length > 0) await ref.update({ fcmTokens: admin.firestore.FieldValue.arrayRemove(...dead) });
  return { sent: res.successCount, removed: dead.length };
}

/** Nama yang ditampilkan untuk pelaku: profil publik, lalu dokumen akun. */
async function actorName(admin, uid) {
  const db = admin.firestore();
  const pub = await db.collection('profiles').doc(uid).get();
  if (pub.exists && pub.data().name) return String(pub.data().name);
  const user = await db.collection('users').doc(uid).get();
  if (user.exists && user.data().name) return String(user.data().name);
  return 'Seseorang';
}

/** "2 Tiket masuk, 1 Tiket sendratari Ramayana" dari rincian pesanan. */
function orderSummary(items) {
  return (Array.isArray(items) ? items : []).map((it) => `${it.qty} ${it.name}`).join(', ');
}

module.exports = { pushToUser, actorName, orderSummary, allowed };
