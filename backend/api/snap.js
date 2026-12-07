// POST /api/snap  { "orderId": "<id dokumen purchases>" }
// Header: Authorization: Bearer <Firebase ID token pembeli>
// Balasan: { "token": "...", "redirect_url": "https://app.sandbox.midtrans.com/snap/v4/redirection/..." }
const { snapUrl, authHeader, snapRequest } = require('../lib/midtrans');

function cors(res) {
  // Aplikasi HP tidak butuh CORS; ini untuk versi web NgikutAja.
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
}

function createSnapHandler({ firebase, fetchFn = fetch, env = process.env }) {
  return async function handler(req, res) {
    cors(res);
    if (req.method === 'OPTIONS') return res.status(204).end();
    if (req.method !== 'POST') return res.status(405).json({ error: 'Gunakan POST.' });

    const serverKey = env.MIDTRANS_SERVER_KEY;
    if (!serverKey) return res.status(500).json({ error: 'MIDTRANS_SERVER_KEY belum diisi.' });

    const admin = firebase();
    const idToken = String(req.headers.authorization || '').replace(/^Bearer\s+/i, '');
    let uid;
    try {
      uid = (await admin.auth().verifyIdToken(idToken)).uid;
    } catch (_) {
      return res.status(401).json({ error: 'Login tidak valid. Masuk ulang lalu coba lagi.' });
    }

    const orderId = req.body && req.body.orderId;
    if (typeof orderId !== 'string' || !/^[A-Za-z0-9_.~-]{1,50}$/.test(orderId)) {
      return res.status(400).json({ error: 'orderId tidak valid.' });
    }

    const ref = admin.firestore().collection('purchases').doc(orderId);
    const doc = await ref.get();
    if (!doc.exists) return res.status(404).json({ error: 'Pesanan tidak ditemukan.' });
    const p = doc.data();
    if (p.buyerId !== uid) return res.status(403).json({ error: 'Pesanan ini milik akun lain.' });
    if (p.gateway !== 'midtrans') return res.status(409).json({ error: 'Pesanan ini bukan pembayaran Midtrans.' });
    if (p.status !== 'pending') return res.status(409).json({ error: 'Pesanan sudah selesai diproses.' });
    // Order ID Midtrans hanya boleh dipakai sekali: kalau Snap sudah dibuat, kembalikan yang lama.
    if (p.snapToken && p.payUrl) return res.status(200).json({ token: p.snapToken, redirect_url: p.payUrl });

    let body;
    try {
      body = snapRequest(orderId, p);
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }

    const r = await fetchFn(snapUrl(), {
      method: 'POST',
      headers: { Accept: 'application/json', 'Content-Type': 'application/json', Authorization: authHeader(serverKey) },
      body: JSON.stringify(body),
    });
    const out = await r.json().catch(() => ({}));
    if (!r.ok || !out.token) {
      console.error('Snap gagal', r.status, out);
      const msg = Array.isArray(out.error_messages) ? out.error_messages.join(' ') : 'Midtrans menolak permintaan.';
      return res.status(502).json({ error: msg });
    }
    await ref.update({ snapToken: out.token, payUrl: out.redirect_url });
    return res.status(200).json({ token: out.token, redirect_url: out.redirect_url });
  };
}

module.exports = (req, res) => createSnapHandler({ firebase: require('../lib/admin').firebase })(req, res);
module.exports.createSnapHandler = createSnapHandler;
