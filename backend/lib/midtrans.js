// Fungsi Midtrans yang tidak butuh jaringan atau Firestore, supaya bisa dites sendiri.
const crypto = require('node:crypto');

const isProduction = () => process.env.MIDTRANS_IS_PRODUCTION === 'true';

/** Alamat Snap untuk membuat transaksi (sandbox kecuali MIDTRANS_IS_PRODUCTION=true). */
const snapUrl = () =>
  isProduction() ? 'https://app.midtrans.com/snap/v1/transactions' : 'https://app.sandbox.midtrans.com/snap/v1/transactions';

/** Alamat API untuk mengecek status transaksi. */
const apiBase = () => (isProduction() ? 'https://api.midtrans.com' : 'https://api.sandbox.midtrans.com');

/** Server Key dipakai sebagai username Basic Auth dengan password kosong. */
const authHeader = (serverKey) => 'Basic ' + Buffer.from(`${serverKey}:`).toString('base64');

/**
 * Isi transaksi Snap dari dokumen pesanan `purchases/{id}`.
 * Total dihitung ulang dari daftar tiket dan harus sama dengan `amount` di dokumen;
 * Midtrans juga menolak transaksi yang jumlah item_details-nya tidak sama dengan gross_amount.
 */
function snapRequest(orderId, purchase, { finishUrl } = {}) {
  const items = Array.isArray(purchase.items) ? purchase.items : [];
  if (items.length === 0) throw new Error('Pesanan tidak berisi tiket.');
  const itemDetails = items.map((it, i) => {
    const price = Number(it.price);
    const quantity = Number(it.qty);
    if (!Number.isInteger(price) || price < 0) throw new Error(`Harga tiket ke-${i + 1} tidak valid.`);
    if (!Number.isInteger(quantity) || quantity < 1) throw new Error(`Jumlah tiket ke-${i + 1} tidak valid.`);
    return {
      id: String(it.offerId || `item-${i + 1}`).slice(0, 50),
      price,
      quantity,
      // Midtrans membatasi nama item 50 karakter.
      name: String(it.name || 'Tiket').slice(0, 50),
    };
  });
  const gross = itemDetails.reduce((a, it) => a + it.price * it.quantity, 0);
  if (gross !== Number(purchase.amount)) throw new Error('Total pesanan tidak cocok dengan rincian tiket.');
  if (gross <= 0) throw new Error('Total pesanan harus lebih dari 0.');
  return {
    transaction_details: { order_id: orderId, gross_amount: gross },
    item_details: itemDetails,
    // Halaman pembayaran berlaku 60 menit. Status akhirnya tetap dari notifikasi Midtrans.
    expiry: { unit: 'minutes', duration: 60 },
    // Tanpa ini Midtrans memakai Finish Redirect URL di dashboard (bawaannya example.com).
    // Halaman /api/finish membuka aplikasi lagi.
    ...(finishUrl ? { callbacks: { finish: finishUrl } } : {}),
  };
}

/** Alamat /api/finish di deployment yang sama dengan permintaan ini (Vercel mengisi header host). */
function finishUrlFor(req, env = process.env) {
  if (env.PUBLIC_BASE_URL) return `${env.PUBLIC_BASE_URL.replace(/\/+$/, '')}/api/finish`;
  const h = req.headers || {};
  const host = String(h['x-forwarded-host'] || h.host || '').split(',')[0].trim();
  if (!/^[A-Za-z0-9.-]+(:\d+)?$/.test(host)) return null;
  const local = /^(localhost|127\.0\.0\.1)(:\d+)?$/.test(host);
  return `${local ? 'http' : 'https'}://${host}/api/finish`;
}

/**
 * Status Midtrans ke status pesanan aplikasi. Null = belum final (masih menunggu dibayar).
 * https://docs.midtrans.com/docs/https-notification-webhooks (bagian status transaksi)
 */
function appStatus({ transaction_status: s, fraud_status: fraud }) {
  if (s === 'settlement') return 'berhasil';
  if (s === 'capture') return fraud === 'accept' || fraud === undefined ? 'berhasil' : null;
  if (['deny', 'cancel', 'expire', 'failure'].includes(s)) return 'gagal';
  return null;
}

/** Nama metode yang ditampilkan di aplikasi, dari payment_type Midtrans. */
function methodName({ payment_type: t, acquirer, issuer }) {
  switch (t) {
    case 'qris':
      return 'QRIS';
    case 'gopay':
      return 'GoPay';
    case 'shopeepay':
      return 'ShopeePay';
    case 'bank_transfer':
    case 'echannel':
    case 'permata':
      return 'Transfer Bank';
    case 'credit_card':
      return 'Kartu';
    case 'cstore':
      return 'Minimarket';
    default:
      return t ? String(acquirer || issuer || t) : 'Midtrans';
  }
}

/**
 * Cek `signature_key` notifikasi: SHA512(order_id + status_code + gross_amount + kunci).
 * Sejak 28 Oktober 2026 kuncinya Signature Secret Key; akun lama memakai nilai yang sama dengan Server Key.
 */
function signatureMatches(body, key) {
  if (!key || typeof body.signature_key !== 'string') return false;
  const expected = crypto
    .createHash('sha512')
    .update(`${body.order_id}${body.status_code}${body.gross_amount}${key}`)
    .digest('hex');
  const a = Buffer.from(expected);
  const b = Buffer.from(body.signature_key);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

module.exports = { isProduction, snapUrl, apiBase, authHeader, snapRequest, finishUrlFor, appStatus, methodName, signatureMatches };
