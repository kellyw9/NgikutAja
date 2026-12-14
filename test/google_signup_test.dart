// Masuk dengan Google untuk akun yang BELUM terdaftar dulu otomatis membuat akun (profil + username).
// Sekarang: Login menampilkan "Akun Google ini belum terdaftar" (Daftar sekarang / Batal = akun Auth barusan
// dihapus), dan tidak ada profil atau username yang dibuat sebelum pengguna memilih "Daftar sekarang".
// Halaman Daftar punya "Daftar dengan Google"; akun yang sudah terdaftar langsung masuk dengan pesan.
// Akun yang sedang/pernah dihapus tetap ditawari lanjutkan hapus / pulihkan, bukan pendaftaran baru.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/user_profile.dart';
import 'package:ngikutaja/features/auth/account_gate_page.dart';
import 'package:ngikutaja/features/auth/interest_page.dart';
import 'package:ngikutaja/features/auth/login_page.dart';
import 'package:ngikutaja/features/auth/register_page.dart';
import 'package:ngikutaja/features/service/account_gate.dart';
import 'package:ngikutaja/features/service/user_service.dart';
import 'package:ngikutaja/features/shell/home_shell.dart';

import 'flows_test.dart' show host, newState, phone;

final now = DateTime.now();
final fresh = AuthAccount(uid: 'gBaru001', email: 'baru.sekali@gmail.com', displayName: 'Baru Sekali', createdAt: now);
final old = AuthAccount(uid: 'gLama001', email: 'lama@gmail.com', displayName: 'Lama', createdAt: DateTime(2026, 1, 1));

late FakeFirebaseFirestore db;
var discarded = 0;
UserProfile? entered;

/// Masuk Google tiruan: status akun dibaca dari Firestore palsu seperti aslinya (tanpa menulis apa pun).
void signInAs(AuthAccount a) {
  googleEntry = (app, {required fromRegister}) async {
    final kind = await accountGateOf(db, a);
    if (kind == null) {
      app.signInExternal(uid: a.uid, name: a.displayName);
    } else {
      app.setGate(a.uid, kind);
    }
    return (next: googleNext(kind, fromRegister: fromRegister), account: a, message: null);
  };
}

Future<List<String>> written() async => [
  for (final c in ['users', 'profiles', 'handles']) ...(await db.collection(c).get()).docs.map((d) => '$c/${d.id}'),
];

Future<void> tapLabel(WidgetTester tester, String label) async {
  final f = find.text(label).last;
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  final original = googleEntry;
  setUp(() async {
    db = FakeFirebaseFirestore();
    await db.doc('users/${old.uid}').set({'name': 'Lama', 'email': old.email, 'bio': '', 'handle': '@lama'});
    await db.doc('profiles/${old.uid}').set({'name': 'Lama', 'handle': '@lama', 'handleLower': '@lama', 'bio': ''});
    discarded = 0;
    entered = null;
    GateActions.override = GateActions(
      discardNewAccount: () async => discarded++,
      signOut: () async {},
      register: (a, {required name, required username, interests}) =>
          UserService(db: db).register(a.uid, name: name, email: a.email, username: username, interests: interests),
      enter: (app, uid, p) {
        entered = p;
        app.signInExternal(uid: uid, name: p.name, handle: p.handle);
      },
    );
  });
  tearDown(() {
    googleEntry = original;
    GateActions.override = null;
  });

  group('status akun saat masuk', () {
    test('akun baru tanpa profil: belum terdaftar; akun lama: terdaftar', () async {
      expect(await accountGateOf(db, fresh), AccountGateKind.unregistered);
      expect(await accountGateOf(db, old), isNull);
      expect(await written(), isNot(contains('users/${fresh.uid}')), reason: 'hanya membaca');
    });

    test('akun yang sedang dihapus atau setengah terhapus bukan pendaftaran baru', () async {
      await db.doc('profiles/hapus1').set({'name': 'Hapus', 'bio': '', 'deleted': true});
      expect(await accountGateOf(db, AuthAccount(uid: 'hapus1', createdAt: now)), AccountGateKind.deleting);
      await db.doc('users/sisa1').set({'fcmTokens': ['x']});
      expect(await accountGateOf(db, AuthAccount(uid: 'sisa1', createdAt: now)), AccountGateKind.broken);
      expect(await accountGateOf(db, AuthAccount(uid: 'kosong1', createdAt: DateTime(2025))), AccountGateKind.broken);
    });

    test('ke mana setelah masuk Google', () {
      expect(googleNext(null, fromRegister: false), GoogleNext.home);
      expect(googleNext(null, fromRegister: true), GoogleNext.home);
      expect(googleNext(AccountGateKind.unregistered, fromRegister: false), GoogleNext.notRegistered);
      expect(googleNext(AccountGateKind.unregistered, fromRegister: true), GoogleNext.signup);
      expect(googleNext(AccountGateKind.deleting, fromRegister: true), GoogleNext.gate);
      expect(googleNext(AccountGateKind.broken, fromRegister: false), GoogleNext.gate);
    });
  });

  testWidgets('akun baru via Login: pesan "belum terdaftar", tanpa profil; Batal menghapus akun Auth', (tester) async {
    await phone(tester);
    signInAs(fresh);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const LoginPage()));
    await tapLabel(tester, 'Masuk dengan Google');

    expect(find.text('Akun Google ini belum terdaftar di NgikutAja.'), findsOneWidget);
    expect(find.text('Daftar sekarang'), findsOneWidget);
    expect(s.loggedIn, isFalse);
    expect(await written(), isNot(anyElement(contains(fresh.uid))), reason: 'belum ada profil/username sebelum memilih Daftar sekarang');

    await tapLabel(tester, 'Batal');
    expect(discarded, 1, reason: 'akun Auth yang barusan terbuat dihapus');
    expect(s.gate, isNull);
    expect(find.byType(LoginPage), findsOneWidget);
    expect(await written(), isNot(anyElement(contains(fresh.uid))));
  });

  testWidgets('akun baru via Login lalu "Daftar sekarang": pilih username + setujui syarat, profil baru dibuat', (tester) async {
    await phone(tester);
    signInAs(fresh);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const LoginPage()));
    await tapLabel(tester, 'Masuk dengan Google');
    await tapLabel(tester, 'Daftar sekarang');
    expect(find.text('Lengkapi pendaftaran'), findsOneWidget);

    await tapLabel(tester, 'Daftar');
    expect(find.text('Setujui Syarat & Ketentuan untuk melanjutkan'), findsOneWidget);
    expect(await written(), isNot(anyElement(contains(fresh.uid))));

    await tapLabel(tester, 'Saya menyetujui Syarat & Ketentuan NgikutAja');
    await tapLabel(tester, 'Daftar');
    expect(entered?.handle, '@baru.sekali');
    expect(await written(), containsAll(['users/${fresh.uid}', 'profiles/${fresh.uid}', 'handles/baru.sekali']));
    expect(find.byType(InterestPage), findsOneWidget);
  });

  testWidgets('akun baru via Daftar: langsung ke Lengkapi pendaftaran', (tester) async {
    await phone(tester);
    signInAs(fresh);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const RegisterPage()));
    await tapLabel(tester, 'Daftar dengan Google');
    expect(find.text('Lengkapi pendaftaran'), findsOneWidget);
    expect(find.text('Akun Google ini belum terdaftar di NgikutAja.'), findsNothing);
    expect(await written(), isNot(anyElement(contains(fresh.uid))));
  });

  testWidgets('akun lama via Login: langsung masuk', (tester) async {
    await phone(tester);
    signInAs(old);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const LoginPage()));
    await tapLabel(tester, 'Masuk dengan Google');
    expect(find.byType(HomeShell), findsOneWidget);
    expect(s.uid, old.uid);
    expect(find.text('Akun Google ini belum terdaftar di NgikutAja.'), findsNothing);
  });

  testWidgets('akun lama via Daftar: langsung masuk dengan pesan', (tester) async {
    await phone(tester);
    signInAs(old);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const RegisterPage()));
    final button = find.text('Daftar dengan Google');
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    // Pesan tampil 3 detik: diperiksa sebelum semua animasi selesai.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Akun Google ini sudah terdaftar. Kamu langsung masuk.'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.text('Lengkapi pendaftaran'), findsNothing);
  });

  testWidgets('akun yang sedang dihapus via Daftar: tawaran lanjutkan hapus akun, bukan pendaftaran', (tester) async {
    await phone(tester);
    await db.doc('profiles/${fresh.uid}').set({'name': 'Baru', 'bio': '', 'deleted': true});
    signInAs(fresh);
    final s = newState(loggedIn: false);
    await tester.pumpWidget(host(s, const RegisterPage()));
    await tapLabel(tester, 'Daftar dengan Google');
    expect(find.text('Lanjutkan hapus akun'), findsOneWidget);
    expect(find.text('Lengkapi pendaftaran'), findsNothing);
  });
}
