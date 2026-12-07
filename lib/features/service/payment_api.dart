import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

/// Alamat backend pembayaran (folder `backend/` di repo, dipasang di Vercel), tanpa garis miring
/// di akhir. Diisi saat build: `flutter run --dart-define=PAYMENT_API=https://nama.vercel.app`.
/// Kosong = belum ada backend, aplikasi memakai pembayaran simulasi.
const paymentApi = String.fromEnvironment('PAYMENT_API');

/// Backend memakai kunci sandbox Midtrans (MIDTRANS_IS_PRODUCTION=false). Hanya mengubah teks di
/// aplikasi; yang menentukan uang sungguhan atau bukan tetap kunci di backend.
const paymentSandbox = bool.fromEnvironment('PAYMENT_SANDBOX', defaultValue: true);

/// Kegagalan dari backend pembayaran, dengan pesan yang bisa ditampilkan ke pengguna.
class PaymentApiException implements Exception {
  PaymentApiException(this.message, [this.code]);
  final String message;
  final int? code;

  @override
  String toString() => 'PaymentApiException($code): $message';
}

/// Minta halaman pembayaran Midtrans (Snap) untuk pesanan [orderId] (id dokumen `purchases`).
/// [idToken]: token login Firebase pembeli, diperiksa backend.
Future<String> createSnap({required String orderId, required String idToken, String api = paymentApi, http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .post(
          Uri.parse('$api/api/snap'),
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $idToken'},
          body: jsonEncode({'orderId': orderId}),
        )
        .timeout(const Duration(seconds: 20));
    final body = r.body.isEmpty ? const <String, dynamic>{} : jsonDecode(r.body) as Map<String, dynamic>;
    final url = body['redirect_url'];
    if (r.statusCode == 200 && url is String && url.isNotEmpty) return url;
    throw PaymentApiException(body['error'] as String? ?? 'Halaman pembayaran belum bisa dibuat.', r.statusCode);
  } finally {
    if (client == null) c.close();
  }
}

/// Buka halaman pembayaran Midtrans di dalam aplikasi (Custom Tabs di Android). Bisa diganti di tes.
Future<bool> Function(Uri url) launchPayPage = (url) => launchUrl(url, mode: LaunchMode.inAppBrowserView);
