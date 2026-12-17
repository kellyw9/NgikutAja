// Tes firestore.rules di emulator. Bentuk data mengikuti kode Dart:
// lib/features/service/user_service.dart, invite_service.dart, trip_store.dart, data_service.dart.
// Jalankan dari folder ini: npm test (emulator port 8181, project demo-ngikutaja).
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, it } from 'node:test';

import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  Timestamp,
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  increment,
  query,
  runTransaction,
  serverTimestamp,
  setDoc,
  setLogLevel,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';

const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8181').split(':');

// Penolakan yang memang diharapkan tidak perlu dicetak SDK.
setLogLevel('silent');

let env;
const db = (uid) => env.authenticatedContext(uid).firestore();
const seed = (fn) => env.withSecurityRulesDisabled((ctx) => fn(ctx.firestore()));

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-ngikutaja',
    firestore: { host, port: Number(port), rules: readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8') },
  });
});
after(() => env?.cleanup());
beforeEach(() => env.clearFirestore());

// ------------------------------------------------------------------ bentuk data

const info = (uid, joined = '1 Des 2026') => ({ name: `Nama ${uid}`, handle: `@${uid}`, tint: 0, joined });

const origin = {
  itineraryId: 'src1',
  title: 'Toba 3 Hari',
  creatorId: 'zara',
  creatorName: 'Zara',
  creatorHandle: '@zara',
  creatorTint: 2,
  adoptedAt: 1764547200000,
  days: [{ stops: [{ key: 's1', start: '08:00', end: '10:00' }] }],
};

// _tripContent (trip_store.dart) termasuk fromId dan origin.
const content = (title = 'Trip Toba') => ({
  title,
  city: 'Toba',
  region: 'Sumatera Utara',
  start: 1767225600000,
  cover: '',
  coverData: null,
  fromId: 'src1',
  origin,
  desc: '',
  dayTitles: ['Hari 1'],
  plan: [{ stops: [] }],
  expenses: [],
  packing: [],
  checkins: [],
  photos: [],
  journal: {},
  story: null,
  settled: [],
  offline: false,
  offlineSize: 0,
  syncedAt: null,
  remindDayBefore: false,
  remindEach: false,
  remindOffset: 0,
});

// _withoutOrigin(_tripContent): isi untuk update trip yang sudah ada.
const changes = (title) => {
  const c = content(title);
  delete c.origin;
  delete c.fromId;
  return c;
};

// trips/{id}: members = {uid: peran}, pemilik pertama.
function tripDoc(members = { alice: 'owner' }, { legacy = [], version = 3 } = {}) {
  const ids = Object.keys(members);
  return {
    ...content(),
    ownerId: ids[0],
    memberIds: ids,
    roles: members,
    memberInfo: Object.fromEntries(ids.map((u, k) => [u, info(u, k === 0 ? null : '1 Des 2026')])),
    legacyMembers: legacy,
    version,
    updatedAt: Timestamp.now(),
  };
}

// inviteDoc (invite_service.dart).
const inviteDoc = (tripId, toUid, role = 'editor', fromUid = 'alice') => ({
  tripId,
  tripTitle: 'Trip Toba',
  fromUid,
  fromName: `Nama ${fromUid}`,
  toUid,
  toName: `Nama ${toUid}`,
  toHandle: `@${toUid}`,
  toTint: 1,
  role,
  status: 'pending',
  createdAt: serverTimestamp(),
});
const seededInvite = (tripId, toUid, role, status) => ({ ...inviteDoc(tripId, toUid, role), status, createdAt: Timestamp.now() });

// joinBatch (invite_service.dart): bagian trips/.
const joinUpdate = (uid, role) => ({
  memberIds: arrayUnion(uid),
  [`roles.${uid}`]: role,
  [`memberInfo.${uid}`]: info(uid, '14 Des 2026'),
  version: increment(1),
  updatedAt: serverTimestamp(),
});
const acceptUpdate = { status: 'accepted', answeredAt: serverTimestamp() };

// TripStore.leave.
const leaveUpdate = (uid) => ({
  memberIds: arrayRemove(uid),
  [`roles.${uid}`]: deleteField(),
  [`memberInfo.${uid}`]: deleteField(),
  version: increment(1),
  updatedAt: serverTimestamp(),
});

// itineraryDoc (data_service.dart).
const credit = { itineraryId: 'src1', title: 'Toba 3 Hari', creatorId: 'zara', name: 'Zara', handle: '@zara' };
const itineraryDoc = (creatorId, extra = {}) => ({
  creatorId,
  creatorName: `Nama ${creatorId}`,
  creatorHandle: `@${creatorId}`,
  title: 'Toba versi saya',
  city: 'Toba',
  region: 'Sumatera Utara',
  days: 3,
  cover: '',
  coverData: null,
  video: null,
  music: null,
  adopted: 0,
  likes: 0,
  tags: [],
  desc: '',
  dayTitles: [],
  lodging: null,
  publishedAt: Timestamp.now(),
  plan: [{ stops: [] }],
  ...extra,
});

const usersDoc = (handle) => ({ name: 'Budi', email: 'budi@contoh.id', bio: '', handle, createdAt: Timestamp.now() });
const profileDoc = (handle) => ({ name: 'Budi', handle, handleLower: handle.toLowerCase(), bio: '' });

// ============================================================ BOLEH

describe('BOLEH', () => {
  it('1. daftar akun: transaksi users + profiles + handles', async () => {
    const d = db('budi');
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        const h = await tx.get(doc(d, 'handles/budi'));
        if (h.exists()) throw new Error('sudah ada');
        tx.set(doc(d, 'users/budi'), { name: 'Budi', email: 'budi@contoh.id', bio: '', interests: ['alam'], createdAt: serverTimestamp(), handle: '@budi' });
        tx.set(doc(d, 'profiles/budi'), profileDoc('@budi'));
        tx.set(doc(d, 'handles/budi'), { uid: 'budi' });
      }),
    );
  });

  it('2. klaim username akun lama (users.handle sudah sama)', async () => {
    await seed((s) => setDoc(doc(s, 'users/bob'), usersDoc('@BobLama')));
    const d = db('bob');
    await assertSucceeds(getDoc(doc(d, 'users/bob')));
    await assertSucceeds(getDoc(doc(d, 'handles/boblama')));
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        const h = await tx.get(doc(d, 'handles/boblama'));
        if (!h.exists()) tx.set(doc(d, 'handles/boblama'), { uid: 'bob' });
      }),
    );
  });

  it('3. ganti username: buat baru, hapus lama, update users + profiles', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'users/budi'), usersDoc('@budi'));
      await setDoc(doc(s, 'profiles/budi'), profileDoc('@budi'));
      await setDoc(doc(s, 'handles/budi'), { uid: 'budi' });
    });
    const d = db('budi');
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        const n = await tx.get(doc(d, 'handles/budi_baru'));
        const o = await tx.get(doc(d, 'handles/budi'));
        if (!n.exists()) tx.set(n.ref, { uid: 'budi' });
        if (o.exists() && o.data().uid === 'budi') tx.delete(o.ref);
        tx.update(doc(d, 'users/budi'), { handle: '@budi_baru' });
        tx.set(doc(d, 'profiles/budi'), { handle: '@budi_baru', handleLower: '@budi_baru' }, { merge: true });
      }),
    );
  });

  it('4. hapus akun: hapus handles, profiles, users', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'users/budi'), usersDoc('@budi'));
      await setDoc(doc(s, 'profiles/budi'), profileDoc('@budi'));
      await setDoc(doc(s, 'handles/budi'), { uid: 'budi' });
    });
    const d = db('budi');
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        const u = await tx.get(doc(d, 'users/budi'));
        const key = u.data().handle.replace(/^@/, '').toLowerCase();
        const h = await tx.get(doc(d, `handles/${key}`));
        if (h.exists() && h.data().uid === 'budi') tx.delete(h.ref);
        tx.delete(doc(d, 'profiles/budi'));
        tx.delete(doc(d, 'users/budi'));
      }),
    );
  });

  it('5a. pemilik membuat undangan', async () => {
    await seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc()));
    await assertSucceeds(setDoc(doc(db('alice'), 'invites/t1_carol'), inviteDoc('t1', 'carol')));
  });

  it('5b. undang ulang (set menimpa) setelah ditolak', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'trips/t1'), tripDoc());
      await setDoc(doc(s, 'invites/t1_carol'), { ...seededInvite('t1', 'carol', 'editor', 'declined'), answeredAt: Timestamp.now() });
    });
    await assertSucceeds(setDoc(doc(db('alice'), 'invites/t1_carol'), inviteDoc('t1', 'carol', 'viewer')));
  });

  it('6. penerima menerima: batch trips + invites accepted', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'trips/t1'), tripDoc());
      await setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending'));
    });
    const d = db('carol');
    await assertSucceeds(getDoc(doc(d, 'invites/t1_carol')));
    const b = writeBatch(d);
    b.update(doc(d, 'trips/t1'), joinUpdate('carol', 'editor'));
    b.update(doc(d, 'invites/t1_carol'), acceptUpdate);
    await assertSucceeds(b.commit());
    // Sesudahnya carol anggota dan boleh membaca trip.
    await assertSucceeds(getDoc(doc(d, 'trips/t1')));
  });

  it('7. penerima menolak', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'trips/t1'), tripDoc());
      await setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending'));
    });
    await assertSucceeds(updateDoc(doc(db('carol'), 'invites/t1_carol'), { status: 'declined', answeredAt: serverTimestamp() }));
  });

  it('8a. pemilik membatalkan undangan', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'trips/t1'), tripDoc());
      await setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending'));
    });
    const d = db('alice');
    await assertSucceeds(writeBatch(d).delete(doc(d, 'invites/t1_carol')).commit());
  });

  it('8b. penerima menghapus undangannya sendiri', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', carol: 'editor' }));
      await setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'accepted'));
    });
    const d = db('carol');
    await assertSucceeds(writeBatch(d).delete(doc(d, 'invites/t1_carol')).commit());
  });

  it('9. anggota non-pemilik keluar', async () => {
    await seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', carol: 'editor', dave: 'viewer' })));
    const d = db('dave');
    await assertSucceeds(writeBatch(d).update(doc(d, 'trips/t1'), leaveUpdate('dave')).commit());
    await assertFails(getDoc(doc(d, 'trips/t1'))); // sudah bukan anggota
  });

  it('10. pemilik update trip pribadi: isi saja + version increment(1)', async () => {
    await seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc()));
    await assertSucceeds(
      updateDoc(doc(db('alice'), 'trips/t1'), { ...changes('Trip Toba Baru'), version: increment(1), updatedAt: serverTimestamp() }),
    );
  });

  it('11a. editor update isi trip (transaksi, version +1)', async () => {
    await seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', carol: 'editor' })));
    const d = db('carol');
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        const snap = await tx.get(doc(d, 'trips/t1'));
        tx.update(snap.ref, { ...changes('Diubah editor'), version: snap.data().version + 1, updatedAt: serverTimestamp() });
      }),
    );
  });

  it('11b. pemilik mengonversi entri sementara jadi undangan', async () => {
    const legacy = [
      { name: 'Erin', handle: '@erin', tint: 3, joined: null, role: 'viewer', invitedUid: 'erin' },
      { name: 'Teman lama', handle: '', tint: 1, joined: '1 Nov 2026', role: 'viewer' },
    ];
    await seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner' }, { legacy })));
    const d = db('alice');
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        const snap = await tx.get(doc(d, 'trips/t1'));
        const m = snap.data();
        const inv = doc(d, 'invites/t1_erin');
        const existing = await tx.get(inv);
        if (!existing.exists()) tx.set(inv, inviteDoc('t1', 'erin', 'viewer'));
        tx.update(snap.ref, {
          legacyMembers: m.legacyMembers.filter((x) => x.invitedUid !== 'erin'),
          version: m.version + 1,
          updatedAt: serverTimestamp(),
        });
      }),
    );
  });

  it('12a. publish itinerary dengan basedOn (5 kunci, tanpa tripId)', async () => {
    await seed((s) => setDoc(doc(s, 'itineraries/src1'), itineraryDoc('zara')));
    const d = db('alice');
    const b = writeBatch(d);
    b.set(doc(d, 'itineraries/it2'), itineraryDoc('alice', { basedOn: credit }));
    b.delete(doc(d, 'users/alice/drafts/it2'));
    await assertSucceeds(b.commit());
  });

  it('12b. creator mengubah itinerary tanpa menyentuh creatorId/basedOn', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'itineraries/src1'), itineraryDoc('zara'));
      await setDoc(doc(s, 'itineraries/it2'), itineraryDoc('alice', { basedOn: credit }));
    });
    await assertSucceeds(
      updateDoc(doc(db('alice'), 'itineraries/it2'), {
        creatorName: 'Alice Baru',
        creatorHandle: '@alice',
        title: 'Judul baru',
        city: 'Toba',
        region: 'Sumatera Utara',
        days: 4,
        cover: '',
        coverData: null,
        tags: ['alam'],
        desc: 'baru',
        dayTitles: [],
        lodging: null,
        plan: [{ stops: [] }],
        updatedAt: serverTimestamp(),
      }),
    );
  });
});

// ============================================================ DITOLAK

describe('DITOLAK', () => {
  describe('a. handles', () => {
    beforeEach(() =>
      seed(async (s) => {
        await setDoc(doc(s, 'users/budi'), usersDoc('@budi'));
        await setDoc(doc(s, 'handles/budi'), { uid: 'budi' });
      }),
    );

    it('klaim handle yang sudah dimiliki akun lain', async () => {
      const d = db('mallory');
      const b = writeBatch(d);
      b.set(doc(d, 'users/mallory'), usersDoc('@budi'));
      b.set(doc(d, 'handles/budi'), { uid: 'mallory' });
      await assertFails(b.commit());
    });

    it('klaim yang tidak sama dengan users.handle', async () => {
      await seed((s) => setDoc(doc(s, 'users/mallory'), usersDoc('@mallory')));
      await assertFails(setDoc(doc(db('mallory'), 'handles/lainnya'), { uid: 'mallory' }));
    });

    it('klaim tanpa dokumen users sama sekali', async () => {
      await assertFails(setDoc(doc(db('mallory'), 'handles/mallory'), { uid: 'mallory' }));
    });

    it('klaim atas nama uid lain', async () => {
      await seed((s) => setDoc(doc(s, 'users/mallory'), usersDoc('@mallory')));
      await assertFails(setDoc(doc(db('mallory'), 'handles/mallory'), { uid: 'budi' }));
    });

    it('hapus handles milik akun lain', async () => {
      await seed((s) => setDoc(doc(s, 'users/mallory'), usersDoc('@mallory')));
      await assertFails(deleteDoc(doc(db('mallory'), 'handles/budi')));
    });

    it('hapus handles sendiri yang masih dipakai users.handle', async () => {
      await assertFails(deleteDoc(doc(db('budi'), 'handles/budi')));
    });

    it("handle cadangan 'admin'", async () => {
      const d = db('mallory');
      const b = writeBatch(d);
      b.set(doc(d, 'users/mallory'), usersDoc('@admin'));
      b.set(doc(d, 'handles/admin'), { uid: 'mallory' });
      await assertFails(b.commit());
    });

    it('list handles', async () => {
      await assertFails(getDocs(collection(db('budi'), 'handles')));
    });
  });

  describe('b. membuat undangan', () => {
    beforeEach(() => seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', carol: 'editor' }))));

    it('editor (bukan pemilik) membuat undangan', async () => {
      await assertFails(setDoc(doc(db('carol'), 'invites/t1_erin'), inviteDoc('t1', 'erin', 'viewer', 'carol')));
    });

    it('orang luar membuat undangan atas nama pemilik', async () => {
      await assertFails(setDoc(doc(db('mallory'), 'invites/t1_erin'), inviteDoc('t1', 'erin', 'viewer', 'alice')));
    });

    it('undangan untuk orang yang sudah anggota', async () => {
      await assertFails(setDoc(doc(db('alice'), 'invites/t1_carol'), inviteDoc('t1', 'carol', 'viewer')));
    });

    it('field tambahan di undangan', async () => {
      await assertFails(setDoc(doc(db('alice'), 'invites/t1_erin'), { ...inviteDoc('t1', 'erin'), extra: true }));
    });

    it("peran 'owner' di undangan", async () => {
      await assertFails(setDoc(doc(db('alice'), 'invites/t1_erin'), inviteDoc('t1', 'erin', 'owner')));
    });
  });

  describe('c. bergabung', () => {
    beforeEach(() => seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc())));

    it('bergabung tanpa undangan', async () => {
      const d = db('erin');
      await assertFails(writeBatch(d).update(doc(d, 'trips/t1'), joinUpdate('erin', 'editor')).commit());
    });

    it('bergabung tanpa mengubah undangan jadi accepted', async () => {
      await seed((s) => setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending')));
      const d = db('carol');
      await assertFails(writeBatch(d).update(doc(d, 'trips/t1'), joinUpdate('carol', 'editor')).commit());
    });

    it('menandai accepted tanpa bergabung', async () => {
      await seed((s) => setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending')));
      await assertFails(updateDoc(doc(db('carol'), 'invites/t1_carol'), acceptUpdate));
    });

    it('bergabung LAGI memakai undangan accepted setelah dikeluarkan (trip saja)', async () => {
      await seed((s) => setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'accepted')));
      const d = db('carol');
      await assertFails(writeBatch(d).update(doc(d, 'trips/t1'), joinUpdate('carol', 'editor')).commit());
    });

    it('bergabung LAGI memakai undangan accepted setelah dikeluarkan (trip + invite)', async () => {
      await seed((s) => setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'accepted')));
      const d = db('carol');
      const b = writeBatch(d);
      b.update(doc(d, 'trips/t1'), joinUpdate('carol', 'editor'));
      b.update(doc(d, 'invites/t1_carol'), acceptUpdate);
      await assertFails(b.commit());
    });

    it('peran tidak sama dengan undangan (viewer -> editor)', async () => {
      await seed((s) => setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'viewer', 'pending')));
      const d = db('carol');
      const b = writeBatch(d);
      b.update(doc(d, 'trips/t1'), joinUpdate('carol', 'editor'));
      b.update(doc(d, 'invites/t1_carol'), acceptUpdate);
      await assertFails(b.commit());
    });

    it('memakai undangan orang lain', async () => {
      await seed((s) => setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending')));
      const d = db('mallory');
      const b = writeBatch(d);
      b.update(doc(d, 'trips/t1'), joinUpdate('mallory', 'editor'));
      b.update(doc(d, 'invites/t1_carol'), acceptUpdate);
      await assertFails(b.commit());
    });
  });

  describe('d. menulis trip', () => {
    beforeEach(() => seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', carol: 'editor', dave: 'viewer' }))));
    const bump = { version: 4, updatedAt: serverTimestamp() };

    it('viewer mengubah isi', async () => {
      await assertFails(updateDoc(doc(db('dave'), 'trips/t1'), { ...changes('Diubah viewer'), ...bump }));
    });

    it('viewer mengubah isi lewat increment', async () => {
      await assertFails(updateDoc(doc(db('dave'), 'trips/t1'), { title: 'x', version: increment(1), updatedAt: serverTimestamp() }));
    });

    it('viewer menaikkan perannya sendiri', async () => {
      await assertFails(updateDoc(doc(db('dave'), 'trips/t1'), { 'roles.dave': 'editor', ...bump }));
    });

    it('viewer menghapus trip', async () => {
      await assertFails(deleteDoc(doc(db('dave'), 'trips/t1')));
    });

    it('editor mengubah memberIds', async () => {
      await assertFails(updateDoc(doc(db('carol'), 'trips/t1'), { memberIds: arrayUnion('erin'), 'roles.erin': 'viewer', ...bump }));
    });

    it('editor mengubah roles', async () => {
      await assertFails(updateDoc(doc(db('carol'), 'trips/t1'), { 'roles.dave': 'editor', ...bump }));
    });

    it('editor mengubah origin', async () => {
      await assertFails(updateDoc(doc(db('carol'), 'trips/t1'), { origin: { ...origin, title: 'Palsu' }, ...bump }));
    });

    it('editor mengubah fromId', async () => {
      await assertFails(updateDoc(doc(db('carol'), 'trips/t1'), { fromId: 'lain', ...bump }));
    });

    it('editor tanpa menaikkan version', async () => {
      await assertFails(updateDoc(doc(db('carol'), 'trips/t1'), { title: 'x', updatedAt: serverTimestamp() }));
    });

    it('pemilik mengubah origin yang sudah ada', async () => {
      await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { origin: { ...origin, title: 'Palsu' }, ...bump }));
    });

    it('pemilik menghapus origin yang sudah ada', async () => {
      await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { origin: deleteField(), ...bump }));
    });

    it('pemilik mengubah fromId yang sudah ada', async () => {
      await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { fromId: 'lain', ...bump }));
    });

    it('pemilik menambah anggota langsung', async () => {
      await assertFails(
        updateDoc(doc(db('alice'), 'trips/t1'), { memberIds: arrayUnion('erin'), 'roles.erin': 'viewer', 'memberInfo.erin': info('erin'), ...bump }),
      );
    });
  });

  describe('e. keluar', () => {
    beforeEach(() => seed((s) => setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', carol: 'editor', dave: 'viewer' }))));

    it('pemilik keluar lewat aturan keluar sendiri', async () => {
      const d = db('alice');
      await assertFails(writeBatch(d).update(doc(d, 'trips/t1'), leaveUpdate('alice')).commit());
    });

    it('anggota menghapus anggota lain', async () => {
      const d = db('carol');
      await assertFails(writeBatch(d).update(doc(d, 'trips/t1'), leaveUpdate('dave')).commit());
    });

    it('anggota keluar sambil mengubah isi', async () => {
      const d = db('dave');
      await assertFails(updateDoc(doc(d, 'trips/t1'), { ...leaveUpdate('dave'), title: 'x' }));
    });
  });

  describe('f. itinerary', () => {
    beforeEach(() =>
      seed(async (s) => {
        await setDoc(doc(s, 'itineraries/src1'), itineraryDoc('zara'));
        await setDoc(doc(s, 'itineraries/it2'), itineraryDoc('alice', { basedOn: credit }));
      }),
    );

    it('creator mengubah creatorId', async () => {
      await assertFails(updateDoc(doc(db('alice'), 'itineraries/it2'), { creatorId: 'mallory' }));
    });

    it('creator mengubah basedOn', async () => {
      await assertFails(updateDoc(doc(db('alice'), 'itineraries/it2'), { basedOn: { ...credit, title: 'Palsu' } }));
    });

    it('creator menghapus basedOn', async () => {
      await assertFails(updateDoc(doc(db('alice'), 'itineraries/it2'), { basedOn: deleteField() }));
    });

    it('basedOn dengan kunci tambahan', async () => {
      await assertFails(setDoc(doc(db('alice'), 'itineraries/it3'), itineraryDoc('alice', { basedOn: { ...credit, extra: 1 } })));
    });

    it('basedOn dengan creatorId palsu', async () => {
      await assertFails(setDoc(doc(db('alice'), 'itineraries/it3'), itineraryDoc('alice', { basedOn: { ...credit, creatorId: 'mallory' } })));
    });
  });
});

// ------------------------------------------------------------------ centang packing per anggota
// TripStore._checks (trip_store.dart): trips/{tripId}/packChecks/{uid} = { ids, updatedAt }.
describe('Centang packing (packChecks)', () => {
  const checks = (ids = ['p1']) => ({ ids, updatedAt: serverTimestamp() });
  const mine = (uid, tripId = 'trip1') => doc(db(uid), `trips/${tripId}/packChecks/${uid}`);

  beforeEach(() =>
    seed(async (s) => {
      await setDoc(doc(s, 'trips/trip1'), tripDoc({ alice: 'owner', bob: 'editor', vera: 'viewer' }));
      await setDoc(doc(s, 'trips/trip1/packChecks/alice'), { ids: ['p1'], updatedAt: Timestamp.now() });
      await setDoc(doc(s, 'trips/trip1/packChecks/vera'), { ids: ['p2'], updatedAt: Timestamp.now() });
      await setDoc(doc(s, 'trips/solo'), tripDoc({ alice: 'owner' }));
    }),
  );

  it('BOLEH: viewer mencentang miliknya sendiri', async () => {
    await assertSucceeds(setDoc(mine('vera'), checks(['p1', 'p3'])));
  });

  it('BOLEH: pemilik trip pribadi (tanpa anggota lain) mencentang', async () => {
    await assertSucceeds(setDoc(mine('alice', 'solo'), checks()));
  });

  it('BOLEH: anggota membaca centang anggota lain di trip yang sama', async () => {
    await assertSucceeds(getDoc(doc(db('bob'), 'trips/trip1/packChecks/vera')));
  });

  it('BOLEH: keluar dari trip dan menghapus centang sendiri dalam satu batch', async () => {
    const d = db('vera');
    const batch = writeBatch(d);
    batch.delete(doc(d, 'trips/trip1/packChecks/vera'));
    batch.update(doc(d, 'trips/trip1'), leaveUpdate('vera'));
    await assertSucceeds(batch.commit());
  });

  it('DITOLAK: menulis centang milik orang lain', async () => {
    await assertFails(setDoc(doc(db('vera'), 'trips/trip1/packChecks/alice'), checks()));
  });

  it('DITOLAK: menghapus centang milik orang lain (pemilik trip pun tidak)', async () => {
    await assertFails(deleteDoc(doc(db('alice'), 'trips/trip1/packChecks/vera')));
  });

  it('DITOLAK: bukan anggota membaca atau menulis', async () => {
    await assertFails(getDoc(doc(db('mallory'), 'trips/trip1/packChecks/alice')));
    await assertFails(setDoc(mine('mallory'), checks()));
  });

  it('DITOLAK: mantan anggota menulis, membaca, atau menghapus centangnya', async () => {
    await assertSucceeds(updateDoc(doc(db('vera'), 'trips/trip1'), leaveUpdate('vera')));
    await assertFails(setDoc(mine('vera'), checks()));
    await assertFails(getDoc(mine('vera')));
    await assertFails(deleteDoc(mine('vera')));
  });

  it('DITOLAK: trip sudah dihapus', async () => {
    await assertSucceeds(deleteDoc(doc(db('alice'), 'trips/trip1')));
    await assertFails(getDoc(mine('alice')));
    await assertFails(setDoc(mine('alice'), checks()));
  });

  it('DITOLAK: kunci tambahan atau ids bukan list', async () => {
    await assertFails(setDoc(mine('vera'), { ...checks(), done: true }));
    await assertFails(setDoc(mine('vera'), { ids: 'p1', updatedAt: serverTimestamp() }));
  });

  it('DITOLAK: viewer mengubah daftar barang di dokumen trip', async () => {
    await assertFails(
      updateDoc(doc(db('vera'), 'trips/trip1'), {
        packing: [{ name: 'Pakaian', items: [{ id: 'p1', name: 'Kaos kaki', done: false }] }],
        version: increment(1),
        updatedAt: serverTimestamp(),
      }),
    );
  });
});

// ------------------------------------------------------------------ split budget
// split_sync.dart / split.dart: trips/{tripId}/expenses, settlements, guests, splitMeta/legacy.
describe('Split budget', () => {
  const expense = (over = {}) => ({
    name: 'Makan',
    cat: 'makan',
    amount: 90000,
    day: 0,
    time: '12.00',
    receipt: null,
    paid: { alice: 90000 },
    shares: { alice: 30000, bob: 30000, vera: 30000 },
    mode: 'equal',
    names: { alice: 'Nama alice', bob: 'Nama bob', vera: 'Nama vera' },
    createdBy: 'alice',
    createdAt: 1,
    ...over,
  });
  const settlement = (from, to, status, createdBy, over = {}) => ({
    from,
    to,
    amount: 30000,
    at: 1,
    status,
    createdBy,
    names: { [from]: `Nama ${from}`, [to]: `Nama ${to}` },
    ...over,
  });
  const ref = (uid, path) => doc(db(uid), `trips/trip1/${path}`);

  beforeEach(() =>
    seed(async (s) => {
      await setDoc(doc(s, 'trips/trip1'), tripDoc({ alice: 'owner', bob: 'editor', vera: 'viewer', wawan: 'viewer' }));
      await setDoc(doc(s, 'trips/trip1/expenses/e1'), expense());
      await setDoc(doc(s, 'trips/trip1/guests/g1'), { name: 'Pak Sopir', createdBy: 'alice', createdAt: 1 });
      // vera berutang ke bob (menunggu), wawan ke tamu g1 (menunggu).
      await setDoc(doc(s, 'trips/trip1/settlements/p1'), settlement('vera', 'bob', 'pending', 'vera'));
      await setDoc(doc(s, 'trips/trip1/settlements/p2'), settlement('wawan', 'g1', 'pending', 'wawan'));
    }),
  );

  describe('baca', () => {
    it('BOLEH: semua anggota, termasuk viewer', async () => {
      await assertSucceeds(getDoc(ref('vera', 'expenses/e1')));
      await assertSucceeds(getDocs(collection(db('vera'), 'trips/trip1/settlements')));
      await assertSucceeds(getDoc(ref('bob', 'guests/g1')));
    });

    it('DITOLAK: bukan anggota', async () => {
      await assertFails(getDoc(ref('mallory', 'expenses/e1')));
      await assertFails(getDocs(collection(db('mallory'), 'trips/trip1/settlements')));
    });

    it('DITOLAK: mantan anggota (sudah keluar)', async () => {
      await assertSucceeds(updateDoc(doc(db('vera'), 'trips/trip1'), leaveUpdate('vera')));
      await assertFails(getDoc(ref('vera', 'expenses/e1')));
      await assertFails(getDoc(ref('vera', 'settlements/p1')));
    });
  });

  describe('pengeluaran dan peserta tambahan', () => {
    it('BOLEH: pemilik dan editor membuat, mengubah, menghapus', async () => {
      await assertSucceeds(setDoc(ref('alice', 'expenses/e2'), expense({ createdBy: 'alice' })));
      await assertSucceeds(updateDoc(ref('bob', 'expenses/e1'), { amount: 60000, paid: { bob: 60000 }, shares: { bob: 60000 } }));
      await assertSucceeds(deleteDoc(ref('bob', 'expenses/e1')));
      await assertSucceeds(setDoc(ref('bob', 'guests/g2'), { name: 'Teman', createdBy: 'bob', createdAt: 2 }));
      await assertSucceeds(deleteDoc(ref('alice', 'guests/g1')));
    });

    it('DITOLAK: viewer menulis pengeluaran atau peserta tambahan', async () => {
      await assertFails(setDoc(ref('vera', 'expenses/e2'), expense({ createdBy: 'vera' })));
      await assertFails(updateDoc(ref('vera', 'expenses/e1'), { amount: 1 }));
      await assertFails(deleteDoc(ref('vera', 'expenses/e1')));
      await assertFails(setDoc(ref('vera', 'guests/g2'), { name: 'Teman', createdBy: 'vera', createdAt: 2 }));
    });

    it('DITOLAK: bukan anggota menulis', async () => {
      await assertFails(setDoc(ref('mallory', 'expenses/e2'), expense()));
    });

    it('DITOLAK: bentuk salah (nominal pecahan/nol, kunci tambahan, tanpa pembayar)', async () => {
      await assertFails(setDoc(ref('alice', 'expenses/e2'), expense({ amount: 1000.5 })));
      await assertFails(setDoc(ref('alice', 'expenses/e2'), expense({ amount: 0 })));
      await assertFails(setDoc(ref('alice', 'expenses/e2'), expense({ by: 'Alice' })));
      await assertFails(setDoc(ref('alice', 'expenses/e2'), expense({ paid: {} })));
    });

    it('tanda pemindahan data lama: hanya pemilik/editor', async () => {
      const mark = { ids: ['e1'], settled: true, by: 'bob', at: 1 };
      await assertFails(setDoc(ref('vera', 'splitMeta/legacy'), mark));
      await assertSucceeds(setDoc(ref('bob', 'splitMeta/legacy'), mark));
      await assertSucceeds(getDoc(ref('vera', 'splitMeta/legacy')));
    });

    it('tidak menaikkan version trip', async () => {
      await assertSucceeds(setDoc(ref('alice', 'expenses/e2'), expense()));
      const t = (await getDoc(doc(db('alice'), 'trips/trip1'))).data();
      assert.equal(t.version, 3);
    });
  });

  describe('pelunasan', () => {
    it('BOLEH: pemilik/editor mencatat langsung dikonfirmasi, mengubah, dan menghapus apa pun', async () => {
      await assertSucceeds(setDoc(ref('bob', 'settlements/s1'), settlement('vera', 'alice', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 })));
      await assertSucceeds(updateDoc(ref('alice', 'settlements/p2'), { status: 'confirmed', decidedBy: 'alice', decidedAt: 2 }));
      await assertSucceeds(updateDoc(ref('alice', 'settlements/s1'), { amount: 10000 }));
      await assertSucceeds(deleteDoc(ref('bob', 'settlements/s1')));
    });

    it('BOLEH: yang berutang (viewer) membuat catatan menunggu atas namanya', async () => {
      await assertSucceeds(setDoc(ref('vera', 'settlements/s2'), settlement('vera', 'alice', 'pending', 'vera')));
    });

    it('DITOLAK: yang berutang membuat catatan dikonfirmasi, atas nama orang lain, atau dengan keputusan', async () => {
      await assertFails(setDoc(ref('vera', 'settlements/s2'), settlement('vera', 'alice', 'confirmed', 'vera')));
      await assertFails(setDoc(ref('vera', 'settlements/s2'), settlement('wawan', 'alice', 'pending', 'vera')));
      await assertFails(setDoc(ref('vera', 'settlements/s2'), settlement('vera', 'alice', 'pending', 'alice')));
      await assertFails(setDoc(ref('vera', 'settlements/s2'), settlement('vera', 'alice', 'pending', 'vera', { decidedBy: 'vera' })));
    });

    it('BOLEH: penerima (viewer pun) mengonfirmasi atau menolak catatan untuknya', async () => {
      await seed((s) => setDoc(doc(s, 'trips/trip1/settlements/p3'), settlement('bob', 'wawan', 'pending', 'bob')));
      await assertSucceeds(updateDoc(ref('bob', 'settlements/p1'), { status: 'rejected', decidedBy: 'bob', decidedAt: 2 }));
      await assertSucceeds(updateDoc(ref('wawan', 'settlements/p3'), { status: 'confirmed', decidedBy: 'wawan', decidedAt: 2 }));
    });

    it('DITOLAK: penerima mengubah nominal, mengubah yang sudah diputuskan, atau memakai nama orang lain', async () => {
      await seed((s) => setDoc(doc(s, 'trips/trip1/settlements/p3'), settlement('bob', 'wawan', 'pending', 'bob')));
      await assertFails(updateDoc(ref('wawan', 'settlements/p3'), { status: 'confirmed', decidedBy: 'wawan', amount: 1 }));
      await assertFails(updateDoc(ref('wawan', 'settlements/p3'), { status: 'confirmed', decidedBy: 'alice' }));
      await seed((s) => setDoc(doc(s, 'trips/trip1/settlements/p4'), settlement('bob', 'wawan', 'rejected', 'bob')));
      await assertFails(updateDoc(ref('wawan', 'settlements/p4'), { status: 'confirmed', decidedBy: 'wawan' }));
    });

    it('DITOLAK: yang berutang mengonfirmasi sendiri, viewer lain, atau penerima peserta tambahan (hanya pemilik/editor)', async () => {
      await assertFails(updateDoc(ref('vera', 'settlements/p1'), { status: 'confirmed', decidedBy: 'vera' }));
      await assertFails(updateDoc(ref('wawan', 'settlements/p1'), { status: 'confirmed', decidedBy: 'wawan' }));
      await assertFails(updateDoc(ref('wawan', 'settlements/p2'), { status: 'confirmed', decidedBy: 'wawan' }));
      await assertFails(deleteDoc(ref('vera', 'settlements/p1')));
    });

    it('DITOLAK: editor mengonfirmasi utangnya sendiri ke anggota (buat atau ubah status)', async () => {
      await assertFails(setDoc(ref('bob', 'settlements/s3'), settlement('bob', 'alice', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 })));
      await assertSucceeds(setDoc(ref('bob', 'settlements/s3'), settlement('bob', 'alice', 'pending', 'bob')));
      await assertFails(updateDoc(ref('bob', 'settlements/s3'), { status: 'confirmed', decidedBy: 'bob', decidedAt: 2 }));
      // Pemilik pun tidak untuk utangnya sendiri.
      await assertFails(setDoc(ref('alice', 'settlements/s4'), settlement('alice', 'bob', 'confirmed', 'alice')));
    });

    it('BOLEH: editor mengonfirmasi utangnya sendiri ke peserta tambahan', async () => {
      await assertSucceeds(setDoc(ref('bob', 'settlements/s3'), settlement('bob', 'g1', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 })));
    });

    // Orang yang sudah bukan anggota (keluar, dikeluarkan, atau akunnya dihapus) tidak bisa mengonfirmasi:
    // diperlakukan seperti peserta tambahan.
    it('BOLEH: pemilik/editor mengonfirmasi utangnya sendiri ke orang yang sudah bukan anggota', async () => {
      // 'zed': disebut di catatan, tidak ada di memberIds dan bukan peserta tambahan (akun dihapus).
      await assertSucceeds(setDoc(ref('bob', 'settlements/s3'), settlement('bob', 'zed', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 })));
      await assertSucceeds(setDoc(ref('alice', 'settlements/s4'), settlement('alice', 'zed', 'confirmed', 'alice', { decidedBy: 'alice', decidedAt: 1 })));
      // Utang bob ke vera yang menunggu: selama vera anggota, bob tidak boleh; setelah vera keluar, boleh.
      await seed((s) => setDoc(doc(s, 'trips/trip1/settlements/p6'), settlement('bob', 'vera', 'pending', 'bob')));
      await assertFails(updateDoc(ref('bob', 'settlements/p6'), { status: 'confirmed', decidedBy: 'bob', decidedAt: 2 }));
      await assertSucceeds(updateDoc(doc(db('vera'), 'trips/trip1'), leaveUpdate('vera')));
      await assertSucceeds(updateDoc(ref('bob', 'settlements/p6'), { status: 'confirmed', decidedBy: 'bob', decidedAt: 2 }));
      await assertSucceeds(setDoc(ref('bob', 'settlements/s5'), settlement('bob', 'vera', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 })));
    });

    it('DITOLAK: viewer (bukan pemilik/editor) mengonfirmasi utangnya ke orang yang sudah bukan anggota', async () => {
      await assertFails(setDoc(ref('vera', 'settlements/s3'), settlement('vera', 'zed', 'confirmed', 'vera', { decidedBy: 'vera', decidedAt: 1 })));
    });

    // AppState.linkGuestToMember / linkGuest: satu batch.
    it('BOLEH: "Hubungkan ke anggota" (pengeluaran, pelunasan, hapus peserta) lalu anggota itu mengonfirmasi', async () => {
      await seed(async (s) => {
        await setDoc(doc(s, 'trips/trip1/expenses/e2'), expense({ paid: { g1: 90000 }, shares: { g1: 30000, alice: 30000, bob: 30000 }, names: { g1: 'Pak Sopir', alice: 'Nama alice', bob: 'Nama bob' } }));
      });
      const d = db('bob');
      const r = (p) => doc(d, `trips/trip1/${p}`);
      const b = writeBatch(d);
      b.set(r('expenses/e2'), expense({ paid: { alice: 90000 }, shares: { alice: 60000, bob: 30000 }, mode: 'custom', names: { alice: 'Nama alice', bob: 'Nama bob' } }));
      b.set(r('settlements/p2'), settlement('wawan', 'alice', 'pending', 'wawan'));
      b.delete(r('guests/g1'));
      await assertSucceeds(b.commit());
      // Pelunasan yang dulu ke peserta tambahan: sekarang dikonfirmasi anggota itu sendiri.
      await assertSucceeds(updateDoc(ref('alice', 'settlements/p2'), { status: 'confirmed', decidedBy: 'alice', decidedAt: 2 }));
      // Dan anggota itu bisa "Saya sudah transfer" atas utangnya.
      await assertSucceeds(setDoc(ref('alice', 'settlements/s9'), settlement('alice', 'bob', 'pending', 'alice')));
    });

    it('Hubungkan ke anggota: pelunasan yang jadi utang si penghubung ke anggota harus kembali menunggu', async () => {
      // bob sudah membayar peserta tambahan g1 (dikonfirmasi, boleh). g1 ternyata alice.
      await seed((s) => setDoc(doc(s, 'trips/trip1/settlements/c1'), settlement('bob', 'g1', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 })));
      const d = db('bob');
      const r = (p) => doc(d, `trips/trip1/${p}`);
      const asIs = writeBatch(d);
      asIs.set(r('settlements/c1'), settlement('bob', 'alice', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 }));
      asIs.delete(r('guests/g1'));
      await assertFails(asIs.commit());
      const reopened = writeBatch(d);
      reopened.set(r('settlements/c1'), settlement('bob', 'alice', 'pending', 'bob'));
      reopened.delete(r('guests/g1'));
      await assertSucceeds(reopened.commit());
      await assertSucceeds(updateDoc(ref('alice', 'settlements/c1'), { status: 'confirmed', decidedBy: 'alice', decidedAt: 2 }));
    });

    it('DITOLAK: viewer menghubungkan peserta tambahan', async () => {
      const d = db('vera');
      const b = writeBatch(d);
      b.set(doc(d, 'trips/trip1/settlements/p2'), settlement('wawan', 'vera', 'pending', 'wawan'));
      b.delete(doc(d, 'trips/trip1/guests/g1'));
      await assertFails(b.commit());
    });

    // AppState.linkToMember: akun dihapus / mantan anggota (uid lama, tidak ada di memberIds) dipindah ke akun
    // anggota saat ini, satu batch, tanpa dokumen peserta tambahan. 'zed' = akun dihapus, 'wawan' = akun barunya.
    describe('Hubungkan akun dihapus / mantan anggota ke anggota', () => {
      beforeEach(() =>
        seed(async (s) => {
          await setDoc(doc(s, 'trips/trip1/expenses/e3'), expense({ amount: 60000, paid: { zed: 60000 }, shares: { zed: 30000, wawan: 30000 }, names: { zed: 'Budi', wawan: 'Budi Santoso' } }));
          await setDoc(doc(s, 'trips/trip1/settlements/d1'), settlement('vera', 'zed', 'pending', 'vera'));
          await setDoc(doc(s, 'trips/trip1/settlements/d2'), settlement('zed', 'wawan', 'confirmed', 'alice', { decidedBy: 'alice', decidedAt: 1 }));
          await setDoc(doc(s, 'trips/trip1/settlements/d3'), settlement('bob', 'zed', 'confirmed', 'bob', { decidedBy: 'bob', decidedAt: 1 }));
        }),
      );
      // Batch pemindahan oleh [uid]; [d3Status]: status pelunasan bob -> zed setelah jadi bob -> wawan.
      const linkBatch = (uid, d3Status) => {
        const d = db(uid);
        const r = (p) => doc(d, `trips/trip1/${p}`);
        const b = writeBatch(d);
        b.set(r('expenses/e3'), expense({ amount: 60000, paid: { wawan: 60000 }, shares: { wawan: 60000 }, mode: 'custom', names: { wawan: 'Budi Santoso' } }));
        b.set(r('settlements/d1'), settlement('vera', 'wawan', 'pending', 'vera'));
        b.delete(r('settlements/d2'));
        b.set(r('settlements/d3'), settlement('bob', 'wawan', d3Status, 'bob', d3Status === 'confirmed' ? { decidedBy: 'bob', decidedAt: 1 } : {}));
        return b;
      };

      it('BOLEH: editor memindah; akun baru mengonfirmasi dan "Saya sudah transfer"', async () => {
        await assertSucceeds(linkBatch('bob', 'pending').commit());
        await assertSucceeds(updateDoc(ref('wawan', 'settlements/d1'), { status: 'confirmed', decidedBy: 'wawan', decidedAt: 2 }));
        await assertSucceeds(updateDoc(ref('wawan', 'settlements/d3'), { status: 'confirmed', decidedBy: 'wawan', decidedAt: 2 }));
        await assertSucceeds(setDoc(ref('wawan', 'settlements/s9'), settlement('wawan', 'alice', 'pending', 'wawan')));
      });

      it('DITOLAK: editor membiarkan utangnya sendiri ke akun baru tetap dikonfirmasi', async () => {
        await assertFails(linkBatch('bob', 'confirmed').commit());
      });

      it('BOLEH: pemilik memindah (utang bob bukan utangnya sendiri)', async () => {
        await assertSucceeds(linkBatch('alice', 'confirmed').commit());
      });

      it('BOLEH: mantan anggota dipindah ke anggota', async () => {
        await assertSucceeds(updateDoc(doc(db('vera'), 'trips/trip1'), leaveUpdate('vera')));
        const d = db('bob');
        const b = writeBatch(d);
        b.set(doc(d, 'trips/trip1/expenses/e1'), expense({ shares: { alice: 30000, bob: 30000, wawan: 30000 }, mode: 'custom', names: { alice: 'Nama alice', bob: 'Nama bob', wawan: 'Nama wawan' } }));
        b.set(doc(d, 'trips/trip1/settlements/p1'), settlement('wawan', 'bob', 'pending', 'vera'));
        await assertSucceeds(b.commit());
      });

      it('DITOLAK: viewer (termasuk akun baru itu sendiri), bukan anggota, dan mantan anggota', async () => {
        await assertFails(linkBatch('wawan', 'pending').commit());
        await assertFails(linkBatch('vera', 'pending').commit());
        await assertFails(linkBatch('mallory', 'pending').commit());
        await assertSucceeds(updateDoc(doc(db('bob'), 'trips/trip1'), leaveUpdate('bob')));
        await assertFails(linkBatch('bob', 'pending').commit());
      });
    });

    it('BOLEH: pemilik mengonfirmasi klaim editor; editor menerima konfirmasi dari penerimanya', async () => {
      await assertSucceeds(setDoc(ref('bob', 'settlements/s3'), settlement('bob', 'vera', 'pending', 'bob')));
      await assertSucceeds(updateDoc(ref('alice', 'settlements/s3'), { status: 'confirmed', decidedBy: 'alice', decidedAt: 2 }));
      await assertSucceeds(setDoc(ref('bob', 'settlements/s4'), settlement('bob', 'vera', 'pending', 'bob')));
      await assertSucceeds(updateDoc(ref('vera', 'settlements/s4'), { status: 'confirmed', decidedBy: 'vera', decidedAt: 2 }));
    });

    it('DITOLAK: anggota disamarkan sebagai peserta tambahan (id peserta = uid anggota)', async () => {
      await assertFails(setDoc(ref('bob', 'guests/alice'), { name: 'Alice', createdBy: 'bob', createdAt: 1 }));
    });

    it('klaim viewer: names hanya boleh berisi kunci from dan to (atau tidak ada)', async () => {
      await assertSucceeds(setDoc(ref('vera', 'settlements/s5'), settlement('vera', 'alice', 'pending', 'vera')));
      const { names, ...noNames } = settlement('vera', 'alice', 'pending', 'vera');
      assert.ok(names);
      await assertSucceeds(setDoc(ref('vera', 'settlements/s6'), noNames));
      await assertSucceeds(setDoc(ref('vera', 'settlements/s7'), settlement('vera', 'alice', 'pending', 'vera', { names: { vera: 'Vera' } })));
      await assertFails(setDoc(ref('vera', 'settlements/s8'), settlement('vera', 'alice', 'pending', 'vera', { names: { vera: 'Vera', alice: 'Alice', bob: 'Penipu' } })));
      await assertFails(setDoc(ref('vera', 'settlements/s9'), settlement('vera', 'alice', 'pending', 'vera', { names: { bob: 'Penipu' } })));
    });

    it('DITOLAK: bukan anggota dan mantan anggota', async () => {
      await seed((s) => setDoc(doc(s, 'trips/trip1/settlements/p5'), settlement('bob', 'vera', 'pending', 'bob')));
      await assertFails(setDoc(ref('mallory', 'settlements/s9'), settlement('mallory', 'alice', 'pending', 'mallory')));
      await assertSucceeds(updateDoc(doc(db('vera'), 'trips/trip1'), leaveUpdate('vera')));
      await assertFails(setDoc(ref('vera', 'settlements/s9'), settlement('vera', 'alice', 'pending', 'vera')));
      await assertFails(updateDoc(ref('vera', 'settlements/p5'), { status: 'confirmed', decidedBy: 'vera', decidedAt: 2 }));
    });

    it('DITOLAK: trip sudah dihapus', async () => {
      await assertSucceeds(deleteDoc(doc(db('alice'), 'trips/trip1')));
      await assertFails(getDoc(ref('alice', 'settlements/p1')));
      await assertFails(setDoc(ref('alice', 'expenses/e9'), expense()));
    });
  });
});


// ============================================================ PINDAH PEMILIK DAN AKUN DIHAPUS

// TripStore.transferOwner / AccountDeletion: data anggota lengkap ditulis ulang, version +1.
// leave = true: pemilik lama ikut keluar (hapus akun); selain itu jadi editor ("Jadikan pemilik").
function transferUpdate(trip, from, to, { leave = false } = {}) {
  const ids = [to, ...trip.memberIds.filter((u) => u !== to && !(leave && u === from))];
  const roles = { ...trip.roles, [to]: 'owner' };
  const memberInfo = { ...trip.memberInfo };
  if (leave) {
    delete roles[from];
    delete memberInfo[from];
  } else {
    roles[from] = 'editor';
  }
  return { ownerId: to, memberIds: ids, roles, memberInfo, version: trip.version + 1, updatedAt: serverTimestamp() };
}

describe('Pindah pemilik trip', () => {
  const trip = tripDoc({ alice: 'owner', bob: 'editor', vera: 'viewer' });
  beforeEach(() => seed((s) => setDoc(doc(s, 'trips/t1'), trip)));

  it('BOLEH: pemilik menjadikan anggota lain pemilik (pemilik lama jadi editor)', async () => {
    await assertSucceeds(updateDoc(doc(db('alice'), 'trips/t1'), transferUpdate(trip, 'alice', 'vera')));
    const after = (await getDoc(doc(db('vera'), 'trips/t1'))).data();
    assert.equal(after.ownerId, 'vera');
    assert.deepEqual(after.memberIds, ['vera', 'alice', 'bob']);
    assert.equal(after.roles.alice, 'editor');
  });

  it('BOLEH: pemilik yang menghapus akun memindahkan trip lalu ikut keluar dalam satu tulisan', async () => {
    await assertSucceeds(updateDoc(doc(db('alice'), 'trips/t1'), transferUpdate(trip, 'alice', 'bob', { leave: true })));
    await assertFails(getDoc(doc(db('alice'), 'trips/t1')));
  });

  it('BOLEH: bentuk tulisan Dart (TripStore.transferOwner dan AccountDeletion, per kunci roles)', async () => {
    // TripStore.transferOwner: pemilik lama jadi editor.
    await assertSucceeds(
      updateDoc(doc(db('alice'), 'trips/t1'), {
        ownerId: 'vera',
        memberIds: ['vera', 'alice', 'bob'],
        'roles.alice': 'editor',
        'roles.vera': 'owner',
        version: trip.version + 1,
        updatedAt: serverTimestamp(),
      }),
    );
    // AccountDeletion: pemilik (sekarang vera) menghapus akun, trip pindah ke editor paling lama (alice, sebelum bob).
    await assertSucceeds(
      updateDoc(doc(db('vera'), 'trips/t1'), {
        ownerId: 'alice',
        memberIds: ['alice', 'bob'],
        'roles.vera': deleteField(),
        'roles.alice': 'owner',
        'memberInfo.vera': deleteField(),
        version: trip.version + 2,
        updatedAt: serverTimestamp(),
      }),
    );
  });

  it('DITOLAK: editor memindahkan pemilik (ke dirinya atau anggota lain)', async () => {
    await assertFails(updateDoc(doc(db('bob'), 'trips/t1'), transferUpdate(trip, 'alice', 'bob')));
    await assertFails(updateDoc(doc(db('bob'), 'trips/t1'), transferUpdate(trip, 'alice', 'vera')));
  });

  it('DITOLAK: viewer memindahkan pemilik', async () => {
    await assertFails(updateDoc(doc(db('vera'), 'trips/t1'), transferUpdate(trip, 'alice', 'vera')));
  });

  it('DITOLAK: ke akun yang bukan anggota', async () => {
    const t = transferUpdate(trip, 'alice', 'bob');
    await assertFails(
      updateDoc(doc(db('alice'), 'trips/t1'), {
        ...t,
        ownerId: 'mallory',
        memberIds: ['mallory', 'alice', 'bob', 'vera'],
        roles: { mallory: 'owner', alice: 'editor', bob: 'editor', vera: 'viewer' },
      }),
    );
  });

  it('DITOLAK: version tidak naik, peran lain ikut diubah, atau isi trip ikut diubah', async () => {
    const t = transferUpdate(trip, 'alice', 'bob');
    await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { ...t, version: trip.version }));
    await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { ...t, roles: { ...t.roles, vera: 'editor' } }));
    await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { ...t, title: 'Diganti' }));
    // Pemilik lama tetap anggota tapi tidak jadi editor.
    await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { ...t, roles: { ...t.roles, alice: 'viewer' } }));
  });

  it('DITOLAK: pemilik biasa tidak bisa mengganti ownerId lewat update isi', async () => {
    await assertFails(updateDoc(doc(db('alice'), 'trips/t1'), { ...changes('Baru'), ownerId: 'bob', version: increment(1), updatedAt: serverTimestamp() }));
  });
});

// ------------------------------------------------------------------ hapus trip
// TripStore.deleteTrip (trip_store.dart): subkoleksi split, centang sendiri, dan dokumen trip dalam satu batch
// (rules membaca keanggotaan dari dokumen trip SEBELUM batch), lalu undangan satu per satu. Rules tidak diubah.
describe('Hapus trip (pemilik)', () => {
  const split = ['expenses/e1', 'settlements/s1', 'guests/g1', 'splitMeta/legacy'];
  beforeEach(() =>
    seed(async (s) => {
      await setDoc(doc(s, 'trips/t1'), tripDoc({ alice: 'owner', bob: 'editor', vera: 'viewer' }));
      for (const p of split) await setDoc(doc(s, `trips/t1/${p}`), { x: 1 });
      await setDoc(doc(s, 'trips/t1/packChecks/alice'), { ids: ['p1'], updatedAt: Timestamp.now() });
      await setDoc(doc(s, 'trips/t1/packChecks/vera'), { ids: ['p2'], updatedAt: Timestamp.now() });
      await setDoc(doc(s, 'invites/t1_carol'), seededInvite('t1', 'carol', 'editor', 'pending'));
      // Dikirim pemilik sebelumnya (trip pernah dipindahkan).
      await setDoc(doc(s, 'invites/t1_dave'), { ...seededInvite('t1', 'dave', 'viewer', 'pending'), fromUid: 'mantan' });
    }),
  );

  it('BOLEH: subkoleksi split, centang sendiri, dan dokumen trip dalam satu batch, lalu undangannya', async () => {
    const d = db('alice');
    const b = writeBatch(d);
    for (const p of split) b.delete(doc(d, `trips/t1/${p}`));
    b.delete(doc(d, 'trips/t1/packChecks/alice'));
    b.delete(doc(d, 'trips/t1'));
    await assertSucceeds(b.commit());
    await assertSucceeds(deleteDoc(doc(d, 'invites/t1_carol')));
  });

  it('BOLEH: pemilik membaca undangan trip yang dikirimnya (query tripId + fromUid)', async () => {
    const d = db('alice');
    await assertSucceeds(getDocs(query(collection(d, 'invites'), where('tripId', '==', 't1'), where('fromUid', '==', 'alice'))));
  });

  it('BOLEH: setelah trip dihapus, anggota membaca dokumennya dan mendapat "tidak ada" (bukan ditolak)', async () => {
    await seed((s) => deleteDoc(doc(s, 'trips/t1')));
    const snap = await assertSucceeds(getDoc(doc(db('bob'), 'trips/t1')));
    assert.equal(snap.exists(), false);
  });

  it('DITOLAK (tertinggal): centang anggota lain dan undangan dari pemilik sebelumnya', async () => {
    const d = db('alice');
    await assertFails(deleteDoc(doc(d, 'trips/t1/packChecks/vera')));
    await assertFails(deleteDoc(doc(d, 'invites/t1_dave')));
  });

  it('DITOLAK: batch trip berisi undangan yang sudah tidak ada (karena itu undangan tidak ikut batch)', async () => {
    const d = db('alice');
    const b = writeBatch(d);
    b.delete(doc(d, 'invites/t1_tidakada'));
    b.delete(doc(d, 'trips/t1'));
    await assertFails(b.commit());
  });

  it('DITOLAK: editor menghapus trip beserta subkoleksinya', async () => {
    const d = db('bob');
    const b = writeBatch(d);
    b.delete(doc(d, 'trips/t1/expenses/e1'));
    b.delete(doc(d, 'trips/t1'));
    await assertFails(b.commit());
  });
});

describe('Akun dihapus', () => {
  const deletedProfile = { name: 'Budi', bio: '', deleted: true, deletedAt: serverTimestamp() };

  it('BOLEH: tandai profil dihapus + lepas username dalam satu transaksi (users.handle dihapus)', async () => {
    await seed(async (s) => {
      await setDoc(doc(s, 'users/budi'), usersDoc('@budi'));
      await setDoc(doc(s, 'profiles/budi'), { ...profileDoc('@budi'), photo: 'https://res.cloudinary.com/x/a.jpg' });
      await setDoc(doc(s, 'handles/budi'), { uid: 'budi' });
    });
    const d = db('budi');
    await assertSucceeds(
      runTransaction(d, async (tx) => {
        await tx.get(doc(d, 'handles/budi'));
        tx.set(doc(d, 'users/budi'), { handle: deleteField(), deleting: true }, { merge: true });
        tx.delete(doc(d, 'handles/budi'));
        tx.set(doc(d, 'profiles/budi'), deletedProfile);
      }),
    );
    // Bersihkan data privat lalu users/{uid}.
    await assertSucceeds(deleteDoc(doc(d, 'users/budi')));
  });

  it('DITOLAK: profil dihapus masih memuat username, foto, atau bio; tanda dihapus dicabut', async () => {
    await seed((s) => setDoc(doc(s, 'profiles/budi'), { name: 'Budi', bio: '', deleted: true }));
    const d = db('budi');
    await assertFails(setDoc(doc(d, 'profiles/budi'), { ...deletedProfile, handle: '@budi', handleLower: '@budi' }));
    await assertFails(setDoc(doc(d, 'profiles/budi'), { ...deletedProfile, photo: 'https://res.cloudinary.com/x/a.jpg' }));
    await assertFails(setDoc(doc(d, 'profiles/budi'), { ...deletedProfile, bio: 'halo' }));
    await assertFails(setDoc(doc(d, 'profiles/budi'), profileDoc('@budi')));
  });

  it('foto profil: hanya alamat Cloudinary', async () => {
    const d = db('budi');
    await assertSucceeds(setDoc(doc(d, 'profiles/budi'), { ...profileDoc('@budi'), photo: 'https://res.cloudinary.com/x/a.jpg' }));
    await assertFails(setDoc(doc(d, 'profiles/budi'), { ...profileDoc('@budi'), photo: 'data:image/png;base64,AAAA' }));
  });

  describe('akun dihapus tidak bisa diikuti, diajak berteman, di-chat, atau diundang', () => {
    beforeEach(() =>
      seed(async (s) => {
        await setDoc(doc(s, 'profiles/budi'), { name: 'Budi', bio: '', deleted: true });
        await setDoc(doc(s, 'profiles/carol'), profileDoc('@carol'));
        await setDoc(doc(s, 'trips/t1'), tripDoc());
        // Pertemanan lama yang belum sempat dihapus.
        await setDoc(doc(s, 'friendships/alice_budi'), { members: ['alice', 'budi'] });
        await setDoc(doc(s, 'friendships/alice_carol'), { members: ['alice', 'carol'] });
        await setDoc(doc(s, 'friendRequests/budi_alice'), { from: 'budi', to: 'alice', fromName: 'Budi', fromHandle: '', at: Timestamp.now() });
      }),
    );

    it('DITOLAK: ikuti akun dihapus', async () => {
      const d = db('alice');
      const b = writeBatch(d);
      b.set(doc(d, 'users/alice/following/budi'), { name: 'Budi', handle: '', createdAt: serverTimestamp() });
      b.set(doc(d, 'users/budi/followers/alice'), { name: 'Alice', handle: '@alice', createdAt: serverTimestamp() });
      await assertFails(b.commit());
      await assertFails(setDoc(doc(d, 'users/alice/following/budi'), { name: 'Budi' }));
      await assertFails(setDoc(doc(d, 'users/budi/followers/alice'), { name: 'Alice' }));
    });

    it('BOLEH: berhenti mengikuti akun dihapus; ikuti akun biasa tetap bisa', async () => {
      await seed(async (s) => {
        await setDoc(doc(s, 'users/alice/following/budi'), { name: 'Budi' });
        await setDoc(doc(s, 'users/budi/followers/alice'), { name: 'Alice' });
      });
      const d = db('alice');
      await assertSucceeds(deleteDoc(doc(d, 'users/alice/following/budi')));
      await assertSucceeds(deleteDoc(doc(d, 'users/budi/followers/alice')));
      await assertSucceeds(setDoc(doc(d, 'users/alice/following/carol'), { name: 'Carol' }));
    });

    it('DITOLAK: kirim permintaan pertemanan ke akun dihapus', async () => {
      await assertFails(
        setDoc(doc(db('alice'), 'friendRequests/alice_budi'), { from: 'alice', to: 'budi', fromName: 'Alice', fromHandle: '@alice', at: serverTimestamp() }),
      );
      await assertSucceeds(
        setDoc(doc(db('alice'), 'friendRequests/alice_carol'), { from: 'alice', to: 'carol', fromName: 'Alice', fromHandle: '@alice', at: serverTimestamp() }),
      );
    });

    it('DITOLAK: menerima permintaan lama dari akun dihapus', async () => {
      await seed((s) => deleteDoc(doc(s, 'friendships/alice_budi')));
      await assertFails(setDoc(doc(db('alice'), 'friendships/alice_budi'), { members: ['alice', 'budi'], since: serverTimestamp() }));
    });

    it('DITOLAK: chat ke akun dihapus', async () => {
      const msg = { from: 'alice', text: 'halo', at: serverTimestamp() };
      await assertFails(setDoc(doc(db('alice'), 'chats/alice_budi/messages/m1'), msg));
      await assertSucceeds(setDoc(doc(db('alice'), 'chats/alice_carol/messages/m1'), msg));
    });

    it('DITOLAK: undang akun dihapus ke trip', async () => {
      await assertFails(setDoc(doc(db('alice'), 'invites/t1_budi'), inviteDoc('t1', 'budi')));
      await assertSucceeds(setDoc(doc(db('alice'), 'invites/t1_carol'), inviteDoc('t1', 'carol')));
    });
  });
});

// ------------------------------------------------------------------ itinerary berbayar
// data_service.dart: publish/updateItinerary menulis itineraries/{id} (Hari 1 saja) dan
// itineraries/{id}/paid/full (jadwal lengkap) dalam satu batch. Akses pembeli:
// users/{uid}/unlocked/{id}, hanya ditulis backend (api/notify.js).
describe('Itinerary berbayar', () => {
  const paidDoc = (creatorId, price = 25000) => itineraryDoc(creatorId, { price, lockedStops: [0, 2, 3], estimate: 300000, places: 7 });
  const fullPlan = { plan: [{ stops: [] }, { stops: [] }, { stops: [] }] };
  const order = (extra = {}) => ({
    trxId: 'TRX-1',
    buyerId: 'budi',
    kind: 'itinerary',
    itineraryId: 'paid1',
    placeName: 'Toba versi saya',
    city: 'Sumatera Utara',
    photo: null,
    items: [{ offerId: 'itinerary-paid1', name: 'Akses itinerary', price: 25000, unit: 'akses', qty: 1 }],
    amount: 25000,
    method: 'Midtrans',
    status: 'pending',
    gateway: 'midtrans',
    date: Timestamp.now(),
    ...extra,
  });

  beforeEach(() =>
    seed(async (s) => {
      await setDoc(doc(s, 'itineraries/paid1'), paidDoc('zara'));
      await setDoc(doc(s, 'itineraries/paid1/paid/full'), fullPlan);
    }),
  );

  it('creator menerbitkan itinerary berbayar bersama jadwal lengkap (satu batch)', async () => {
    const d = db('alice');
    const b = writeBatch(d);
    b.set(doc(d, 'itineraries/p2'), paidDoc('alice', 15000));
    b.set(doc(d, 'itineraries/p2/paid/full'), fullPlan);
    await assertSucceeds(b.commit());
  });

  it('harga di bawah Rp5.000 atau bukan bilangan bulat ditolak', async () => {
    await assertFails(setDoc(doc(db('alice'), 'itineraries/p3'), paidDoc('alice', 1000)));
    await assertFails(setDoc(doc(db('alice'), 'itineraries/p3'), paidDoc('alice', 12500.5)));
  });

  it('jadwal lengkap: dibaca creator dan pembeli, ditolak untuk akun lain dan tamu', async () => {
    await seed((s) => setDoc(doc(s, 'users/budi/unlocked/paid1'), { orderId: 'o1', amount: 25000 }));
    await assertSucceeds(getDoc(doc(db('zara'), 'itineraries/paid1/paid/full')));
    await assertSucceeds(getDoc(doc(db('budi'), 'itineraries/paid1/paid/full')));
    await assertFails(getDoc(doc(db('mallory'), 'itineraries/paid1/paid/full')));
    await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'itineraries/paid1/paid/full')));
  });

  it('akun lain tidak bisa menulis jadwal lengkap atau membuka akses sendiri', async () => {
    await assertFails(setDoc(doc(db('mallory'), 'itineraries/paid1/paid/full'), fullPlan));
    await assertFails(setDoc(doc(db('mallory'), 'users/mallory/unlocked/paid1'), { orderId: 'palsu' }));
    await assertSucceeds(getDoc(doc(db('budi'), 'users/budi/unlocked/paid1')));
    await assertFails(getDoc(doc(db('mallory'), 'users/budi/unlocked/paid1')));
  });

  it('creator mengubah harga dan jadwal lengkap; menjadikannya gratis menghapus paid/full', async () => {
    const d = db('zara');
    const b = writeBatch(d);
    b.update(doc(d, 'itineraries/paid1'), { price: 30000 });
    b.set(doc(d, 'itineraries/paid1/paid/full'), fullPlan);
    await assertSucceeds(b.commit());
    const free = writeBatch(d);
    free.update(doc(d, 'itineraries/paid1'), { price: 0, lockedStops: deleteField() });
    free.delete(doc(d, 'itineraries/paid1/paid/full'));
    await assertSucceeds(free.commit());
    await assertFails(deleteDoc(doc(db('mallory'), 'itineraries/paid1/paid/full')));
  });

  it('pesanan itinerary: harga harus sama, lewat Midtrans, dan bukan milik sendiri', async () => {
    await assertSucceeds(setDoc(doc(db('budi'), 'purchases/budi_1'), order()));
    await assertFails(setDoc(doc(db('budi'), 'purchases/budi_2'), order({ amount: 5000 })));
    await assertFails(setDoc(doc(db('budi'), 'purchases/budi_3'), order({ gateway: 'simulasi' })));
    await assertFails(setDoc(doc(db('zara'), 'purchases/zara_1'), order({ buyerId: 'zara' })));
    await assertFails(setDoc(doc(db('budi'), 'purchases/budi_4'), order({ itineraryId: 'tidak-ada' })));
    await assertFails(setDoc(doc(db('budi'), 'purchases/budi_5'), order({ placeId: 'maimun' })));
  });

  it('pesanan tiket tetap seperti dulu; tiket tidak boleh menyamar jadi itinerary', async () => {
    const ticket = { ...order(), placeId: 'maimun' };
    delete ticket.kind;
    delete ticket.itineraryId;
    await assertSucceeds(setDoc(doc(db('budi'), 'purchases/budi_6'), ticket));
    await assertFails(setDoc(doc(db('budi'), 'purchases/budi_7'), { ...ticket, kind: 'itinerary' }));
  });
});
