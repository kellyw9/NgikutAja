
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class FirebaseMessagingService {
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  Future<String?> getFCMToken() async {
    final settings = await _messaging.requestPermission();

    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      print('Notifikasi tidak diizinkan.');
      return null;
    }

    final token = await _messaging.getToken();

    if (token == null) return null;

    print('FCM Token berhasil diperoleh.');

    return token;
  }

  // Menyimpan token ke Firestore
  Future<void> saveFCMToken() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      print('Pengguna belum login.');
      return;
    }

    final token = await getFCMToken();

    if (token == null) return;

    await _saveTokenToFirestore(user.uid, token);
  }

  // Menyimpan atau memperbarui token
  Future<void> _saveTokenToFirestore(
    String uid,
    String token,
  ) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .set({
      'fcmToken': token,
      'tokenUpdatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    print('FCM Token berhasil disimpan ke Firestore.');
  }

  // Mendengarkan perubahan FCM Token
  void listenTokenRefresh() {
    _messaging.onTokenRefresh.listen((newToken) async {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) return;

      try {
        await _saveTokenToFirestore(user.uid, newToken);
        print('FCM Token berhasil diperbarui.');
      } catch (e) {
        print('Gagal memperbarui FCM Token: $e');
      }
    });
  }
}
