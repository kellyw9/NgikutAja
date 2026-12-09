// Notifikasi push (token dan event ke backend) dan unggah foto ke Cloudinary, tanpa jaringan.
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/data/services.dart';
import 'package:ngikutaja/features/service/data_service.dart';
import 'package:ngikutaja/features/service/friend_service.dart';
import 'package:ngikutaja/features/service/photo_upload.dart';
import 'package:ngikutaja/features/service/push_service.dart';

AppState newState() => AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
  ..onboarded = true
  ..loggedIn = true;

void main() {
  group('Kunci foto', () {
    test('foto di memori HP dikenali di draft, trip, struk, jurnal, dan foto kenangan', () {
      final s = newState();
      final t = s.trips.first;
      final cover = PhotoStore.put(Uint8List.fromList([1]));
      final memory = PhotoStore.put(Uint8List.fromList([2]));
      final receipt = PhotoStore.put(Uint8List.fromList([3]));
      final journal = PhotoStore.put(Uint8List.fromList([4]));
      t.cover = cover;
      t.photos = [...t.photos, TripPhoto(src: memory, day: 0, caption: 'Danau', time: '10.00')];
      t.expenses.first.receipt = receipt;
      t.journal[0] = JournalEntry(title: 'Hari 1', text: 'Seru', photos: [journal]);
      expect(s.pendingPhotoKeys(), containsAll([cover, memory, receipt, journal]));

      var notified = 0;
      s.addListener(() => notified++);
      for (final (k, n) in [(cover, 'c'), (memory, 'm'), (receipt, 'r'), (journal, 'j')]) {
        s.replacePhotoKey(k, 'https://res.cloudinary.com/demo/image/upload/$n.jpg');
      }
      expect(t.cover, endsWith('/c.jpg'));
      expect(t.photos.last.src, endsWith('/m.jpg'));
      expect(t.photos.last.caption, 'Danau', reason: 'data foto lain tetap');
      expect(t.expenses.first.receipt, endsWith('/r.jpg'));
      expect(t.journal[0]!.photos.single, endsWith('/j.jpg'));
      expect(s.pendingPhotoKeys(), isNot(contains(cover)));
      expect(notified, 4);
      s.replacePhotoKey('mem:tidak-ada', 'https://x');
      expect(notified, 4, reason: 'tidak ada yang berubah, tidak memberi tahu');
    });

    test('alamat Cloudinary diberi ukuran dan format otomatis; alamat lain apa adanya', () {
      expect(sizedPhotoUrl('https://res.cloudinary.com/demo/image/upload/v1/ngikutaja/a.jpg', 480),
          'https://res.cloudinary.com/demo/image/upload/f_auto,q_auto,c_limit,w_480/v1/ngikutaja/a.jpg');
      expect(sizedPhotoUrl('https://contoh.com/a.jpg', 480), 'https://contoh.com/a.jpg');
    });
  });

  group('Unggah ke Cloudinary', () {
    test('minta tanda tangan ke backend, unggah ke Cloudinary, ganti kunci dengan alamat foto', () async {
      final key = PhotoStore.put(Uint8List.fromList(List.filled(10, 7)));
      final asked = <String>[];
      final client = MockClient((r) async {
        asked.add('${r.method} ${r.url}');
        if (r.url.path == '/api/upload-sign') {
          expect(r.headers['Authorization'], 'Bearer tok');
          return http.Response(jsonEncode({'cloudName': 'demo', 'apiKey': '123', 'timestamp': 1700000000, 'folder': 'ngikutaja/budi', 'signature': 'abc'}), 200);
        }
        expect(r.url.toString(), 'https://api.cloudinary.com/v1_1/demo/image/upload');
        final body = utf8.decode(r.bodyBytes, allowMalformed: true);
        for (final f in ['api_key', 'timestamp', 'signature', 'folder', 'ngikutaja/budi', 'filename="foto.jpg"']) {
          expect(body, contains(f));
        }
        return http.Response(jsonEncode({'secure_url': 'https://res.cloudinary.com/demo/image/upload/v1/ngikutaja/budi/x.jpg'}), 200);
      });
      final up = PhotoUploader(api: 'https://backend', idToken: () async => 'tok', client: client);
      final s = newState();
      s.trips.first.cover = key;
      await up.uploadAll(s, [key]);
      expect(s.trips.first.cover, 'https://res.cloudinary.com/demo/image/upload/v1/ngikutaja/budi/x.jpg');
      expect(asked.length, 2);
      // Foto yang sama tidak diunggah lagi.
      expect(await up.upload(key), s.trips.first.cover);
      expect(asked.length, 2);
    });

    test('backend belum mengatur Cloudinary (501): berhenti mencoba, foto tetap di memori', () async {
      final key = PhotoStore.put(Uint8List.fromList([1, 2]));
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        return http.Response(jsonEncode({'error': 'Cloudinary belum diatur di backend.'}), 501);
      });
      final up = PhotoUploader(api: 'https://backend', idToken: () async => 'tok', client: client);
      expect(await up.upload(key), isNull);
      expect(up.enabled, isFalse);
      expect(await up.upload(PhotoStore.put(Uint8List.fromList([3]))), isNull);
      expect(calls, 1);
    });

    test('gagal (misalnya offline): dicoba lagi paling cepat semenit kemudian', () async {
      final key = PhotoStore.put(Uint8List.fromList([9]));
      var calls = 0;
      var t = DateTime(2026, 12, 8, 10);
      final client = MockClient((r) async {
        calls++;
        throw http.ClientException('offline');
      });
      final up = PhotoUploader(api: 'https://backend', idToken: () async => 'tok', client: client, now: () => t);
      final s = newState()..trips.first.cover = key;
      up.scan(s);
      await Future<void>.delayed(Duration.zero);
      up.scan(s);
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      t = t.add(const Duration(minutes: 2));
      up.scan(s);
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
    });

    test('tanpa backend (PAYMENT_API kosong): tidak ada unggahan', () async {
      final up = PhotoUploader(api: '', client: MockClient((r) async => fail('tidak boleh memanggil')));
      expect(up.enabled, isFalse);
      expect(await up.upload(PhotoStore.put(Uint8List.fromList([1]))), isNull);
    });
  });

  group('Notifikasi push', () {
    test('event dikirim ke /api/push dengan token login', () async {
      final sent = <Map<String, dynamic>>[];
      final client = MockClient((r) async {
        expect(r.url.toString(), 'https://backend/api/push');
        expect(r.headers['Authorization'], 'Bearer tok');
        sent.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response('{"sent":1}', 200);
      });
      final push = PushService('budi', db: FakeFirebaseFirestore(), client: client, idToken: () async => 'tok', api: 'https://backend');
      await push.sendEvent({'kind': 'like', 'itineraryId': 'it1'});
      expect(sent.single, {'kind': 'like', 'itineraryId': 'it1'});
    });

    test('token HP dan pilihan notifikasi disimpan di dokumen akun', () async {
      final db = FakeFirebaseFirestore();
      final s = newState()..setSetting('social', true);
      final push = PushService('budi', db: db, api: 'https://backend');
      await push.saveToken('hp-1');
      await push.saveToken('hp-1');
      await push.savePrefs(s);
      final u = (await db.collection('users').doc('budi').get()).data()!;
      expect(u['fcmTokens'], ['hp-1'], reason: 'token yang sama tidak dobel');
      expect(u['pushPrefs'], {'social': true, 'chat': true, 'payments': true}, reason: 'pesan dari teman bawaan nyala');
    });

    test('follow tersimpan dulu, baru event push dikirim', () async {
      final db = FakeFirebaseFirestore();
      final s = newState();
      final events = <Map<String, dynamic>>[];
      s.onPushEvent = events.add;
      DataService('budi', db: db).connect(s);
      final target = s.seed.creators['rahmat']!;
      s.onFollowChanged!(target, true);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect((await db.collection('users').doc('rahmat').collection('followers').doc('budi').get()).exists, isTrue);
      expect(events.single, {'kind': 'follow', 'targetUid': 'rahmat'});
      s.onFollowChanged!(target, false);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(events.length, 1, reason: 'berhenti mengikuti tidak dikabarkan');
    });

    test('pesan chat tersimpan dulu, baru event push dikirim', () async {
      final db = FakeFirebaseFirestore();
      await db.collection('friendships').doc('ani_budi').set({'members': ['ani', 'budi']});
      final s = newState();
      final ani = Person('Ani', '@ani', s.me.tint, 'ani');
      s.friends = [ani];
      final events = <Map<String, dynamic>>[];
      s.onPushEvent = events.add;
      FriendService('budi', db: db).connect(s);
      final m = s.sendMessage(ani, 'Jadi besok?')!;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final saved = await db.collection('chats').doc('ani_budi').collection('messages').doc(m.id).get();
      expect(saved.data()?['text'], 'Jadi besok?');
      expect(events.single, {'kind': 'chat', 'friendId': 'ani', 'messageId': m.id});
    });

    test('pesan dari teman yang chatnya sedang dibuka tidak ditampilkan lagi sebagai notifikasi', () {
      final chat = {'kind': 'chat', 'fromUid': 'ani'};
      expect(PushService.hideWhileOpen(chat, 'ani'), isTrue);
      expect(PushService.hideWhileOpen(chat, 'budi'), isFalse, reason: 'chat lain yang terbuka');
      expect(PushService.hideWhileOpen(chat, null), isFalse);
      expect(PushService.hideWhileOpen({'kind': 'like'}, 'ani'), isFalse);
    });
  });
}
