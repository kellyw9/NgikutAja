// Tes integrasi antarmodul: minat liburan di profil Firestore, dan segarkan detail itinerary
// (fitur explore-feed) lewat Firestore.
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/user_service.dart';

const uid = 'ujiIntegrasi01';

AppState account() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: 'Uji Integrasi', handle: '@ujiintegrasi');

Map<String, dynamic> remoteDoc(String title) => {
  'title': title,
  'city': 'Medan',
  'region': 'Sumatera Utara',
  'days': 1,
  'creatorId': 'kreatorLain01',
  'creatorName': 'Kreator Lain',
  'creatorHandle': '@kreatorlain',
  'publishedAt': Timestamp.fromDate(DateTime(2026, 11, 1)),
  'plan': [
    {
      'stops': [
        {'start': '08.00', 'end': '09.00', 'name': 'Masjid Raya', 'cat': 'budaya'},
      ],
    },
  ],
};

void main() {
  group('Minat liburan', () {
    test('mengubah minat memanggil hook Firestore, minat dari server tidak dikirim balik', () {
      final app = account();
      final sent = <Set<String>>[];
      app.onInterestsChanged = sent.add;
      app.setInterests({'Alam'});
      expect(app.interests, {'Alam'});
      app.applyInterests({'Kuliner'});
      expect(app.interests, {'Kuliner'});
      expect(sent, [
        {'Alam'},
      ]);
    });

    test('login memakai minat dari profil; profil tanpa minat tidak menghapus minat di HP', () {
      final app = AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false)..interests = {'Budaya'};
      app.signInExternal(uid: uid, name: 'Uji', interests: null);
      expect(app.interests, {'Budaya'});
      app.signInExternal(uid: uid, name: 'Uji', interests: {'Alam', 'Kuliner'});
      expect(app.interests, {'Alam', 'Kuliner'});
    });

    test('UserService menyimpan dan membaca minat di users/{uid}', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(uid).set({'name': 'Uji', 'email': 'uji@example.invalid', 'handle': '@uji', 'bio': ''});
      final service = UserService(db: db);
      expect((await service.getProfile(uid))!.interests, isNull);
      await service.updateProfile(uid, interests: {'Alam', 'Budaya'});
      expect((await service.getProfile(uid))!.interests, {'Alam', 'Budaya'});
      expect((await db.collection('users').doc(uid).get()).data()!['name'], 'Uji');
    });
  });

  group('Segarkan detail itinerary', () {
    test('itinerary contoh tidak dicek ke server', () async {
      final app = account();
      var calls = 0;
      app.onFetchItinerary = (_) async {
        calls++;
        return null;
      };
      final it = app.itineraries.first;
      expect(await app.refreshItinerary(it), true);
      expect(calls, 0);
      expect(app.itineraries, contains(it));
    });

    test('isi diperbarui dari Firestore, rating tidak ditimpa', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('itineraries').doc('remote1').set(remoteDoc('Medan Sehari'));
      final app = account();
      final data = DataService(uid, db: db)..connect(app);
      final it = (await data.fetchItinerary(app, 'remote1'))!;
      app.addPublished(uid, [it]);
      it.rating = 4.5;

      await db.collection('itineraries').doc('remote1').update({'title': 'Medan Sehari Penuh'});
      expect(await app.refreshItinerary(it), true);
      expect(it.title, 'Medan Sehari Penuh');
      expect(it.rating, 4.5);
      expect(it.plan.first.single.name, 'Masjid Raya');
    });

    test('itinerary yang sudah dihapus dikeluarkan dari daftar', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('itineraries').doc('remote2').set(remoteDoc('Toba Dua Hari'));
      final app = account();
      final data = DataService(uid, db: db)..connect(app);
      final it = (await data.fetchItinerary(app, 'remote2'))!;
      app.addPublished(uid, [it]);

      await db.collection('itineraries').doc('remote2').delete();
      expect(await app.refreshItinerary(it), false);
      expect(app.itineraries, isNot(contains(it)));
    });

    test('gagal menghubungi server tidak menganggap itinerary terhapus', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('itineraries').doc('remote3').set(remoteDoc('Jogja'));
      final app = account();
      final it = (await DataService(uid, db: db).fetchItinerary(app, 'remote3'))!;
      app.addPublished(uid, [it]);
      app.onFetchItinerary = (_) async => throw StateError('offline');
      expect(await app.refreshItinerary(it), true);
      expect(app.itineraries, contains(it));
    });
  });
}
