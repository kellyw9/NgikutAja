// POST /api/upload-sign  Header: Authorization: Bearer <Firebase ID token>
// Balasan: { cloudName, apiKey, timestamp, folder, signature }
// Aplikasi lalu mengunggah foto langsung ke Cloudinary dengan tanda tangan ini. API Secret
// Cloudinary hanya ada di backend; tanpa tanda tangan, unggahan ke akun Cloudinary ditolak.
// Tanda tangan berlaku sekitar 1 jam (aturan Cloudinary) dan hanya untuk folder akun itu.
const crypto = require('node:crypto');

/** Tanda tangan Cloudinary: parameter diurutkan, digabung dengan &, ditambah API Secret, lalu SHA-1. */
function cloudinarySignature(params, secret) {
  const text = Object.keys(params)
    .sort()
    .map((k) => `${k}=${params[k]}`)
    .join('&');
  return crypto.createHash('sha1').update(text + secret).digest('hex');
}

function createUploadSignHandler({ firebase, env = process.env, now = () => Date.now() }) {
  return async function handler(req, res) {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
    if (req.method === 'OPTIONS') return res.status(204).end();
    if (req.method !== 'POST') return res.status(405).json({ error: 'Gunakan POST.' });

    const { CLOUDINARY_CLOUD_NAME: cloudName, CLOUDINARY_API_KEY: apiKey, CLOUDINARY_API_SECRET: secret } = env;
    // 501: aplikasi berhenti mencoba dan memakai penyimpanan foto lama (di dalam dokumen Firestore).
    if (!cloudName || !apiKey || !secret) return res.status(501).json({ error: 'Cloudinary belum diatur di backend.' });

    let uid;
    try {
      uid = (await firebase().auth().verifyIdToken(String(req.headers.authorization || '').replace(/^Bearer\s+/i, ''))).uid;
    } catch (_) {
      return res.status(401).json({ error: 'Login tidak valid.' });
    }

    const timestamp = Math.floor(now() / 1000);
    const folder = `ngikutaja/${uid}`;
    const signature = cloudinarySignature({ folder, timestamp }, secret);
    return res.status(200).json({ cloudName, apiKey, timestamp, folder, signature });
  };
}

module.exports = (req, res) => createUploadSignHandler({ firebase: require('../lib/admin').firebase })(req, res);
module.exports.createUploadSignHandler = createUploadSignHandler;
module.exports.cloudinarySignature = cloudinarySignature;
