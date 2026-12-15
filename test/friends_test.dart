// Teman (dua arah, perlu diterima), chat antar teman, dan pencarian akun.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/friends/friends_pages.dart';
import 'package:ngikutaja/features/notifications/notifications_page.dart';
import 'package:ngikutaja/features/service/friend_service.dart';
import 'package:ngikutaja/widgets/basics.dart';

AppState demo() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

AppState account(String uid, String name, String handle) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: name, handle: handle);

Future<void> phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget host(AppState s, Widget home) => AppScope(
  state: s,
  child: MaterialApp(theme: buildTheme(), home: home),
);

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Status pertemanan', () {
    test('kirim permintaan, batal, lalu kirim lagi', () async {
      final s = demo();
      final dodi = s.seed.followers[3];
      final sent = <String>[];
      s.onFriendRequest = (p) async {
        sent.add(p.id);
        return null;
      };
      expect(s.friendState(dodi.id), FriendState.none);
      expect(await s.sendFriendRequest(dodi), (true, 'Permintaan pertemanan dikirim ke ${dodi.name}.'));
      expect(s.friendState(dodi.id), FriendState.sent);
      await s.sendFriendRequest(dodi); // tidak dikirim dua kali
      expect(sent, [dodi.id]);
      await s.cancelFriendRequest(dodi);
      expect(s.friendState(dodi.id), FriendState.none);
    });

    test('menerima permintaan menjadikan teman, menolak hanya menghapus permintaan', () async {
      final s = demo();
      final putri = s.requestsIn.single;
      expect(s.friendState(putri.from.id), FriendState.incoming);
      await s.answerFriend(putri, accept: true);
      expect(s.isFriend(putri.from.id), isTrue);
      expect(s.requestsIn, isEmpty);

      final t = demo();
      await t.answerFriend(t.requestsIn.single, accept: false);
      expect(t.isFriend('putrihsb'), isFalse);
      expect(t.requestsIn, isEmpty);
    });

    test('gagal di server: pesan untuk pengguna dan keadaan tombol kembali', () async {
      final s = demo();
      final dodi = s.seed.followers[3];
      s.onFriendRequest = (_) async => 'Server menolak akses ke data ini.';
      final (ok, msg) = await s.sendFriendRequest(dodi);
      expect(ok, isFalse);
      expect(msg, contains('Server menolak'));
      expect(s.friendState(dodi.id), FriendState.none);

      s.requestsOut.add(dodi.id);
      s.onFriendRequestCanceled = (_) async => 'Server tidak bisa dihubungi.';
      expect((await s.cancelFriendRequest(dodi)).$1, isFalse);
      expect(s.friendState(dodi.id), FriendState.sent);

      final putri = s.requestsIn.single;
      s.onFriendAnswered = (_, _) async => 'Server tidak bisa dihubungi.';
      expect((await s.answerFriend(putri, accept: true)).$1, isFalse);
      expect(s.isFriend(putri.from.id), isFalse);
      expect(s.friendState(putri.from.id), FriendState.incoming);
      expect((await s.answerFriend(s.requestsIn.single, accept: false)).$1, isFalse);
      expect(s.requestsIn.single.from.id, putri.from.id);
    });

    test('offline: tidak mengubah apa pun, langsung diberi tahu', () async {
      final s = demo()..online = false;
      final dodi = s.seed.followers[3];
      s.onFriendRequest = (_) async => null;
      final (ok, msg) = await s.sendFriendRequest(dodi);
      expect(ok, isFalse);
      expect(msg, contains('Tidak ada koneksi'));
      expect(s.friendState(dodi.id), FriendState.none);
    });

    test('Tambah teman ke orang yang sudah mengirim permintaan langsung menerima', () async {
      final s = demo();
      final putri = s.requestsIn.single.from;
      var requested = false;
      s.onFriendRequest = (_) async {
        requested = true;
        return null;
      };
      final (ok, msg) = await s.sendFriendRequest(putri);
      expect(ok, isTrue);
      expect(msg, contains('sekarang berteman'));
      expect(requested, isFalse);
      expect(s.isFriend(putri.id), isTrue);
      expect(s.requestsIn, isEmpty);
    });

    test('permintaan dari/ke orang yang sudah berteman tidak ditampilkan', () {
      final s = account('ana01', 'Ana', '@ana');
      final budi = Person('Budi', '@budi', 0, 'budi02');
      s.applyFriends('ana01', incoming: [FriendRequest(from: budi, at: DateTime(2026, 11, 4))], outgoing: {'budi02'});
      expect(s.friendState('budi02'), FriendState.incoming);
      s.applyFriends('ana01', friends: [budi]);
      expect(s.requestsIn, isEmpty);
      expect(s.requestsOut, isEmpty);
      expect(s.friendState('budi02'), FriendState.friend);
    });

    test('chat hanya ke teman; putus teman menghapus percakapan dari daftar', () {
      final s = demo();
      final kevin = s.friends.first;
      final dodi = s.seed.followers[3];
      expect(s.sendMessage(dodi, 'Halo'), isNull);
      expect(s.sendMessage(kevin, '   '), isNull);
      final m = s.sendMessage(kevin, 'Sampai ketemu di Ajibata');
      expect(m!.from, s.me.id);
      expect(s.chatWith(kevin.id).last.text, 'Sampai ketemu di Ajibata');
      s.unfriend(kevin);
      expect(s.isFriend(kevin.id), isFalse);
      expect(s.chatWith(kevin.id), isEmpty);
    });

    test('daftar chat: percakapan terbaru di atas, teman tanpa pesan di bawah', () {
      final s = demo();
      expect(s.friendsByChat.map((p) => p.id), ['kevintbn', 'sarilubis']);
      s.sendMessage(s.friends[1], 'Bawa jaket ya');
      expect(s.friendsByChat.first.id, 'sarilubis');
    });

    test('pencarian di data contoh: username atau nama, akun sendiri tidak ikut', () {
      final s = demo();
      expect(s.searchLocal('@kevin').single.id, 'kevintbn');
      expect(s.searchLocal('lestari').isNotEmpty, isTrue);
      expect(s.searchLocal(s.me.handle).where((p) => p.id == s.me.id), isEmpty);
    });

    test('tamu dan akun baru tidak mewarisi teman akun demo', () {
      final s = account('akunBaru01', 'Baru', '@baru');
      expect(s.friends, isEmpty);
      expect(s.requestsIn, isEmpty);
      expect(s.chats, isEmpty);
    });
  });

  group('Nomor HP', () {
    test('format nomor yang berbeda menghasilkan kunci yang sama', () {
      expect(normalizePhone('0812-3456-7890'), '6281234567890');
      expect(normalizePhone('+62 812 3456 7890'), '6281234567890');
      expect(normalizePhone('81234567890'), '6281234567890');
      expect(phoneKey('0812 3456 7890'), phoneKey('+6281234567890'));
      expect(phoneKey('0812 3456 7890'), isNot(contains('812')));
      expect(normalizePhone('123'), '');
    });
  });

  group('FriendService (Firestore)', () {
    test('permintaan, diterima, lalu chat tersimpan di dokumen pertemanan yang sama', () async {
      final db = FakeFirebaseFirestore();
      final ana = account('ana01', 'Ana', '@ana');
      final budi = account('budi02', 'Budi', '@budi');
      final fa = FriendService('ana01', db: db)..connect(ana);
      final fb = FriendService('budi02', db: db)..connect(budi);
      await fa.publishProfile(ana.me);
      await fb.publishProfile(budi.me);

      await fa.request(ana.me, Person('Budi', '@budi', 0, 'budi02'));
      expect((await db.collection('friendRequests').doc('ana01_budi02').get()).exists, isTrue);

      final req = FriendRequest(from: Person('Ana', '@ana', 0, 'ana01'), at: DateTime(2026, 11, 4));
      await fb.answer(budi.me, req, accept: true);
      expect((await db.collection('friendRequests').doc('ana01_budi02').get()).exists, isFalse);
      final pair = await db.collection('friendships').doc('ana01_budi02').get();
      expect(pair.data()!['members'], ['ana01', 'budi02']);

      final m = ChatMessage(id: 'm1', from: 'ana01', text: 'Halo Budi', at: DateTime(2026, 11, 4, 10));
      await fa.sendMessage('budi02', m);
      final msgs = await fb.messages('ana01').first;
      expect(msgs.single.text, 'Halo Budi');
      expect((await db.collection('friendships').doc('ana01_budi02').get()).data()!['lastText'], 'Halo Budi');
    });

    test('saling kirim: diterima lewat Tambah teman, dua permintaan dibersihkan, pengirim diberi tahu', () async {
      final db = FakeFirebaseFirestore();
      final ana = account('ana01', 'Ana', '@ana');
      final budi = account('budi02', 'Budi', '@budi');
      final toAna = <String>[];
      // Pemantau FriendService hanya satu set per aplikasi: di tes ini yang memantau HP Ana.
      final fa = FriendService('ana01', db: db, notify: toAna.add)
        ..connect(ana)
        ..watch(ana);
      FriendService('budi02', db: db).connect(budi);
      await pumpEventQueue();

      // Keduanya saling mengirim sebelum melihat permintaan yang lain.
      await fa.request(ana.me, Person('Budi', '@budi', 0, 'budi02'));
      final anaPerson = Person('Ana', '@ana', 0, 'ana01');
      budi.applyFriends('budi02', incoming: [FriendRequest(from: anaPerson, at: DateTime(2026, 11, 4))]);
      await FriendService('budi02', db: db).request(budi.me, anaPerson);
      await pumpEventQueue();
      expect(ana.friendState('budi02'), FriendState.incoming);
      expect(toAna, isEmpty);

      // Budi menekan Tambah teman: permintaan Ana langsung diterima, tanpa permintaan baru.
      final (ok, msg) = await budi.sendFriendRequest(anaPerson);
      expect(ok, isTrue, reason: msg);
      expect(msg, contains('sekarang berteman'));
      expect(budi.isFriend('ana01'), isTrue);
      await pumpEventQueue();
      expect((await db.collection('friendships').doc('ana01_budi02').get()).exists, isTrue);
      // Permintaan Ana dihapus saat diterima; permintaan Budi dibersihkan oleh HP Ana.
      expect((await db.collection('friendRequests').get()).docs, isEmpty);
      expect(ana.isFriend('budi02'), isTrue);
      expect(ana.requestsIn, isEmpty);
      expect(ana.requestsOut, isEmpty);
      expect(toAna, ['Budi menerima permintaan pertemananmu.']);
    });

    test('yang menerima sendiri tidak diberi tahu "menerima permintaanmu"', () async {
      final db = FakeFirebaseFirestore();
      final budi = account('budi02', 'Budi', '@budi');
      final toBudi = <String>[];
      final fb = FriendService('budi02', db: db, notify: toBudi.add)
        ..connect(budi)
        ..watch(budi);
      await pumpEventQueue();
      final anaPerson = Person('Ana', '@ana', 0, 'ana01');
      await FriendService('ana01', db: db).request(Creator(id: 'ana01', name: 'Ana', handle: '@ana', tint: 0, bio: '', followers: 0, following: 0), Person('Budi', '@budi', 0, 'budi02'));
      await fb.request(budi.me, anaPerson);
      await pumpEventQueue();
      expect((await budi.sendFriendRequest(anaPerson)).$1, isTrue);
      await pumpEventQueue();
      expect(budi.isFriend('ana01'), isTrue);
      expect((await db.collection('friendRequests').get()).docs, isEmpty);
      expect(toBudi, isEmpty);
    });

    test('cari username dari awal handle, akun sendiri tidak ikut', () async {
      final db = FakeFirebaseFirestore();
      final ana = account('ana01', 'Ana', '@ana.toba');
      await FriendService('ana01', db: db).publishProfile(ana.me);
      await FriendService('kev03', db: db).publishProfile(Creator(id: 'kev03', name: 'Kevin', handle: '@Kevintbn', tint: 0, bio: '', followers: 0, following: 0));
      final found = await FriendService('ana01', db: db).search('kevin');
      expect(found.single.id, 'kev03');
      expect(await FriendService('ana01', db: db).search('@ana'), isEmpty);
    });

    test('kontak dicocokkan lewat hash nomor; nomor lama dihapus dari indeks saat diganti', () async {
      final db = FakeFirebaseFirestore();
      final kev = FriendService('kev03', db: db);
      await kev.publishProfile(Creator(id: 'kev03', name: 'Kevin', handle: '@kevintbn', tint: 0, bio: '', followers: 0, following: 0));
      await kev.savePhone('0812 1111 2222');
      expect((await db.collection('phoneIndex').doc(phoneKey('0812 1111 2222')).get()).data(), {'uid': 'kev03'});

      final found = await FriendService('ana01', db: db).matchContacts(['+62 812-1111-2222', '0899 0000 1111', 'bukan nomor']);
      expect(found.single.name, 'Kevin');

      await kev.savePhone('0813 3333 4444');
      expect((await db.collection('phoneIndex').doc(phoneKey('0812 1111 2222')).get()).exists, isFalse);
      expect(await FriendService('ana01', db: db).matchContacts(['081211112222']), isEmpty);
    });
  });

  group('Layar', () {
    testWidgets('terima permintaan Putri dari halaman Teman', (tester) async {
      await phone(tester);
      final s = demo();
      await tester.pumpWidget(host(s, const FriendsPage(requests: true)));
      expect(find.text('Putri Hasibuan'), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Terima'));
      await tester.pump();
      expect(s.isFriend('putrihsb'), isTrue);
      expect(find.text('Tidak ada permintaan'), findsOneWidget);
    });

    testWidgets('kirim chat ke Kevin', (tester) async {
      await phone(tester);
      final s = demo();
      await tester.pumpWidget(host(s, ChatPage(friend: s.friends.first)));
      expect(find.text('Mantap, nanti kuganti di Tuktuk.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Aku sudah di dermaga');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Kirim pesan'));
      await tester.pump();
      expect(find.text('Aku sudah di dermaga'), findsOneWidget);
      expect(s.chatWith('kevintbn').last.text, 'Aku sudah di dermaga');
    });

    testWidgets('cari username lalu kirim permintaan pertemanan', (tester) async {
      await phone(tester);
      final s = demo();
      await tester.pumpWidget(host(s, const AddFriendPage()));
      await tester.enterText(find.byType(TextField), 'dodi');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text('Dodi Ginting'), findsOneWidget);
      await tester.tap(find.widgetWithText(NgButton, 'Tambah teman'));
      await tester.pump();
      expect(s.friendState('dodiginting'), FriendState.sent);
      expect(find.widgetWithText(NgButton, 'Permintaan terkirim'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5)); // snackbar selesai

      // Ketuk "Permintaan terkirim": ditanya dulu, lalu dibatalkan.
      await tester.tap(find.widgetWithText(NgButton, 'Permintaan terkirim'));
      await tester.pumpAndSettle();
      expect(find.text('Batalkan permintaan ke Dodi Ginting?'), findsOneWidget);
      await tester.tap(find.text('Batalkan permintaan'));
      await tester.pumpAndSettle();
      expect(s.friendState('dodiginting'), FriendState.none);
      expect(find.widgetWithText(NgButton, 'Tambah teman'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('kirim gagal: snack error dan tombol kembali ke Tambah teman', (tester) async {
      await phone(tester);
      final s = demo()..onFriendRequest = (_) async => 'Server menolak akses ke data ini.';
      await tester.pumpWidget(host(s, const AddFriendPage()));
      await tester.enterText(find.byType(TextField), 'dodi');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.tap(find.widgetWithText(NgButton, 'Tambah teman'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('belum terkirim'), findsOneWidget);
      expect(s.friendState('dodiginting'), FriendState.none);
      expect(find.widgetWithText(NgButton, 'Tambah teman'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('permintaan pertemanan tampil di Notifikasi dan bisa diterima', (tester) async {
      await phone(tester);
      final s = demo();
      await tester.pumpWidget(host(s, const NotificationsPage()));
      await tester.pump();
      expect(find.text('Permintaan pertemanan'), findsOneWidget);
      expect(find.textContaining('ingin berteman denganmu'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(FriendRequestActions), matching: find.widgetWithText(NgButton, 'Terima')));
      await tester.pump();
      await tester.pump();
      expect(s.isFriend('putrihsb'), isTrue);
      expect(find.text('Permintaan pertemanan'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
