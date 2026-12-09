// Tes push FCM tanpa jaringan: Firestore dan FCM tiruan (dokumen disimpan per path).
const test = require('node:test');
const assert = require('node:assert/strict');
const { createPushHandler } = require('../api/push');
const { createNotifyHandler } = require('../api/notify');
const { pushToUser, allowed } = require('../lib/push');

function fakeAdmin(store, { tokens = { 'tok-ani': 'ani', 'tok-budi': 'budi' }, failTokens = [] } = {}) {
  const sent = [];
  const docRef = (path) => ({
    get: async () => ({ exists: store[path] !== undefined, data: () => store[path] }),
    set: async (v) => {
      store[path] = { ...v };
    },
    update: async (u) => {
      const cur = store[path];
      for (const [k, v] of Object.entries(u)) {
        if (v && v.__remove) cur[k] = (cur[k] || []).filter((x) => !v.__remove.includes(x));
        else cur[k] = v;
      }
    },
    collection: (name) => collection(`${path}/${name}`),
  });
  const collection = (path) => ({ doc: (id) => docRef(`${path}/${id}`) });
  const firestore = () => ({ collection });
  firestore.FieldValue = { arrayRemove: (...x) => ({ __remove: x }), serverTimestamp: () => ({ __ts: true }) };
  const admin = {
    auth: () => ({
      verifyIdToken: async (t) => {
        if (!tokens[t]) throw new Error('token salah');
        return { uid: tokens[t] };
      },
    }),
    firestore,
    messaging: () => ({
      sendEachForMulticast: async (msg) => {
        sent.push(msg);
        const responses = msg.tokens.map((t) => (failTokens.includes(t) ? { error: { code: 'messaging/registration-token-not-registered' } } : {}));
        return { successCount: responses.filter((r) => !r.error).length, responses };
      },
    }),
  };
  return { firebase: () => admin, sent, admin };
}

function fakeRes() {
  const res = { code: 200, body: undefined };
  res.status = (c) => ((res.code = c), res);
  res.json = (b) => ((res.body = b), res);
  res.end = () => res;
  res.setHeader = () => {};
  return res;
}

const baseStore = () => ({
  'users/budi': { name: 'Budi', fcmTokens: ['hp-budi-1', 'hp-budi-2'], pushPrefs: { social: true, payments: true } },
  'users/ani': { name: 'Ani', fcmTokens: ['hp-ani'] },
  'profiles/ani': { name: 'Ani Lubis' },
  'itineraries/it1': { creatorId: 'budi', title: 'Medan 3 Hari' },
  'users/ani/likes/it1': { at: 1 },
  'comments/c1': { uid: 'ani', itineraryId: 'it1', text: 'Bagus sekali rutenya' },
  'users/budi/followers/ani': { name: 'Ani' },
});

const call = (handler, token, body) => handler({ method: 'POST', headers: { authorization: `Bearer ${token}` }, body }, fakeRes());

test('like: push ke pembuat itinerary dengan nama pelaku dari profil publik', async () => {
  const f = fakeAdmin(baseStore());
  const res = await call(createPushHandler({ firebase: f.firebase }), 'tok-ani', { kind: 'like', itineraryId: 'it1' });
  assert.equal(res.code, 200);
  assert.equal(res.body.sent, 2);
  assert.deepEqual(f.sent[0].tokens, ['hp-budi-1', 'hp-budi-2']);
  assert.equal(f.sent[0].notification.body, 'Ani Lubis menyukai "Medan 3 Hari".');
  assert.equal(f.sent[0].android.notification.channelId, 'account_activity');
  assert.equal(f.sent[0].data.kind, 'like');
});

test('komentar dan follow juga dikirim; isi komentar panjang dipotong', async () => {
  const store = baseStore();
  store['comments/c1'].text = 'x'.repeat(200);
  const f = fakeAdmin(store);
  const h = createPushHandler({ firebase: f.firebase });
  assert.equal((await call(h, 'tok-ani', { kind: 'comment', commentId: 'c1' })).body.sent, 2);
  assert.ok(f.sent[0].notification.body.endsWith('..."'));
  assert.equal((await call(h, 'tok-ani', { kind: 'follow', targetUid: 'budi' })).body.sent, 2);
  assert.equal(f.sent[1].notification.body, 'Ani Lubis mulai mengikutimu.');
});

test('kejadian yang tidak ada atau bukan milik pelaku ditolak', async () => {
  const store = baseStore();
  const f = fakeAdmin(store);
  const h = createPushHandler({ firebase: f.firebase });
  assert.equal((await call(h, 'palsu', { kind: 'like', itineraryId: 'it1' })).code, 401);
  assert.equal((await call(h, 'tok-budi', { kind: 'like', itineraryId: 'it1' })).code, 404, 'budi tidak me-like');
  assert.equal((await call(h, 'tok-budi', { kind: 'comment', commentId: 'c1' })).code, 404, 'komentar milik ani');
  assert.equal((await call(h, 'tok-budi', { kind: 'follow', targetUid: 'ani' })).code, 404);
  assert.equal((await call(h, 'tok-ani', { kind: 'hapus-semua' })).code, 400);
  assert.equal(f.sent.length, 0);
});

test('pembuat me-like itinerary sendiri: tidak ada push', async () => {
  const store = baseStore();
  store['users/budi/likes/it1'] = { at: 1 };
  const f = fakeAdmin(store);
  const res = await call(createPushHandler({ firebase: f.firebase }), 'tok-budi', { kind: 'like', itineraryId: 'it1' });
  assert.equal(res.body.sent, 0);
  assert.equal(f.sent.length, 0);
});

test('like berulang dalam 10 menit hanya dikabarkan sekali', async () => {
  const f = fakeAdmin(baseStore());
  let t = 1_000_000;
  const h = createPushHandler({ firebase: f.firebase, now: () => t });
  await call(h, 'tok-ani', { kind: 'like', itineraryId: 'it1' });
  t += 5 * 60 * 1000;
  assert.equal((await call(h, 'tok-ani', { kind: 'like', itineraryId: 'it1' })).body.reason, 'sudah dikabarkan');
  t += 6 * 60 * 1000;
  await call(h, 'tok-ani', { kind: 'like', itineraryId: 'it1' });
  assert.equal(f.sent.length, 2);
});

test('pilihan notifikasi penerima dihormati: sosial bawaan mati, pembayaran bawaan nyala', async () => {
  assert.equal(allowed(undefined, 'like'), false);
  assert.equal(allowed(undefined, 'payment'), true);
  assert.equal(allowed({ social: true }, 'comment'), true);
  assert.equal(allowed({ payments: false }, 'payment'), false);
  const store = baseStore();
  store['users/budi'].pushPrefs = { social: false };
  const f = fakeAdmin(store);
  const res = await call(createPushHandler({ firebase: f.firebase }), 'tok-ani', { kind: 'like', itineraryId: 'it1' });
  assert.equal(res.body.sent, 0);
  assert.equal(f.sent.length, 0);
});

test('token HP yang sudah tidak berlaku dihapus dari akun', async () => {
  const store = baseStore();
  const f = fakeAdmin(store, { failTokens: ['hp-budi-2'] });
  const out = await pushToUser(f.admin, 'budi', { kind: 'payment', title: 't', body: 'b' });
  assert.equal(out.sent, 1);
  assert.equal(out.removed, 1);
  assert.deepEqual(store['users/budi'].fcmTokens, ['hp-budi-1']);
});

test('notify: pembayaran berhasil mengirim push ke pembeli berisi pesanan dan kodenya', async () => {
  const store = baseStore();
  store['purchases/budi_1'] = {
    buyerId: 'budi', status: 'pending', trxId: 'TRX-1', placeName: 'Istana Maimun',
    items: [{ name: 'Tiket masuk', qty: 2, price: 10000 }],
  };
  const f = fakeAdmin(store);
  const fetchFn = async () => ({ ok: true, status: 200, json: async () => ({ status_code: '200', transaction_status: 'settlement', payment_type: 'qris' }) });
  const h = createNotifyHandler({ firebase: f.firebase, fetchFn, env: { MIDTRANS_SERVER_KEY: 'SB-x' } });
  const res = await h({ method: 'POST', headers: {}, body: { order_id: 'budi_1' } }, fakeRes());
  assert.equal(res.code, 200);
  assert.equal(store['purchases/budi_1'].status, 'berhasil');
  assert.equal(f.sent[0].notification.title, 'Pembayaran berhasil');
  assert.equal(f.sent[0].notification.body, '2 Tiket masuk di Istana Maimun. Kode pesanan TRX-1.');
  assert.equal(store['users/budi/notifications/payment_budi_1'].status, 'berhasil', 'tercatat di halaman Notifikasi');
});

test('notify: push gagal tidak membuat notifikasi Midtrans dibalas error', async () => {
  const store = baseStore();
  store['purchases/budi_1'] = { buyerId: 'budi', status: 'pending', items: [] };
  const f = fakeAdmin(store);
  f.admin.messaging = () => ({ sendEachForMulticast: async () => { throw new Error('FCM mati'); } });
  const fetchFn = async () => ({ ok: true, status: 200, json: async () => ({ status_code: '407', transaction_status: 'expire' }) });
  const res = await createNotifyHandler({ firebase: f.firebase, fetchFn, env: { MIDTRANS_SERVER_KEY: 'SB-x' } })(
    { method: 'POST', headers: {}, body: { order_id: 'budi_1' } },
    fakeRes(),
  );
  assert.equal(res.code, 200);
  assert.equal(store['purchases/budi_1'].status, 'gagal');
});

const chatStore = () => ({
  ...baseStore(),
  'friendships/ani_budi': { members: ['ani', 'budi'] },
  'chats/ani_budi/messages/m1': { from: 'ani', text: 'Besok jadi ke Istana Maimun?' },
  'chats/ani_budi/messages/m2': { from: 'ani', text: 'y'.repeat(150) },
  'chats/ani_budi/messages/m3': { from: 'budi', text: 'Jadi' },
});

test('chat: push ke teman dengan nama pengirim sebagai judul, isi pesan, dan tag per pengirim', async () => {
  const f = fakeAdmin(chatStore());
  const handler = createPushHandler({ firebase: f.firebase });
  const res = await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm1' });
  assert.equal(res.code, 200);
  assert.equal(res.body.sent, 2);
  assert.equal(f.sent[0].notification.title, 'Ani Lubis');
  assert.equal(f.sent[0].notification.body, 'Besok jadi ke Istana Maimun?');
  assert.equal(f.sent[0].android.notification.tag, 'chat_ani');
  assert.equal(f.sent[0].data.kind, 'chat');
  assert.equal(f.sent[0].data.fromUid, 'ani');

  await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm2' });
  assert.equal(f.sent.length, 2, 'pesan berikutnya tetap dikabarkan, tanpa jeda 10 menit');
  assert.equal(f.sent[1].notification.body.length, 100, 'pesan panjang dipotong');

  const again = await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm2' });
  assert.equal(again.body.reason, 'sudah dikabarkan');
  assert.equal(f.sent.length, 2, 'pesan yang sama tidak dikabarkan dua kali');
});

test('chat: bukan teman, pesan tidak ada, atau pesan milik orang lain ditolak', async () => {
  const store = chatStore();
  const handler = createPushHandler({ firebase: fakeAdmin(store).firebase });
  assert.equal((await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm9' })).code, 404);
  assert.equal((await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm3' })).code, 404, 'pesan dari Budi, bukan Ani');
  delete store['friendships/ani_budi'];
  assert.equal((await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm1' })).code, 404);
  assert.equal((await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi' })).code, 400);
});

test('chat: bawaan nyala walau interaksi sosial mati, bisa dimatikan dengan pilihan "Pesan dari teman"', async () => {
  assert.equal(allowed({ social: false }, 'chat'), true);
  assert.equal(allowed({}, 'chat'), true);
  assert.equal(allowed({ chat: false }, 'chat'), false);
  const store = chatStore();
  store['users/budi'].pushPrefs = { social: false, payments: true, chat: false };
  const f = fakeAdmin(store);
  const res = await call(createPushHandler({ firebase: f.firebase }), 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm1' });
  assert.equal(res.body.sent, 0);
  assert.equal(f.sent.length, 0);
});

test('chat: foto dan pesan suara diberi keterangan karena tidak punya teks', async () => {
  const store = chatStore();
  store['chats/ani_budi/messages/p1'] = { from: 'ani', text: '', photo: 'https://res.cloudinary.com/x/image/upload/a.jpg' };
  store['chats/ani_budi/messages/v1'] = { from: 'ani', text: '', audio: 'https://res.cloudinary.com/x/video/upload/a.m4a', duration: 4 };
  const f = fakeAdmin(store);
  const handler = createPushHandler({ firebase: f.firebase });
  await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'p1' });
  await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'v1' });
  assert.equal(f.sent[0].notification.body, 'Mengirim foto');
  assert.equal(f.sent[1].notification.body, 'Mengirim pesan suara');
});

test('aktivitas tersimpan di Notifikasi penerima, walau push dimatikan; chat tidak dicatat', async () => {
  const store = chatStore();
  store['users/budi'].pushPrefs = { social: false, payments: true };
  const f = fakeAdmin(store);
  const handler = createPushHandler({ firebase: f.firebase });
  await call(handler, 'tok-ani', { kind: 'like', itineraryId: 'it1' });
  await call(handler, 'tok-ani', { kind: 'comment', commentId: 'c1' });
  await call(handler, 'tok-ani', { kind: 'follow', targetUid: 'budi' });
  await call(handler, 'tok-ani', { kind: 'chat', friendId: 'budi', messageId: 'm1' });
  assert.equal(f.sent.length, 1, 'hanya chat yang dikirim sebagai push (sosial dimatikan)');
  const like = store['users/budi/notifications/like_it1_ani'];
  assert.equal(like.kind, 'like');
  assert.equal(like.actorId, 'ani');
  assert.equal(like.actorName, 'Ani Lubis');
  assert.equal(like.itineraryTitle, 'Medan 3 Hari');
  assert.equal(like.read, false);
  assert.equal(store['users/budi/notifications/comment_c1'].text, 'Bagus sekali rutenya');
  assert.equal(store['users/budi/notifications/follow_ani'].kind, 'follow');
  const keys = Object.keys(store).filter((k) => k.startsWith('users/budi/notifications/'));
  assert.equal(keys.length, 3, 'pesan chat tidak masuk Notifikasi');
});
