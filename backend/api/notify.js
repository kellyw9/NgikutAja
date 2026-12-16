// POST /api/notify: Payment Notification URL di dashboard Midtrans.
// Status diambil ulang dari API status Midtrans memakai Server Key, jadi notifikasi palsu
// tidak bisa menandai pesanan berhasil (cara yang sama dengan library resmi Midtrans).
// signature_key tetap dicek dan dicatat di log kalau tidak cocok.
const { apiBase, authHeader, appStatus, methodName, signatureMatches } = require('../lib/midtrans');
const { pushToUser, orderSummary, recordActivity } = require('../lib/push');

function createNotifyHandler({ firebase, fetchFn = fetch, env = process.env, now = () => new Date() }) {
  return async function handler(req, res) {
    if (req.method !== 'POST') return res.status(405).json({ error: 'Gunakan POST.' });
    const serverKey = env.MIDTRANS_SERVER_KEY;
    if (!serverKey) return res.status(500).json({ error: 'MIDTRANS_SERVER_KEY belum diisi.' });

    const body = req.body || {};
    const orderId = body.order_id;
    if (typeof orderId !== 'string' || orderId.length === 0) return res.status(400).json({ error: 'order_id kosong.' });

    if (body.signature_key && !signatureMatches(body, env.MIDTRANS_SIGNATURE_KEY) && !signatureMatches(body, serverKey)) {
      console.warn(`signature_key ${orderId} tidak cocok dengan MIDTRANS_SIGNATURE_KEY maupun Server Key; status tetap dicek ke API Midtrans.`);
    }

    const r = await fetchFn(`${apiBase()}/v2/${encodeURIComponent(orderId)}/status`, {
      headers: { Accept: 'application/json', Authorization: authHeader(serverKey) },
    });
    const s = await r.json().catch(() => ({}));
    // Notifikasi uji dari dashboard memakai order_id yang tidak ada: balas 200 supaya tidak dikirim ulang.
    if (String(s.status_code) === '404') {
      return res.status(200).json({ ok: true, ignored: 'transaksi tidak ditemukan di Midtrans' });
    }
    // API status gagal (kunci salah, Midtrans sibuk): balas error supaya Midtrans mengirim ulang nanti.
    if (!r.ok || !s.transaction_status) {
      console.error('Cek status gagal', orderId, r.status, s);
      return res.status(502).json({ error: 'Status transaksi belum bisa dicek.' });
    }

    const admin = firebase();
    const ref = admin.firestore().collection('purchases').doc(orderId);
    const doc = await ref.get();
    if (!doc.exists) return res.status(200).json({ ok: true, ignored: 'pesanan tidak ada di Firestore' });

    const update = { midtransStatus: s.transaction_status, paymentType: s.payment_type || null };
    const status = appStatus(s);
    // Hanya pesanan yang masih pending yang berubah, jadi notifikasi berulang aman.
    if (status && doc.data().status === 'pending') {
      update.status = status;
      update.method = methodName(s);
      if (status === 'berhasil') update.paidAt = now();
    }
    // Itinerary berbayar: akses dibuka sebelum status pesanan berubah, jadi saat aplikasi melihat
    // "berhasil", jadwal lengkapnya sudah bisa dibaca.
    const p0 = doc.data();
    if (update.status === 'berhasil' && p0.kind === 'itinerary' && typeof p0.itineraryId === 'string') {
      await admin
        .firestore()
        .collection('users')
        .doc(p0.buyerId)
        .collection('unlocked')
        .doc(p0.itineraryId)
        .set({ orderId, amount: Number(p0.amount) || 0, at: now() });
    }
    await ref.update(update);

    // Kabari pembeli lewat push. Gagal mengirim tidak boleh membuat Midtrans mengirim ulang notifikasi.
    if (update.status) {
      const p = doc.data();
      const itinerary = p.kind === 'itinerary';
      const what = itinerary ? `Itinerary "${p.placeName || 'tanpa judul'}"` : `${orderSummary(p.items)} di ${p.placeName || 'tempat wisata'}`;
      const text =
        update.status !== 'berhasil'
          ? `${what}. Tidak ada saldo yang ditarik.`
          : itinerary
            ? `${what} sudah terbuka. Semua hari bisa dilihat dan diadopsi.`
            : `${what}. Kode pesanan ${p.trxId || orderId}.`;
      try {
        await recordActivity(admin, p.buyerId, `payment_${orderId}`, {
          kind: 'payment',
          orderId,
          status: update.status,
          text,
        });
      } catch (e) {
        console.error('Aktivitas pembayaran tidak tersimpan', orderId, e.message);
      }
      try {
        await pushToUser(admin, p.buyerId, {
          kind: 'payment',
          title: update.status === 'berhasil' ? 'Pembayaran berhasil' : 'Pembayaran tidak selesai',
          body: text,
          data: { orderId, status: update.status },
        });
      } catch (e) {
        console.error('Push pembayaran gagal', orderId, e.message);
      }
    }
    return res.status(200).json({ ok: true, status: update.status || doc.data().status });
  };
}

module.exports = (req, res) => createNotifyHandler({ firebase: require('../lib/admin').firebase })(req, res);
module.exports.createNotifyHandler = createNotifyHandler;
