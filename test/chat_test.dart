// Chat: status terkirim dan dilihat, reaksi, balasan, hapus, foto, pesan suara, mengetik, dan status aktif.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/data/services.dart';
import 'package:ngikutaja/features/explore/creator_profile_page.dart';
import 'package:ngikutaja/features/friends/chat_page.dart' show SharedItineraryCard;
import 'package:ngikutaja/features/friends/friends_pages.dart';
import 'package:ngikutaja/features/friends/share_sheet.dart';
import 'package:ngikutaja/features/service/friend_service.dart';

AppState demo() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

AppState account(String uid, String name, String handle) => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..signInExternal(uid: uid, name: name, handle: handle);

Future<void> pump(WidgetTester tester, AppState s, Widget page) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: s, child: MaterialApp(theme: buildTheme(), home: page)));
  await tester.pump();
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  group('Status pesan', () {
    test('tanpa server langsung terkirim; dengan server mengirim, lalu terkirim, lalu dilihat', () {
      final s = demo();
      final kevin = s.friends.first;
      final local = s.sendMessage(kevin, 'Halo')!;
      expect(s.sendStatus(kevin.id, local), 'Terkirim');

      s.onMessageSent = (_, _) {};
      final m = s.sendMessage(kevin, 'Sudah sampai?')!;
      expect(s.sendStatus(kevin.id, m), 'Mengirim...');
      s.markSendState(kevin.id, m.id, SendState.sent);
      expect(s.sendStatus(kevin.id, m), 'Terkirim');
      s.seenBy[kevin.id] = m.at.add(const Duration(seconds: 5));
      expect(s.sendStatus(kevin.id, m), 'Dilihat');
      s.markSendState(kevin.id, m.id, SendState.failed);
      expect(s.sendStatus(kevin.id, m), 'Gagal terkirim');
      expect(s.sendStatus(kevin.id, ChatMessage(id: 'x', from: kevin.id, text: 'a', at: m.at)), isNull, reason: 'pesan teman tanpa status');
    });

    test('pesan yang masih diunggah tetap tampil walau daftar dari server belum memuatnya', () {
      final s = demo()..onMessageSent = (_, _) {};
      final kevin = s.friends.first;
      final photo = s.sendPhoto(kevin, PhotoStore.put(Uint8List.fromList([1, 2, 3])))!;
      s.applyChat(kevin.id, [ChatMessage(id: 'srv1', from: kevin.id, text: 'Halo', at: DateTime(2026, 11, 4, 9))]);
      expect(s.chatWith(kevin.id).map((m) => m.id), ['srv1', photo.id]);
    });
  });

  group('Reaksi, balasan, hapus', () {
    test('reaksi diganti, dan emoji yang sama lagi menghapusnya', () {
      final s = demo();
      final kevin = s.friends.first;
      final m = s.chatWith(kevin.id).first;
      final sent = <String?>[];
      s.onReact = (_, _, e) => sent.add(e);
      s.react(kevin, m, '❤️');
      s.react(kevin, m, '😂');
      expect(m.reactions[s.me.id], '😂');
      s.react(kevin, m, '😂');
      expect(m.reactions.containsKey(s.me.id), isFalse);
      expect(sent, ['❤️', '😂', null]);
    });

    test('balasan menyimpan kutipan; hapus hanya pesan sendiri dan memberi pesan terakhir yang baru', () {
      final s = demo();
      final kevin = s.friends.first;
      final theirs = s.chatWith(kevin.id).firstWhere((m) => m.from == kevin.id);
      final reply = s.sendMessage(kevin, 'Siap', reply: ChatReply(id: theirs.id, from: theirs.from, text: theirs.summary))!;
      expect(reply.reply!.text, theirs.text);
      ChatMessage? newLast;
      s.onDeleteMessage = (_, _, last) => newLast = last;
      s.deleteMessage(kevin, theirs);
      expect(s.chatWith(kevin.id), contains(theirs), reason: 'pesan teman tidak bisa dihapus');
      final before = s.chatWith(kevin.id)[s.chatWith(kevin.id).length - 2];
      s.deleteMessage(kevin, reply);
      expect(s.chatWith(kevin.id), isNot(contains(reply)));
      expect(newLast, before);
    });
  });

  group('Mengetik dan status aktif', () {
    testWidgets('tanda mengetik: muncul, lalu hilang saat teman berhenti', (tester) async {
      final s = demo();
      s.applyTyping('kevintbn', true);
      expect(s.isTyping('kevintbn'), isTrue);
      s.applyTyping('kevintbn', false);
      expect(s.isTyping('kevintbn'), isFalse);
    });

    test('teks status aktif', () {
      final s = demo();
      final now = DateTime.now();
      expect(s.activeText('x', now), isNull);
      s.applyPresence('x', Presence(online: true, at: now.subtract(const Duration(seconds: 30))));
      expect(s.isOnline('x'), isTrue);
      expect(s.activeText('x', now), 'Aktif sekarang');
      s.applyPresence('x', Presence(online: true, at: now.subtract(const Duration(minutes: 10))));
      expect(s.isOnline('x'), isFalse, reason: 'tanda online usang setelah 3 menit (aplikasi ditutup paksa)');
      expect(s.activeText('x', now), 'Aktif 10 menit yang lalu');
      s.applyPresence('x', Presence(online: false, at: now.subtract(const Duration(hours: 2))));
      expect(s.activeText('x', now), 'Aktif 2 jam yang lalu');
      s.applyPresence('x', Presence(online: false, at: now.subtract(const Duration(days: 3))));
      expect(s.activeText('x', now), 'Aktif 3 hari yang lalu');
    });
  });

  group('Tersimpan di Firestore', () {
    Future<(FakeFirebaseFirestore, AppState, Person)> setup() async {
      final db = FakeFirebaseFirestore();
      await db.collection('friendships').doc('ana01_budi02').set({'members': ['ana01', 'budi02']});
      final s = account('ana01', 'Ana', '@ana');
      final budi = Person('Budi', '@budi', 0, 'budi02');
      s.friends = [budi];
      FriendService('ana01', db: db).connect(s);
      return (db, s, budi);
    }

    test('foto diunggah dulu; Firestore hanya menyimpan alamatnya, ringkasan "Foto"', () async {
      final (db, s, budi) = await setup();
      s.onUploadMedia = (bytes, kind) async => 'https://res.cloudinary.com/x/image/upload/a.jpg';
      final events = <Map<String, dynamic>>[];
      s.onPushEvent = events.add;
      final m = s.sendPhoto(budi, PhotoStore.put(Uint8List.fromList([1, 2, 3])))!;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final doc = (await db.collection('chats').doc('ana01_budi02').collection('messages').doc(m.id).get()).data()!;
      expect(doc['photo'], 'https://res.cloudinary.com/x/image/upload/a.jpg');
      expect((await db.collection('friendships').doc('ana01_budi02').get()).data()!['lastText'], 'Foto');
      expect(m.state, SendState.sent);
      expect(events.single['kind'], 'chat');
    });

    test('tanpa server foto: pesan foto gagal, bisa dikirim ulang', () async {
      final (_, s, budi) = await setup();
      final m = s.sendPhoto(budi, PhotoStore.put(Uint8List.fromList([1])))!;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(m.state, SendState.failed);
      expect(s.sendStatus(budi.id, m), 'Gagal terkirim');
    });

    test('balasan, reaksi, hapus, dan dilihat tersimpan', () async {
      final (db, s, budi) = await setup();
      final msgs = db.collection('chats').doc('ana01_budi02').collection('messages');
      final m = s.sendMessage(budi, 'Jadi?', reply: const ChatReply(id: 'b1', from: 'budi02', text: 'Besok ke Toba'))!;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await msgs.doc(m.id).get()).data()!['replyTo'], {'id': 'b1', 'from': 'budi02', 'text': 'Besok ke Toba'});

      s.react(budi, m, '👍');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await msgs.doc(m.id).get()).data()!['reactions'], {'ana01': '👍'});

      s.chats[budi.id]!.insert(0, ChatMessage(id: 'b1', from: 'budi02', text: 'Besok ke Toba', at: DateTime(2026, 11, 4, 8)));
      s.deleteMessage(budi, m);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await msgs.doc(m.id).get()).exists, isFalse);
      final f = (await db.collection('friendships').doc('ana01_budi02').get()).data()!;
      expect(f['lastText'], 'Besok ke Toba');
      expect(f['lastFrom'], 'budi02');

      s.markChatRead(budi.id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(((await db.collection('friendships').doc('ana01_budi02').get()).data()!['seen'] as Map).containsKey('ana01'), isTrue);
    });
  });

  group('Halaman chat', () {
    testWidgets('"Dilihat" di bawah pesan terakhir sendiri, reaksi dari tekan lama', (tester) async {
      final s = demo();
      final kevin = s.friends.first;
      final m = s.sendMessage(kevin, 'Aku sudah di dermaga')!;
      s.seenBy[kevin.id] = m.at.add(const Duration(seconds: 1));
      await pump(tester, s, ChatPage(friend: kevin));
      expect(find.text('Dilihat'), findsOneWidget);

      await tester.longPress(find.text('Aku sudah di dermaga'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Reaksi 😂'));
      await tester.pumpAndSettle();
      expect(m.reactions[s.me.id], '😂');
      expect(find.text('😂'), findsOneWidget);
    });

    testWidgets('balas pesan: kutipan muncul di kolom ketik dan di pesan terkirim', (tester) async {
      final s = demo();
      final kevin = s.friends.first;
      final theirs = s.chatWith(kevin.id).lastWhere((m) => m.from == kevin.id);
      await pump(tester, s, ChatPage(friend: kevin));
      await tester.longPress(find.text(theirs.text));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Balas'));
      await tester.pumpAndSettle();
      expect(find.text('Membalas ${kevin.name}'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Oke, kutunggu');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Kirim pesan'));
      await tester.pump();
      expect(s.chatWith(kevin.id).last.reply?.id, theirs.id);
      expect(find.text('Membalas ${kevin.name}'), findsNothing);
    });

    testWidgets('teman mengetik dan online tampil di kepala chat', (tester) async {
      final s = demo();
      final kevin = s.friends.first;
      s.applyPresence(kevin.id, Presence(online: true, at: DateTime.now()));
      await pump(tester, s, ChatPage(friend: kevin));
      expect(find.text('Aktif sekarang'), findsOneWidget);
      s.applyTyping(kevin.id, true);
      await tester.pump();
      expect(find.text('sedang mengetik...'), findsOneWidget);
      expect(find.bySemanticsLabel('Sedang mengetik'), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      expect(find.text('sedang mengetik...'), findsNothing, reason: 'hilang sendiri tanpa pembaruan');
    });
  });

  group('Bagikan itinerary', () {
    test('kartu itinerary terkirim ke beberapa teman, pesan opsional menyusul', () {
      final s = demo();
      final it = s.itinerary('medan');
      final to = s.friends.take(2).toList();
      expect(s.shareItinerary(it, to, note: 'Cocok buat kita'), 2);
      for (final p in to) {
        final msgs = s.chatWith(p.id);
        expect(msgs[msgs.length - 2].itinerary?.id, it.id);
        expect(msgs[msgs.length - 2].summary, 'Membagikan itinerary');
        expect(msgs.last.text, 'Cocok buat kita');
      }
    });

    test('tersimpan di Firestore sebagai salinan kecil itinerary', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('friendships').doc('ana01_budi02').set({'members': ['ana01', 'budi02']});
      final s = account('ana01', 'Ana', '@ana');
      final budi = Person('Budi', '@budi', 0, 'budi02');
      s.friends = [budi];
      FriendService('ana01', db: db).connect(s);
      final it = s.itinerary('medan');
      s.shareItinerary(it, [budi]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final doc = (await db.collection('chats').doc('ana01_budi02').collection('messages').get()).docs.single.data();
      expect((doc['itinerary'] as Map)['id'], it.id);
      expect((doc['itinerary'] as Map)['title'], it.title);
      expect((await db.collection('friendships').doc('ana01_budi02').get()).data()!['lastText'], 'Membagikan itinerary');
    });

    testWidgets('lembar bagikan: pilih teman lalu kirim; kartu muncul di chat', (tester) async {
      final s = demo();
      final it = s.itinerary('medan');
      final kevin = s.friends.first;
      await pump(tester, s, Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showShareSheet(c, it), child: const Text('buka')))));
      await tester.tap(find.text('buka'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(kevin.name).first);
      await tester.pump();
      await tester.tap(find.text('Kirim'));
      await tester.pumpAndSettle();
      expect(s.chatWith(kevin.id).last.itinerary?.id, it.id);

      await pump(tester, s, ChatPage(friend: kevin));
      expect(find.byType(SharedItineraryCard), findsOneWidget);
    });
  });

  group('Profil dari room chat', () {
    testWidgets('ketuk foto/nama teman akun asli: profilnya terbuka', (tester) async {
      final s = account('andi01', 'Andi', '@andi');
      final budi = Person('Budi Santoso', '@budi', 2, 'uidB');
      s.friends = [budi];
      await pump(tester, s, ChatPage(friend: budi));
      await tester.tap(find.text('Budi Santoso'));
      await tester.pumpAndSettle();
      final page = tester.widget<CreatorProfilePage>(find.byType(CreatorProfilePage));
      expect(page.c.id, 'uidB');
      expect(page.c.followers, -1, reason: 'angka dimuat dari server lewat uid, sama dengan daftar pengikut');
    });

    testWidgets('akun demo: teman contoh tanpa profil asli memberi pesan yang jelas', (tester) async {
      final s = demo();
      final kevin = s.friends.first;
      await pump(tester, s, ChatPage(friend: kevin));
      await tester.tap(find.text(kevin.name).first);
      await tester.pump();
      expect(find.byType(CreatorProfilePage), findsNothing);
      expect(find.text('Profil lengkap hanya tersedia untuk akun asli.'), findsOneWidget);
    });
  });
}
