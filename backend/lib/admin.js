// Firebase Admin SDK: membaca token login pengguna dan mengubah status pesanan.
// Admin SDK tidak terikat firestore.rules, jadi hanya backend ini yang bisa menandai pesanan Midtrans berhasil.
const admin = require('firebase-admin');

function firebase() {
  if (!admin.apps.length) {
    const raw = process.env.FIREBASE_SERVICE_ACCOUNT;
    if (!raw) throw new Error('FIREBASE_SERVICE_ACCOUNT belum diisi di environment variables.');
    admin.initializeApp({ credential: admin.credential.cert(JSON.parse(raw)) });
  }
  return admin;
}

module.exports = { firebase };
