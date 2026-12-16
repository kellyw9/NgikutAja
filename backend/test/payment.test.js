// Tes backend tanpa jaringan dan tanpa Firebase sungguhan: `node --test`.
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { snapRequest, appStatus, methodName, signatureMatches, authHeader, snapUrl, finishUrlFor } = require('../lib/midtrans');
const { finishPage } = require('../api/finish');
const { createSnapHandler } = require('../api/snap');
const { createNotifyHandler } = require('../api/notify');

// ---------- tiruan Firebase Admin dan respons HTTP ----------
function fakeFirebase(docs, tokens = { 'token-budi': 'budi' }) {
  // Subkoleksi disimpan dengan kunci path, misalnya docs['users/budi/unlocked'].
  const collection = (name) => ({
    doc: (id) => ({
      get: async () => ({ exists: (docs[name] || {})[id] !== undefined, data: () => docs[name][id] }),
      update: async (u) => Object.assign(docs[name][id], u),
      set: async (v) => ((docs[name] = docs[name] || {})[id] = { ...v }),
      collection: (sub) => collection(`${name}/${id}/${sub}`),
    }),
  });
  const admin = {
    auth: () => ({
      verifyIdToken: async (t) => {
        if (!tokens[t]) throw new Error('token salah');
        return { uid: tokens[t] };
      },
    }),
    firestore: () => ({ collection }),
  };
  return () => admin;
}

function fakeRes() {
  const res = { code: 200, body: undefined, headers: {} };
  res.status = (c) => ((res.code = c), res);
  res.json = (b) => ((res.body = b), res);
  res.end = () => res;
  res.setHeader = (k, v) => (res.headers[k] = v);
  return res;
}

const purchase = () => ({
  buyerId: 'budi',
  gateway: 'midtrans',
  status: 'pending',
  placeId: 'maimun',
  amount: 20000,
  items: [{ offerId: 'maimun-tiket', name: 'Tiket masuk', price: 10000, qty: 2 }],
});

const env = { MIDTRANS_SERVER_KEY: 'SB-Mid-server-uji', MIDTRANS_SIGNATURE_KEY: 'rahasia-uji' };

// ---------- fungsi murni ----------
test('snapRequest: total dari rincian tiket dan harus sama dengan amount', () => {
  const body = snapRequest('budi_1', purchase());
  assert.equal(body.transaction_details.gross_amount, 20000);
  assert.equal(body.transaction_details.order_id, 'budi_1');
  assert.deepEqual(body.item_details[0], { id: 'maimun-tiket', price: 10000, quantity: 2, name: 'Tiket masuk' });
  assert.throws(() => snapRequest('x', { ...purchase(), amount: 1 }), /tidak cocok/);
  assert.throws(() => snapRequest('x', { ...purchase(), items: [] }), /tidak berisi/);
  assert.throws(() => snapRequest('x', { ...purchase(), items: [{ name: 'A', price: 1000, qty: 0 }], amount: 0 }), /Jumlah/);
});

test('nama item dipotong 50 karakter sesuai batas Midtrans', () => {
  const p = { ...purchase(), items: [{ offerId: 'a', name: 'x'.repeat(80), price: 5000, qty: 1 }], amount: 5000 };
  assert.equal(snapRequest('o', p).item_details[0].name.length, 50);
});

test('status Midtrans ke status aplikasi', () => {
  assert.equal(appStatus({ transaction_status: 'settlement' }), 'berhasil');
  assert.equal(appStatus({ transaction_status: 'capture', fraud_status: 'accept' }), 'berhasil');
  assert.equal(appStatus({ transaction_status: 'capture', fraud_status: 'challenge' }), null);
  assert.equal(appStatus({ transaction_status: 'pending' }), null);
  for (const s of ['deny', 'cancel', 'expire', 'failure']) assert.equal(appStatus({ transaction_status: s }), 'gagal');
});

test('nama metode untuk ditampilkan', () => {
  assert.equal(methodName({ payment_type: 'qris' }), 'QRIS');
  assert.equal(methodName({ payment_type: 'bank_transfer' }), 'Transfer Bank');
  assert.equal(methodName({ payment_type: 'credit_card' }), 'Kartu');
  assert.equal(methodName({}), 'Midtrans');
});

test('signature_key: SHA512(order_id + status_code + gross_amount + kunci)', () => {
  const body = { order_id: 'budi_1', status_code: '200', gross_amount: '20000.00' };
  body.signature_key = crypto.createHash('sha512').update('budi_120020000.00rahasia-uji').digest('hex');
  assert.equal(signatureMatches(body, 'rahasia-uji'), true);
  assert.equal(signatureMatches(body, 'kunci-lain'), false);
  assert.equal(signatureMatches({ ...body, signature_key: undefined }, 'rahasia-uji'), false);
});

test('sandbox dipakai kecuali MIDTRANS_IS_PRODUCTION=true', () => {
  delete process.env.MIDTRANS_IS_PRODUCTION;
  assert.match(snapUrl(), /app\.sandbox\.midtrans\.com/);
  assert.equal(authHeader('abc'), 'Basic ' + Buffer.from('abc:').toString('base64'));
});

// ---------- /api/snap ----------
test('snap: membuat transaksi, menyimpan token, dan memakai ulang token yang sama', async () => {
  const docs = { purchases: { budi_1: purchase() } };
  let calls = 0;
  const fetchFn = async (url, init) => {
    calls++;
    assert.match(url, /snap\/v1\/transactions/);
    assert.equal(init.headers.Authorization, authHeader(env.MIDTRANS_SERVER_KEY));
    assert.equal(JSON.parse(init.body).transaction_details.gross_amount, 20000);
    return { ok: true, status: 201, json: async () => ({ token: 'tok-1', redirect_url: 'https://pay/tok-1' }) };
  };
  const handler = createSnapHandler({ firebase: fakeFirebase(docs), fetchFn, env });
  const req = { method: 'POST', headers: { authorization: 'Bearer token-budi' }, body: { orderId: 'budi_1' } };
  const res = await handler(req, fakeRes());
  assert.equal(res.code, 200);
  assert.equal(res.body.redirect_url, 'https://pay/tok-1');
  assert.equal(docs.purchases.budi_1.payUrl, 'https://pay/tok-1');
  const again = await handler(req, fakeRes());
  assert.equal(again.body.token, 'tok-1');
  assert.equal(calls, 1, 'order_id Midtrans hanya dipakai sekali');
});

test('snap: menolak login salah, pesanan orang lain, dan pesanan simulasi', async () => {
  const docs = { purchases: { budi_1: purchase(), sim: { ...purchase(), gateway: 'simulasi' }, ani_1: { ...purchase(), buyerId: 'ani' } } };
  const fetchFn = async () => assert.fail('Midtrans tidak boleh dipanggil');
  const handler = createSnapHandler({ firebase: fakeFirebase(docs), fetchFn, env });
  const call = (token, orderId) => handler({ method: 'POST', headers: { authorization: `Bearer ${token}` }, body: { orderId } }, fakeRes());
  assert.equal((await call('palsu', 'budi_1')).code, 401);
  assert.equal((await call('token-budi', 'ani_1')).code, 403);
  assert.equal((await call('token-budi', 'sim')).code, 409);
  assert.equal((await call('token-budi', 'tidak-ada')).code, 404);
  assert.equal((await call('token-budi', '../x')).code, 400);
});

test('snap: pesan error Midtrans diteruskan', async () => {
  const docs = { purchases: { budi_1: purchase() } };
  const fetchFn = async () => ({ ok: false, status: 401, json: async () => ({ error_messages: ['Access denied'] }) });
  const res = await createSnapHandler({ firebase: fakeFirebase(docs), fetchFn, env })(
    { method: 'POST', headers: { authorization: 'Bearer token-budi' }, body: { orderId: 'budi_1' } },
    fakeRes(),
  );
  assert.equal(res.code, 502);
  assert.equal(res.body.error, 'Access denied');
});

// ---------- /api/notify ----------
const statusFetch = (s, ok = true) => async (url, init) => {
  assert.match(url, /\/v2\/budi_1\/status$/);
  assert.equal(init.headers.Authorization, authHeader(env.MIDTRANS_SERVER_KEY));
  return { ok, status: ok ? 200 : 500, json: async () => s };
};
const notify = (docs, fetchFn) =>
  createNotifyHandler({ firebase: fakeFirebase(docs), fetchFn, env, now: () => new Date('2026-12-08T10:00:00Z') })(
    { method: 'POST', headers: {}, body: { order_id: 'budi_1', status_code: '200', gross_amount: '20000.00', signature_key: 'palsu' } },
    fakeRes(),
  );

test('notify: status diambil dari API Midtrans, bukan dari isi notifikasi', async () => {
  const docs = { purchases: { budi_1: purchase() } };
  const res = await notify(docs, statusFetch({ status_code: '200', transaction_status: 'settlement', payment_type: 'qris' }));
  assert.equal(res.code, 200);
  assert.equal(docs.purchases.budi_1.status, 'berhasil');
  assert.equal(docs.purchases.budi_1.method, 'QRIS');
  assert.ok(docs.purchases.budi_1.paidAt instanceof Date);
});

test('notify: pending tidak mengubah status; kedaluwarsa jadi gagal; status final tidak ditimpa', async () => {
  const docs = { purchases: { budi_1: purchase() } };
  await notify(docs, statusFetch({ status_code: '201', transaction_status: 'pending', payment_type: 'bank_transfer' }));
  assert.equal(docs.purchases.budi_1.status, 'pending');
  assert.equal(docs.purchases.budi_1.midtransStatus, 'pending');
  await notify(docs, statusFetch({ status_code: '407', transaction_status: 'expire', payment_type: 'bank_transfer' }));
  assert.equal(docs.purchases.budi_1.status, 'gagal');
  await notify(docs, statusFetch({ status_code: '200', transaction_status: 'settlement', payment_type: 'bank_transfer' }));
  assert.equal(docs.purchases.budi_1.status, 'gagal', 'pesanan yang sudah final tidak berubah lagi');
});

test('notify: transaksi tidak dikenal dibalas 200; API status gagal dibalas 502 supaya dikirim ulang', async () => {
  const docs = { purchases: { budi_1: purchase() } };
  assert.equal((await notify(docs, statusFetch({ status_code: '404', status_message: "Transaction doesn't exist." }, false))).code, 200);
  assert.equal((await notify(docs, statusFetch({ status_code: '401', status_message: 'Unauthorized' }, false))).code, 502);
  assert.equal(docs.purchases.budi_1.status, 'pending');
});

// ---------- kembali ke aplikasi setelah bayar ----------
test('snapRequest: callbacks.finish hanya diisi kalau alamatnya ada', () => {
  assert.equal(snapRequest('o', purchase()).callbacks, undefined);
  assert.deepEqual(snapRequest('o', purchase(), { finishUrl: 'https://x.vercel.app/api/finish' }).callbacks, { finish: 'https://x.vercel.app/api/finish' });
});

test('finishUrlFor: dari host permintaan, PUBLIC_BASE_URL menang, host aneh ditolak', () => {
  assert.equal(finishUrlFor({ headers: { host: 'ngikutaja.vercel.app' } }, {}), 'https://ngikutaja.vercel.app/api/finish');
  assert.equal(finishUrlFor({ headers: { 'x-forwarded-host': 'a.vercel.app, b' } }, {}), 'https://a.vercel.app/api/finish');
  assert.equal(finishUrlFor({ headers: { host: 'localhost:3000' } }, {}), 'http://localhost:3000/api/finish');
  assert.equal(finishUrlFor({ headers: { host: 'x' } }, { PUBLIC_BASE_URL: 'https://pay.example/' }), 'https://pay.example/api/finish');
  assert.equal(finishUrlFor({ headers: { host: 'evil.com/"><script>' } }, {}), null);
  assert.equal(finishUrlFor({ headers: {} }, {}), null);
});

test('halaman finish membuka aplikasi lewat intent dan tidak memantulkan isi query mentah', () => {
  const html = finishPage({ order_id: 'budi_1', transaction_status: 'settlement' });
  assert.match(html, /intent:\/\/bayar-selesai\?order_id=budi_1#Intent;scheme=ngikutaja;package=com\.example\.ngikutaja;end/);
  assert.match(html, /Pembayaran diterima/);
  const bad = finishPage({ order_id: '<script>alert(1)</script>', transaction_status: '<b>' });
  assert.doesNotMatch(bad, /<script>alert/);
  assert.match(bad, /Kembali ke NgikutAja/);
});

test('snap: permintaan ke Midtrans memuat callbacks.finish dari host backend', async () => {
  const docs = { purchases: { budi_1: purchase() } };
  let sent;
  const fetchFn = async (_, init) => ((sent = JSON.parse(init.body)), { ok: true, status: 201, json: async () => ({ token: 't', redirect_url: 'https://pay/t' }) });
  await createSnapHandler({ firebase: fakeFirebase(docs), fetchFn, env })(
    { method: 'POST', headers: { authorization: 'Bearer token-budi', host: 'ngikutaja-payment.vercel.app' }, body: { orderId: 'budi_1' } },
    fakeRes(),
  );
  assert.equal(sent.callbacks.finish, 'https://ngikutaja-payment.vercel.app/api/finish');
});

// ---------- itinerary berbayar ----------
const itOrder = (over = {}) => ({
  buyerId: 'budi',
  gateway: 'midtrans',
  status: 'pending',
  kind: 'itinerary',
  itineraryId: 'medan3',
  placeName: 'Medan 3 Hari',
  amount: 25000,
  items: [{ offerId: 'itinerary-medan3', name: 'Akses itinerary', price: 25000, qty: 1 }],
  ...over,
});

test('snap itinerary: harga dicek ke dokumen itinerary', async () => {
  const fetchFn = async () => ({ ok: true, status: 201, json: async () => ({ token: 't', redirect_url: 'https://pay/t' }) });
  const call = async (docs) =>
    createSnapHandler({ firebase: fakeFirebase(docs), fetchFn, env })(
      { method: 'POST', headers: { authorization: 'Bearer token-budi' }, body: { orderId: 'o1' } },
      fakeRes(),
    );
  const it = { creatorId: 'ani', price: 25000 };
  assert.equal((await call({ purchases: { o1: itOrder() }, itineraries: { medan3: it } })).code, 200);
  assert.equal((await call({ purchases: { o1: itOrder() }, itineraries: { medan3: { ...it, price: 30000 } } })).code, 409);
  assert.equal((await call({ purchases: { o1: itOrder() }, itineraries: { medan3: { ...it, price: 0 } } })).code, 409);
  assert.equal((await call({ purchases: { o1: itOrder() }, itineraries: { medan3: { ...it, creatorId: 'budi' } } })).code, 409);
  assert.equal((await call({ purchases: { o1: itOrder() }, itineraries: {} })).code, 409);
  assert.equal((await call({ purchases: { o1: itOrder({ items: [{ name: 'x', price: 12500, qty: 2 }] }) }, itineraries: { medan3: it } })).code, 409);
});

test('notify itinerary: berhasil membuka akses users/{pembeli}/unlocked/{itinerary}', async () => {
  const docs = { purchases: { budi_1: itOrder() } };
  await notify(docs, statusFetch({ status_code: '200', transaction_status: 'settlement', payment_type: 'qris' }));
  assert.equal(docs.purchases.budi_1.status, 'berhasil');
  assert.equal(docs['users/budi/unlocked'].medan3.orderId, 'budi_1');
  assert.equal(docs['users/budi/unlocked'].medan3.amount, 25000);
});

test('notify itinerary: gagal atau tiket biasa tidak membuka akses', async () => {
  const docs = { purchases: { budi_1: itOrder() } };
  await notify(docs, statusFetch({ status_code: '407', transaction_status: 'expire', payment_type: 'qris' }));
  assert.equal(docs['users/budi/unlocked'], undefined);
  const tickets = { purchases: { budi_1: purchase() } };
  await notify(tickets, statusFetch({ status_code: '200', transaction_status: 'settlement', payment_type: 'qris' }));
  assert.equal(tickets['users/budi/unlocked'], undefined);
});
