import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuth;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../../data/app_state.dart';
import 'payment_api.dart' show paymentApi;

/// Notifikasi push lewat Firebase Cloud Messaging (FCM).
///
/// HP ini menyimpan tokennya di `users/{uid}.fcmTokens`, beserta pilihan notifikasi di
/// `users/{uid}.pushPrefs` (dari Pengaturan). Yang mengirim push adalah backend `backend/`:
/// `/api/push` untuk like, komentar, pengikut baru, dan pesan dari teman (dicek dulu bahwa
/// kejadiannya ada di Firestore), dan `/api/notify` untuk pembayaran Midtrans yang berhasil.
/// Tanpa backend (PAYMENT_API kosong) tidak ada pengirim, jadi HP tidak didaftarkan.
class PushService {
  PushService(
    this.uid, {
    fs.FirebaseFirestore? db,
    this.client,
    Future<String?> Function()? idToken,
    this.api = paymentApi,
    this.messaging,
  }) : _db = db ?? fs.FirebaseFirestore.instance,
       _idToken = idToken ?? (() async => FirebaseAuth.instance.currentUser?.getIdToken());

  final String uid;
  final String api;
  final fs.FirebaseFirestore _db;
  /// Bisa diganti di tes.
  final http.Client? client;
  final FirebaseMessaging? messaging;
  final Future<String?> Function() _idToken;

  static StreamSubscription<String>? _refreshSub;
  static StreamSubscription<RemoteMessage>? _foregroundSub;
  static final _local = FlutterLocalNotificationsPlugin();
  static bool _localReady = false;

  /// Teman yang chatnya sedang terbuka (dari AppState), supaya pesannya tidak muncul lagi sebagai notifikasi.
  static String? Function()? _openChat;

  /// Sama dengan channelId yang dikirim backend (backend/lib/push.js).
  static const _channel = AndroidNotificationChannel(
    'account_activity',
    'Aktivitas akun',
    description: 'Like, komentar, pengikut baru, pesan dari teman, dan status pembayaran',
    importance: Importance.high,
  );

  fs.DocumentReference<Map<String, dynamic>> get _user => _db.collection('users').doc(uid);

  /// Sambungkan hook AppState lalu daftarkan HP ini. Kegagalan FCM tidak mengganggu aplikasi.
  void connect(AppState app) {
    app.onSettingChanged = (key, _) {
      if (!app.writesAs(uid)) return;
      if (key == 'social' || key == 'chat' || key == 'payments') savePrefs(app).catchError((Object e) => debugPrint('Gagal menyimpan pilihan notifikasi: $e'));
    };
    app.onPushEvent = (event) {
      if (app.writesAs(uid)) sendEvent(event);
    };
    app.onSigningOut = removeToken;
    _openChat = () => app.openChatWith;
    if (api.isEmpty || kIsWeb) return;
    unawaited(_register(app));
  }

  Future<void> _register(AppState app) async {
    try {
      final m = messaging ?? FirebaseMessaging.instance;
      // Android 13 ke atas menampilkan dialog izin notifikasi.
      final perm = await m.requestPermission();
      // Channel dibuat sejak awal, supaya push yang datang saat aplikasi tertutup masuk ke channel ini.
      await _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_channel);
      // Dialog izin bisa lama terbuka: akun sudah keluar = tidak ada yang ditulis.
      if (!app.writesAs(uid)) return;
      await savePrefs(app);
      if (perm.authorizationStatus == AuthorizationStatus.denied) return;
      // getToken dan onTokenRefresh ditandai usang di firebase_messaging 17 (diganti register dan
      // onRegistered, yang memberi Firebase Installation ID). Backend mengirim lewat firebase-admin
      // ke token pendaftaran, jadi yang dipakai tetap token biasa.
      // ignore: deprecated_member_use
      final token = await m.getToken();
      if (token != null && app.writesAs(uid)) await saveToken(token);
      await _refreshSub?.cancel();
      // ignore: deprecated_member_use
      // Token baru setelah keluar akun (atau jadi tamu) tidak ditulis ke dokumen akun lama.
      _refreshSub = m.onTokenRefresh.listen((t) {
        if (app.writesAs(uid)) saveToken(t).catchError((Object e) => debugPrint('Gagal menyimpan token FCM: $e'));
      });
      await _foregroundSub?.cancel();
      // Saat aplikasi terbuka, Android tidak menampilkan push sendiri: ditampilkan lewat notifikasi lokal.
      _foregroundSub = FirebaseMessaging.onMessage.listen(_showForeground);
    } catch (e) {
      debugPrint('FCM belum aktif: $e');
    }
  }

  Future<void> saveToken(String token) => _user.set({
    'fcmTokens': fs.FieldValue.arrayUnion([token]),
  }, fs.SetOptions(merge: true));

  /// Sebelum keluar akun: HP ini tidak lagi menerima push untuk akun tersebut.
  Future<void> removeToken() async {
    if (api.isEmpty || kIsWeb) return;
    try {
      // ignore: deprecated_member_use
      final token = await (messaging ?? FirebaseMessaging.instance).getToken();
      if (token == null) return;
      await _user.set({
        'fcmTokens': fs.FieldValue.arrayRemove([token]),
      }, fs.SetOptions(merge: true)).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Gagal melepas token FCM: $e');
    }
  }

  /// Pilihan di Pengaturan, dibaca backend sebelum mengirim push.
  Future<void> savePrefs(AppState app) => _user.set({
    'pushPrefs': {
      'social': app.settings['social'] ?? false,
      'chat': app.settings['chat'] ?? true,
      'payments': app.settings['payments'] ?? true,
    },
  }, fs.SetOptions(merge: true));

  /// Beri tahu backend ada kejadian yang perlu dikabarkan ke orang lain. Gagal = tidak ada push, bukan error.
  /// Contoh: `{'kind': 'like', 'itineraryId': '...'}`, `{'kind': 'comment', 'commentId': '...'}`,
  /// `{'kind': 'follow', 'targetUid': '...'}`, `{'kind': 'chat', 'friendId': '...', 'messageId': '...'}`.
  Future<void> sendEvent(Map<String, dynamic> event) async {
    if (api.isEmpty) return;
    final c = client ?? http.Client();
    try {
      final token = await _idToken();
      if (token == null) return;
      final r = await c
          .post(
            Uri.parse('$api/api/push'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
            body: jsonEncode(event),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) debugPrint('Push ${event['kind']} ditolak: ${r.statusCode} ${r.body}');
    } catch (e) {
      debugPrint('Push ${event['kind']} gagal: $e');
    } finally {
      if (client == null) c.close();
    }
  }

  /// Push yang tidak perlu ditampilkan saat aplikasi terbuka: pesan dari teman yang chatnya sedang dibuka.
  @visibleForTesting
  static bool hideWhileOpen(Map<String, dynamic> data, String? openChat) =>
      data['kind'] == 'chat' && openChat != null && data['fromUid'] == openChat;

  static Future<void> _showForeground(RemoteMessage m) async {
    final n = m.notification;
    if (n == null || hideWhileOpen(m.data, _openChat?.call())) return;
    // Pesan beruntun dari satu teman memakai id yang sama, jadi yang terbaru menggantikan yang lama.
    final id = m.data['kind'] == 'chat' ? 'chat_${m.data['fromUid']}'.hashCode : m.messageId.hashCode;
    try {
      if (!_localReady) {
        await _local.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
        _localReady = true;
      }
      await _local.show(
        id: id,
        title: n.title,
        body: n.body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'account_activity',
            'Aktivitas akun',
            channelDescription: 'Like, komentar, pengikut baru, pesan dari teman, dan status pembayaran',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Notifikasi push tidak bisa ditampilkan: $e');
    }
  }
}
