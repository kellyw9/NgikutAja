// Akun yang dihapus: username lamanya (salinan creatorHandle di itinerary, daftar pengikut, trip, dll.) tidak
// tampil di mana pun, tanpa tombol Ikuti/Teman. Username itu bisa sudah dipakai akun baru: keduanya tidak boleh
// tertukar. Hapus akun juga membersihkan salinan username di itinerary miliknya sendiri.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/features/search/search_page.dart';
import 'package:ngikutaja/features/service/account_deletion.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/widgets/ui.dart';

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

Widget host(AppState s, Widget home) => AppScope(
  state: s,
  child: MaterialApp(theme: buildTheme(), home: Scaffold(body: home)),
);

/// Akun lama yang dihapus (@budi) dan akun baru yang sekarang memakai @budi.
final gone = Creator(id: 'uidLama', name: 'Budi Lama', handle: '@budi', tint: 1, bio: '', followers: 3, following: 0);
final fresh = Creator(id: 'uidBaru', name: 'Budi Baru', handle: '@budi', tint: 2, bio: '', followers: 0, following: 0);

Itinerary itin(String id, Creator c, String title) =>
    Itinerary(id: id, title: title, city: 'Medan', region: 'Sumut', days: 1, cover: null, creator: c, publishedAt: DateTime(2026, 11, 1));

void main() {
  tearDown(Profiles.instance.clear);

  group('Tampilan', () {
    late AppState s;
    setUp(() {
      s = newState();
      s.itineraries.insertAll(0, [itin('itLama', gone, 'Danau Lama'), itin('itBaru', fresh, 'Danau Baru')]);
      Profiles.instance.put(gone.id, const ProfileInfo(deleted: true));
      // Server hanya mengembalikan akun baru: profil akun dihapus tidak punya handleLower lagi.
      s.onSearchPeople = (q) async => [Person(fresh.name, fresh.handle, fresh.tint, fresh.id)];
    });

    testWidgets('Cari akun "@budi": username hanya milik akun baru; akun dihapus (cocok dari nama) tanpa username dan Ikuti', (tester) async {
      await tester.pumpWidget(host(s, const PeopleResults(query: '@budi')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Budi Baru'), findsOneWidget);
      expect(find.text('@budi, 1 itinerary'), findsOneWidget, reason: 'akun baru dengan itinerary-nya sendiri');
      expect(find.textContaining('@budi'), findsOneWidget, reason: 'username lama tidak tampil di baris akun dihapus');
      expect(find.text('Budi Lama'), findsOneWidget);
      expect(find.text('Akun dihapus'), findsOneWidget);
      expect(find.text('Ikuti'), findsOneWidget, reason: 'hanya akun baru');
    });

    testWidgets('Cari akun: akun dihapus yang hanya cocok lewat username lama tidak muncul', (tester) async {
      s.onSearchPeople = (q) async => const [];
      await tester.pumpWidget(host(s, const PeopleResults(query: '@budi')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      // "Budi Lama" tetap cocok dari nama; ganti nama supaya hanya username yang bisa cocok.
      expect(find.text('Budi Lama'), findsOneWidget);
      gone.name = 'Ani';
      addTearDown(() => gone.name = 'Budi Lama');
      await tester.pumpWidget(host(s, const PeopleResults(query: '@budi ')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Ani'), findsNothing);
    });

    testWidgets('Cari akun dari nama: akun dihapus tampil nama saja, tanpa username dan tombol Ikuti', (tester) async {
      s.onSearchPeople = (q) async => const [];
      await tester.pumpWidget(host(s, const PeopleResults(query: 'budi lama')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Budi Lama'), findsOneWidget);
      expect(find.textContaining('@budi'), findsNothing);
      expect(find.text('Ikuti'), findsNothing);
      expect(find.text('Mengikuti'), findsNothing);
    });

    testWidgets('Kartu itinerary dan baris creator: nama untuk akun dihapus, username untuk akun baru', (tester) async {
      await tester.pumpWidget(
        host(
          s,
          Column(
            children: [
              Row(
                children: [
                  SizedBox(width: 150, child: ItineraryTile(s.itinerary('itLama'), onTap: () {})),
                  SizedBox(width: 150, child: ItineraryTile(s.itinerary('itBaru'), onTap: () {})),
                ],
              ),
              CreatorRow(gone),
              CreatorRow(fresh),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Kartu: "Budi Lama" (kartu) + "Budi Lama" (CreatorRow); username @budi hanya milik akun baru.
      expect(find.text('Budi Lama'), findsNWidgets(2));
      expect(find.text('Akun dihapus'), findsOneWidget);
      expect(find.text('@budi'), findsOneWidget, reason: 'kartu akun baru');
      expect(find.text('@budi, 0 pengikut'), findsOneWidget, reason: 'baris creator akun baru');
      expect(find.text('Ikuti'), findsOneWidget, reason: 'hanya akun baru yang bisa diikuti');
    });

    testWidgets('Tanda dihapus yang datang belakangan ikut membangun ulang tampilan', (tester) async {
      Profiles.instance.clear();
      await tester.pumpWidget(host(s, SizedBox(width: 180, child: Builder(builder: (c) => ItineraryTile(AppScope.of(c).itinerary('itLama'), onTap: () {})))));
      await tester.pumpAndSettle();
      expect(find.text('@budi'), findsOneWidget);
      Profiles.instance.put(gone.id, const ProfileInfo(deleted: true));
      await tester.pump();
      expect(find.text('@budi'), findsNothing);
      expect(find.text('Budi Lama'), findsOneWidget);
    });

    test('Helper: username akun dihapus kosong; akun baru dengan username sama tidak terpengaruh', () {
      expect(shownHandle(gone.id, '@budi'), '');
      expect(shownHandle(fresh.id, '@budi'), '@budi');
      expect(handleOrName(gone.id, '@budi', 'Budi Lama'), 'Budi Lama');
      expect(joinHandle('', '2 itinerary'), '2 itinerary');
      expect(joinHandle('@budi', '2 itinerary'), '@budi, 2 itinerary');
    });

    test('Adopt dan terbitkan dari trip: username akun dihapus tidak disalin ke origin dan kredit', () async {
      final it = s.itinerary('itLama')..plan = [[Stop(start: '08.00', end: '09.00', name: 'Istana', cat: Category.budaya)]];
      final o = TripOrigin.of(it, at: DateTime(2026, 11, 1), days: 1);
      expect(o.creatorHandle, '');
      expect(o.creatorName, 'Budi Lama');
      // Trip lama yang origin-nya masih menyimpan username: kredit draft tidak ikut menyalinnya.
      final t = Trip(
        id: 'tLama',
        title: 'Danau Lama',
        city: 'Medan',
        region: 'Sumut',
        start: DateTime(2026, 12, 12),
        cover: null,
        dayTitles: const ['Hari 1'],
        plan: [[Stop(start: '10.00', end: '11.00', name: 'Kesawan', cat: Category.budaya)]],
        origin: TripOrigin(
          itineraryId: 'itLama',
          title: 'Danau Lama',
          creatorId: gone.id,
          creatorName: 'Budi Lama',
          creatorHandle: '@budi',
          creatorTint: 1,
          adoptedAt: DateTime(2026, 11, 1),
          days: o.days,
        ),
      );
      final d = (await s.draftFromTrip(t)).draft!;
      expect(d.basedOn!.handle, '');
      expect(d.basedOn!.name, 'Budi Lama');
    });
  });

  group('Server', () {
    test('Hapus akun: salinan username di itinerary miliknya dihapus dan diberi tanda, angka gabungan tetap', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('users/${gone.id}').set({'name': 'Budi Lama', 'handle': '@budi'});
      await db.doc('profiles/${gone.id}').set({'name': 'Budi Lama', 'handle': '@budi', 'handleLower': '@budi', 'bio': ''});
      await db.doc('handles/budi').set({'uid': gone.id});
      await db.doc('itineraries/it1').set({'creatorId': gone.id, 'creatorName': 'Budi Lama', 'creatorHandle': '@budi', 'title': 'A', 'likes': 4});
      await db.doc('itineraries/it2').set({'creatorId': gone.id, 'creatorName': 'Budi Lama', 'creatorHandle': '@budi', 'title': 'B'});
      await db.doc('itineraries/it3').set({'creatorId': 'lain', 'creatorName': 'Lain', 'creatorHandle': '@lain', 'title': 'C'});
      final report = await AccountDeletion(gone.id, db: db).run();
      expect(report.skipped, isEmpty);
      for (final id in ['it1', 'it2']) {
        final m = (await db.doc('itineraries/$id').get()).data()!;
        expect(m.containsKey('creatorHandle'), isFalse, reason: id);
        expect(m['creatorDeleted'], isTrue, reason: id);
        expect(m['creatorName'], 'Budi Lama', reason: 'nama tetap tampil');
      }
      expect((await db.doc('itineraries/it1').get()).data()!['likes'], 4);
      expect((await db.doc('itineraries/it3').get()).data()!['creatorHandle'], '@lain');
      // Bisa diulang.
      await AccountDeletion(gone.id, db: db).run();
    });

    test('Akun baru memakai @budi setelah akun lama dihapus: itinerary masing-masing tidak tertukar', () async {
      final db = FakeFirebaseFirestore();
      await db.doc('profiles/${gone.id}').set({'name': 'Budi Lama', 'handle': '@budi', 'handleLower': '@budi', 'bio': ''});
      await db.doc('handles/budi').set({'uid': gone.id});
      await db.doc('itineraries/itLama').set({'creatorId': gone.id, 'creatorName': 'Budi Lama', 'creatorHandle': '@budi', 'title': 'Lama', 'days': 1, 'plan': []});
      await AccountDeletion(gone.id, db: db).run();
      // Akun baru mengklaim @budi dan menerbitkan itinerary.
      await db.doc('handles/budi').set({'uid': fresh.id});
      await db.doc('profiles/${fresh.id}').set({'name': 'Budi Baru', 'handle': '@budi', 'handleLower': '@budi', 'bio': ''});
      await db.doc('itineraries/itBaru').set({'creatorId': fresh.id, 'creatorName': 'Budi Baru', 'creatorHandle': '@budi', 'title': 'Baru', 'days': 1, 'plan': []});

      // Pengguna lain (tamu tanpa pemuat profil) membuka keduanya.
      final s = newState();
      final svc = DataService('pembaca', db: db);
      final lama = (await svc.fetchItinerary(s, 'itLama'))!;
      final baru = (await svc.fetchItinerary(s, 'itBaru'))!;
      expect(lama.creator.id, gone.id);
      expect(lama.creator.handle, '');
      expect(accountDeleted(gone.id), isTrue, reason: 'tanda dari dokumen itinerary, tanpa membaca profiles/');
      expect(handleOrName(lama.creator.id, lama.creator.handle, lama.creator.name), 'Budi Lama');
      expect(baru.creator.id, fresh.id);
      expect(baru.creator.handle, '@budi');
      expect(accountDeleted(fresh.id), isFalse);
      // Profil akun dihapus tidak lagi ditemukan lewat username.
      final byHandle = await db.collection('profiles').where('handleLower', isEqualTo: '@budi').get();
      expect([for (final d in byHandle.docs) d.id], [fresh.id]);
    });
  });
}
