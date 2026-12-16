import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/places.dart';
import '../../widgets/ui.dart';
import '../explore/itinerary_detail_page.dart';
import '../places/place_page.dart';
import '../service/data_service.dart' show serverReason;
import '../service/payment_api.dart';

String txDate(DateTime d) => '${d.day} ${monthsShort[d.month - 1]} ${d.year}, ${fromMinutes(d.hour * 60 + d.minute)}';

/// Catatan mode pembayaran: simulasi (tanpa backend) atau Midtrans.
Widget _payNote(AppState app) => NgBanner(
  kind: BannerKind.info,
  icon: 'info',
  text: !app.gatewayReady
      ? 'Mode simulasi: tidak ada uang sungguhan yang ditarik.'
      : paymentSandbox
      ? 'Mode uji Midtrans (sandbox): tidak ada uang sungguhan yang ditarik.'
      : 'Pembayaran diproses oleh Midtrans.',
);

/// Alasan gagal memulai pembayaran, untuk ditampilkan ke pengguna.
String _startError(Object e) => e is PaymentApiException
    ? e.message
    : e is TimeoutException
    ? 'Koneksi ke server terlalu lama.'
    : serverReason(e);

/// Isi keranjang sebelum dibayar: barang dari satu tempat dan tanggal kunjungannya.
class OrderDraft {
  const OrderDraft({required this.place, required this.lines, this.visitDate, this.trip});
  final Place place;
  final List<OrderLine> lines;
  final DateTime? visitDate;
  final Trip? trip;

  int get total => lines.fold(0, (a, l) => a + l.total);

  /// Pesanan lama untuk dibayar ulang. Null kalau tempatnya sudah tidak ada di katalog.
  static OrderDraft? of(Transaction tx, AppState app) {
    final p = placeById(tx.placeId);
    if (p == null) return null;
    return OrderDraft(place: p, lines: tx.lines, visitDate: tx.visitDate, trip: app.trips.where((t) => t.id == tx.tripId).firstOrNull);
  }
}

/// Bayar ulang pesanan gagal. Tanggal kunjungan yang sudah lewat harus dipilih lagi di halaman tempat.
void _retry(BuildContext context, Transaction tx, {bool replace = false}) {
  final app = AppScope.read(context);
  if (tx.itineraryId case final id?) {
    _openBought(context, id, then: (it) {
      final route = MaterialPageRoute<void>(builder: (_) => ItineraryCheckoutPage(it: it));
      replace ? Navigator.pushReplacement(context, route) : Navigator.push(context, route);
    });
    return;
  }
  final draft = OrderDraft.of(tx, app);
  final past = tx.visitDate != null && tx.visitDate!.isBefore(app.today);
  if (draft == null || past) {
    final p = placeById(tx.placeId);
    if (p == null) return showNgSnack(context, 'Tempat ini sudah tidak ada di katalog.');
    if (past) showNgSnack(context, 'Tanggal kunjungan sudah lewat. Pilih tanggal baru.');
    openPlace(context, p);
    return;
  }
  final route = MaterialPageRoute<void>(
    builder: (_) => PaymentPage(draft: draft, method: tx.method),
  );
  replace ? Navigator.pushReplacement(context, route) : Navigator.push(context, route);
}

/// Cari itinerary pesanan [id] (memori, lalu server) lalu jalankan [then].
Future<void> _openBought(BuildContext context, String id, {required void Function(Itinerary it) then}) async {
  final Itinerary? it;
  try {
    it = await AppScope.read(context).itineraryById(id);
  } catch (_) {
    if (context.mounted) showNgSnack(context, 'Itinerary belum bisa dibuka. Periksa koneksi lalu coba lagi.', kind: SnackKind.error);
    return;
  }
  if (!context.mounted) return;
  if (it == null) return showNgSnack(context, 'Itinerary ini sudah dihapus pembuatnya.');
  then(it);
}

/// 8.1 Beli itinerary berbayar: ringkasan, harga, lalu bayar lewat Midtrans.
class ItineraryCheckoutPage extends StatefulWidget {
  const ItineraryCheckoutPage({super.key, required this.it});
  final Itinerary it;

  @override
  State<ItineraryCheckoutPage> createState() => _ItineraryCheckoutPageState();
}

class _ItineraryCheckoutPageState extends State<ItineraryCheckoutPage> {
  bool processing = false;

  Future<void> _pay(AppState app) async {
    setState(() => processing = true);
    final tx = app.startItineraryPayment(widget.it);
    String? error;
    try {
      final url = await app.onStartGateway!(tx);
      await launchPayPage(Uri.parse(url));
    } catch (e) {
      debugPrint('Midtrans belum bisa dimulai: $e');
      error = _startError(e);
    }
    if (!mounted) return;
    setState(() => processing = false);
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PaymentStatusPage(tx: tx, fromFlow: true, startError: error)));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final it = widget.it;
    final ready = app.gatewayReady;
    return PopScope(
      canPop: !processing,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: const NgAppBar(title: 'Beli itinerary'),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
          children: [
            Gap(
              14,
              children: [
                NgCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Photo(it.cover, width: 64, height: 64, radius: AppRadius.inner, placeholderIcon: 'map'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it.title, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 4),
                            Meta('person', handleOrName(it.creator.id, it.creator.handle, it.creator.name)),
                            const SizedBox(height: 2),
                            MetaRow([('schedule', '${it.days} hari'), ('pin_drop', '${it.places} tempat')]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                KeyValueBox(
                  [('Akses itinerary ${it.days} hari', rp(it.price)), ('Biaya layanan', rp(0))],
                  total: ('Total pembayaran', rp(it.price)),
                  fill: AppColors.surface,
                ),
                Text(
                  'Sekali bayar, akses selamanya. Semua hari, peta rute, dan catatan creator terbuka di akun ini, lalu bisa diadopsi menjadi trip.',
                  style: AppText.body.muted,
                ),
                if (ready)
                  _payNote(app)
                else
                  const NgBanner(
                    kind: BannerKind.warning,
                    icon: 'info',
                    text: 'Pembelian itinerary butuh pembayaran Midtrans, dan belum tersedia di versi aplikasi ini.',
                  ),
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
            child: NgButton(
              processing ? 'Menyiapkan pembayaran...' : 'Bayar ${rp(it.price)}',
              expand: true,
              loading: processing,
              onPressed: ready && !processing ? () => _pay(app) : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Tempat, kota, dan tanggal kunjungan di bagian atas halaman pesanan.
class _PlaceHead extends StatelessWidget {
  const _PlaceHead({required this.name, required this.city, this.photo, this.visit, this.icon = 'storefront'});
  final String icon;
  final String name;
  final String city;
  final String? photo;
  final DateTime? visit;

  @override
  Widget build(BuildContext context) => NgCard(
    padding: const EdgeInsets.all(12),
    child: Row(
      children: [
        Photo(photo, width: 64, height: 64, radius: AppRadius.inner, placeholderIcon: icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: AppText.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Meta('location_on', city),
              if (visit != null) ...[const SizedBox(height: 2), Meta('calendar_today', dateLong(visit!))],
            ],
          ),
        ),
      ],
    ),
  );
}

List<(String, String)> _lineRows(List<OrderLine> lines) => [for (final l in lines) ('${l.qty} × ${l.offer.name}', rp(l.total))];

/// 8.1 Konfirmasi pesanan.
class OrderConfirmPage extends StatelessWidget {
  const OrderConfirmPage({super.key, required this.draft});
  final OrderDraft draft;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Konfirmasi pesanan'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
        children: [
          Gap(
            14,
            children: [
              _PlaceHead(name: d.place.name, city: d.place.city, photo: d.place.photo, visit: d.visitDate),
              if (d.trip != null) Meta('luggage', 'Untuk trip "${d.trip!.title}"'),
              KeyValueBox([..._lineRows(d.lines), ('Biaya layanan', rp(0))], total: ('Total pembayaran', rp(d.total)), fill: AppColors.surface),
              if (d.visitDate != null) Text('Tiket hanya berlaku pada ${dateLong(d.visitDate!)}.', style: AppText.small.muted),
              _payNote(AppScope.of(context)),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
          child: NgButton('Pilih pembayaran', expand: true, onPressed: () => push(context, PaymentPage(draft: d))),
        ),
      ),
    );
  }
}

const _methods = [
  ('account_balance_wallet', 'E-Wallet', 'GoPay, OVO, DANA'),
  ('account_balance', 'Transfer Bank', 'Virtual account bank'),
  ('qr_code_2', 'QRIS', 'Scan dari aplikasi mobile banking mana pun'),
];

/// 8.2 Pembayaran Simulasi.
class PaymentPage extends StatefulWidget {
  const PaymentPage({super.key, required this.draft, this.method = 'QRIS'});
  final OrderDraft draft;
  final String method;

  @override
  State<PaymentPage> createState() => _PaymentPageState();
}

class _PaymentPageState extends State<PaymentPage> {
  late String method = widget.method;
  bool processing = false;

  Future<void> _pay() async {
    final app = AppScope.read(context);
    if (app.gatewayReady) return _payMidtrans(app);
    final d = widget.draft;
    setState(() => processing = true);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;
    final tx = app.startPayment(d.place, d.lines, method: method, visitDate: d.visitDate, trip: d.trip);
    // Simulasi: transfer bank menunggu dibayar; QRIS dan e-wallet langsung selesai; tanpa koneksi gagal.
    if (!app.online) {
      app.completePayment(tx, success: false);
    } else if (method != 'Transfer Bank') {
      app.completePayment(tx);
    }
    setState(() => processing = false);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentStatusPage(tx: tx, offlineFail: !app.online, fromFlow: true),
      ),
    );
  }

  /// Midtrans: pesanan disimpan, halaman pembayaran dibuka, lalu status diikuti dari server.
  Future<void> _payMidtrans(AppState app) async {
    final d = widget.draft;
    setState(() => processing = true);
    final tx = app.startPayment(d.place, d.lines, method: 'Midtrans', visitDate: d.visitDate, trip: d.trip, gateway: 'midtrans');
    String? error;
    try {
      final url = await app.onStartGateway!(tx);
      await launchPayPage(Uri.parse(url));
    } catch (e) {
      debugPrint('Midtrans belum bisa dimulai: $e');
      error = _startError(e);
    }
    if (!mounted) return;
    setState(() => processing = false);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentStatusPage(tx: tx, fromFlow: true, startError: error),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.draft.total;
    final midtrans = AppScope.of(context).gatewayReady;
    return PopScope(
      canPop: !processing,
      child: Scaffold(
        backgroundColor: AppColors.ground,
        appBar: NgAppBar(title: 'Pembayaran', sub: 'Total ${rp(total)}'),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
          children: [
            Gap(
              14,
              children: [
                _payNote(AppScope.of(context)),
                if (midtrans)
                  NgCard(
                    child: Row(
                      children: [
                        const AppIcon('account_balance_wallet', color: AppColors.muted),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Metode dipilih di halaman Midtrans setelah tombol di bawah ditekan: QRIS, e-wallet, transfer bank, atau kartu.',
                            style: AppText.body,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  Text('Pilih metode pembayaran', style: AppText.h2),
                  BoxList(
                    children: [
                      for (final (icon, title, sub) in _methods)
                        Opacity(
                          opacity: processing && title != method ? .5 : 1,
                          child: Semantics(
                            inMutuallyExclusiveGroup: true,
                            checked: title == method,
                            child: Tap(
                              onTap: processing ? null : () => setState(() => method = title),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 60),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  child: Row(
                                    children: [
                                      AppIcon(icon, size: 22),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(title, style: AppText.bodyStrong),
                                            const SizedBox(height: 2),
                                            Text(sub, style: AppText.small.muted),
                                          ],
                                        ),
                                      ),
                                      RadioMark(title == method),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
            child: NgButton(
              processing ? (midtrans ? 'Menyiapkan pembayaran...' : 'Memproses pembayaran...') : 'Bayar ${rp(total)}',
              expand: true,
              loading: processing,
              onPressed: _pay,
            ),
          ),
        ),
      ),
    );
  }
}

/// Kode pesanan yang ditunjukkan di loket atau kios.
class TicketCard extends StatelessWidget {
  const TicketCard(this.tx, {super.key});
  final Transaction tx;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: AppColors.ink, width: 1.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Kode pesanan', style: AppText.small.muted),
        const SizedBox(height: 2),
        SelectableText(tx.id, style: AppText.h2),
        const SizedBox(height: 10),
        Container(height: 1, color: AppColors.line),
        const SizedBox(height: 10),
        Text(tx.placeName, style: AppText.bodyStrong),
        const SizedBox(height: 2),
        Text(tx.summary, style: AppText.body),
        if (tx.visitDate != null) ...[const SizedBox(height: 6), Meta('calendar_today', 'Berlaku ${dateLong(tx.visitDate!)}')],
      ],
    ),
  );
}

/// 8.3 Status Pembayaran: pending, berhasil, gagal.
class PaymentStatusPage extends StatefulWidget {
  const PaymentStatusPage({super.key, required this.tx, this.offlineFail = false, this.fromFlow = false, this.startError});
  final Transaction tx;
  final bool offlineFail;

  /// Midtrans: alasan halaman pembayaran belum bisa dibuat saat tombol bayar ditekan.
  final String? startError;

  /// Dibuka langsung dari alur bayar: tombol tutup kembali ke halaman tempat.
  final bool fromFlow;

  @override
  State<PaymentStatusPage> createState() => _PaymentStatusPageState();
}

class _PaymentStatusPageState extends State<PaymentStatusPage> {
  Timer? _t;
  late int left = (15 * 60 - DateTime.now().difference(widget.tx.date).inSeconds).clamp(0, 15 * 60);

  /// Midtrans: status pesanan dari Firestore (diubah backend saat notifikasi Midtrans masuk).
  StreamSubscription<(TxStatus, String, String?)>? _watch;
  late String? _error = widget.startError;
  bool _starting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_watch == null && widget.tx.viaMidtrans) _subscribe();
  }

  void _subscribe() {
    final app = AppScope.read(context);
    _watch?.cancel();
    _watch = app.onWatchPayment
        ?.call(widget.tx)
        .listen(
          (e) => app.applyPaymentUpdate(widget.tx, e.$1, method: e.$2, payUrl: e.$3),
          onError: (Object e) => debugPrint('Gagal memantau pembayaran: $e'),
        );
  }

  /// Midtrans: buat ulang halaman pembayaran lalu buka.
  Future<void> _startAgain(AppState app) async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final url = await app.onStartGateway!(widget.tx);
      // Pemantauan yang gagal karena pesanan belum tersimpan dimulai ulang.
      if (mounted) _subscribe();
      await launchPayPage(Uri.parse(url));
    } catch (e) {
      debugPrint('Midtrans belum bisa dimulai: $e');
      _error = _startError(e);
    }
    if (mounted) setState(() => _starting = false);
  }

  @override
  void initState() {
    super.initState();
    // Simulasi: hitung mundur 15 menit di HP. Midtrans: batas waktu dari Midtrans sendiri.
    if (widget.tx.status == TxStatus.pending && !widget.tx.viaMidtrans) {
      _t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => left--);
        if (left <= 0) {
          _t?.cancel();
          AppScope.read(context).completePayment(widget.tx, success: false);
        }
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _watch?.cancel();
    super.dispose();
  }

  Widget _midtransPending(AppState app, Transaction tx) {
    final hasPage = tx.payUrl != null;
    return _frame(
      StatusView(
        top: true,
        icon: 'hourglass_top',
        tone: AppColors.yellowPale,
        title: hasPage ? 'Menunggu pembayaran' : 'Halaman pembayaran belum terbuka',
        text: hasPage
            ? 'Selesaikan pembayaran di halaman Midtrans. Status di sini berubah sendiri setelah pembayaran diterima.'
            : _error ?? 'Halaman pembayaran Midtrans belum dibuat untuk pesanan ini.',
        middle: KeyValueBox([
          (tx.isItinerary ? 'Itinerary' : 'Tempat', tx.placeName),
          ('Pesanan', tx.summary),
          ('Metode pembayaran', tx.method == 'Midtrans' ? 'Dipilih di halaman Midtrans' : tx.method),
          ('Total', rp(tx.amount)),
        ], fill: AppColors.surface),
        actions: [
          if (hasPage)
            NgButton('Buka halaman pembayaran', icon: 'north_east', expand: true, onPressed: () => launchPayPage(Uri.parse(tx.payUrl!)))
          else if (app.onStartGateway != null)
            NgButton(
              _starting ? 'Menyiapkan pembayaran...' : 'Coba lagi',
              expand: true,
              loading: _starting,
              onPressed: _starting ? null : () => _startAgain(app),
            ),
          NgButton('Tutup', kind: BtnKind.secondary, expand: true, onPressed: _close),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final tx = widget.tx;
    switch (tx.status) {
      case TxStatus.pending when tx.viaMidtrans:
        return _midtransPending(app, tx);
      case TxStatus.pending:
        final mm = (left ~/ 60).toString().padLeft(2, '0'), ss = (left % 60).toString().padLeft(2, '0');
        return _frame(
          StatusView(
            top: true,
            icon: 'hourglass_top',
            tone: AppColors.yellowPale,
            title: 'Menunggu pembayaran',
            text: 'Selesaikan transaksi dalam $mm.$ss menit. Status akan diperbarui otomatis setelah pembayaran diterima.',
            middle: KeyValueBox([
              ('Tempat', tx.placeName),
              ('Pesanan', tx.summary),
              ('Metode pembayaran', tx.method),
              ('Total transfer', rp(tx.amount)),
            ], fill: AppColors.surface),
            actions: [
              NgButton(
                'Cek status transaksi',
                kind: BtnKind.secondary,
                icon: 'sync',
                expand: true,
                onPressed: () => showNgSnack(context, 'Belum ada pembayaran masuk untuk ${tx.id}.'),
              ),
              NgButton(
                'Simulasikan bayar berhasil',
                expand: true,
                onPressed: () {
                  _t?.cancel();
                  app.completePayment(tx);
                },
              ),
            ],
          ),
        );
      case TxStatus.berhasil when tx.isItinerary:
        return _frame(
          StatusView(
            top: true,
            celebrate: true,
            icon: 'check',
            tone: AppColors.positivePale,
            iconColor: AppColors.positiveInk,
            title: 'Pembayaran berhasil! Itinerary sudah terbuka',
            text: 'Semua hari di "${tx.placeName}" sekarang bisa dilihat dan diadopsi dari akun ini.',
            middle: KeyValueBox([
              ('Kode pesanan', tx.id),
              ('Waktu transaksi', txDate(tx.date)),
              ('Metode pembayaran', tx.method),
              ('Total bayar', rp(tx.amount)),
            ], fill: AppColors.surface),
            actions: [
              NgButton(
                'Adopt sekarang',
                icon: 'luggage',
                expand: true,
                onPressed: () => _openBought(context, tx.itineraryId!, then: (it) => startAdopt(context, it)),
              ),
              NgButton('Lihat itinerary', kind: BtnKind.secondary, expand: true, onPressed: () => _viewItinerary(tx)),
            ],
          ),
        );
      case TxStatus.berhasil:
        return _frame(
          StatusView(
            top: true,
            celebrate: true,
            icon: 'check',
            tone: AppColors.positivePale,
            iconColor: AppColors.positiveInk,
            title: 'Pembayaran berhasil',
            text: 'Tunjukkan kode pesanan di loket ${tx.placeName} saat datang.',
            middle: Gap(
              12,
              children: [
                TicketCard(tx),
                KeyValueBox([('Waktu transaksi', txDate(tx.date)), ('Metode pembayaran', tx.method), ('Total bayar', rp(tx.amount))], fill: AppColors.surface),
              ],
            ),
            actions: [
              NgButton(
                'Lihat semua pesanan',
                kind: BtnKind.secondary,
                expand: true,
                onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const PurchaseHistoryPage())),
              ),
              NgButton('Selesai', expand: true, onPressed: _close),
            ],
          ),
        );
      case TxStatus.gagal:
        return _frame(
          StatusView(
            top: true,
            icon: 'close',
            tone: AppColors.negativePale,
            iconColor: AppColors.negativeInk,
            title: 'Pembayaran gagal',
            text: tx.viaMidtrans
                ? 'Pembayaran dibatalkan, ditolak, atau melewati batas waktu di Midtrans. Tidak ada saldo yang ditarik.'
                : widget.offlineFail
                ? 'Koneksi terputus sebelum transaksi selesai. Tidak ada saldo yang ditarik.'
                : 'Waktu pembayaran telah habis sebelum transaksi selesai. Tidak ada saldo yang ditarik.',
            middle: KeyValueBox([
              (tx.isItinerary ? 'Itinerary' : 'Tempat', tx.placeName),
              ('Pesanan', tx.summary),
              ('Metode pembayaran', tx.method),
              ('Total tagihan', rp(tx.amount)),
            ], fill: AppColors.surface),
            actions: [
              NgButton('Kembali', kind: BtnKind.secondary, expand: true, onPressed: _close),
              NgButton('Coba bayar lagi', expand: true, onPressed: () => _retry(context, tx, replace: true)),
            ],
          ),
        );
    }
  }

  void _close() => widget.fromFlow ? _closeFlow(Navigator.of(context)) : Navigator.pop(context);

  /// Kembali ke halaman itinerary yang dibeli; kalau alur beli tidak dimulai dari sana, buka halamannya.
  Future<void> _viewItinerary(Transaction tx) async {
    final nav = Navigator.of(context);
    final app = AppScope.read(context);
    Itinerary? it;
    try {
      it = await app.itineraryById(tx.itineraryId!);
    } catch (_) {}
    var atItinerary = false;
    nav.popUntil((r) => (atItinerary = r.settings.name == 'itinerary') || r.isFirst);
    if (!atItinerary && it != null) pushItinerary(nav, app, it);
  }

  Widget _frame(Widget child) => Scaffold(
    backgroundColor: AppColors.ground,
    appBar: NgAppBar(back: 'close', onBack: _close),
    body: child,
  );
}

/// Tutup alur pembayaran sampai halaman tempat atau itinerary. Kalau tidak ada, sampai halaman pertama.
void _closeFlow(NavigatorState nav) => nav.popUntil((r) => r.settings.name == 'place' || r.settings.name == 'itinerary' || r.isFirst);

PillKind _pill(TxStatus s) => switch (s) {
  TxStatus.berhasil => PillKind.positive,
  TxStatus.gagal => PillKind.negative,
  TxStatus.pending => PillKind.warning,
};

/// 8.4 Pesanan saya: tiket tempat wisata yang pernah dipesan.
class PurchaseHistoryPage extends StatelessWidget {
  const PurchaseHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final list = app.transactions;
    return Scaffold(
      backgroundColor: AppColors.ground,
      // Daftar kosong: ajakan ada di tengah layar. Sudah ada pesanan: tetap bisa membeli tiket lagi dari app bar.
      appBar: NgAppBar(
        title: 'Pesanan saya',
        actions: [
          if (list.isNotEmpty)
            NgButton('Beli tiket', kind: BtnKind.text, size: BtnSize.md, onPressed: () => push(context, const PlacesPage())),
        ],
      ),
      body: list.isEmpty
          ? EmptyState(
              icon: 'local_activity',
              title: 'Belum ada pesanan',
              text: 'Tiket masuk dan itinerary berbayar yang kamu beli tercatat di sini.',
              action: NgButton('Lihat tempat wisata', kind: BtnKind.secondary, onPressed: () => push(context, const PlacesPage())),
            )
          : ListView.separated(
              padding: withNavInset(context, const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16)),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final t = list[i];
                return NgCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () => push(context, TransactionDetailPage(tx: t)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Photo(t.photo, width: 52, height: 52, radius: AppRadius.inner, placeholderIcon: t.isItinerary ? 'map' : 'storefront'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t.placeName, style: AppText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 2),
                            Text(t.summary, style: AppText.small, maxLines: 2, overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 2),
                            Text(
                              t.isItinerary ? 'Itinerary, ${txDate(t.date)}' : t.visitDate != null ? 'Berlaku ${dateShort(t.visitDate!)}' : txDate(t.date),
                              style: AppText.small.muted,
                            ),
                            const SizedBox(height: 6),
                            Pill(t.status.label, kind: _pill(t.status)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(rp(t.amount), style: AppText.bodyStrong),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

/// 8.5 Detail pesanan.
class TransactionDetailPage extends StatelessWidget {
  const TransactionDetailPage({super.key, required this.tx});
  final Transaction tx;

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    final place = placeById(tx.placeId);
    return Scaffold(
      backgroundColor: AppColors.ground,
      appBar: const NgAppBar(title: 'Detail pesanan'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 16),
        children: [
          Gap(
            14,
            children: [
              if (tx.status == TxStatus.berhasil && !tx.isItinerary) TicketCard(tx) else _PlaceHead(name: tx.placeName, city: tx.city, photo: tx.photo, visit: tx.visitDate, icon: tx.isItinerary ? 'map' : 'storefront'),
              KeyValueBox(_lineRows(tx.lines), total: ('Total pembayaran', rp(tx.amount)), fill: AppColors.surface),
              KeyValueBox([
                ('ID transaksi', tx.id),
                ('Waktu transaksi', txDate(tx.date)),
                ('Metode pembayaran', tx.method),
                ('Status', tx.status.label),
              ], fill: AppColors.surface),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
          child: switch (tx.status) {
            TxStatus.berhasil when tx.isItinerary => NgButton(
              'Buka itinerary',
              kind: BtnKind.secondary,
              expand: true,
              onPressed: () => _openBought(context, tx.itineraryId!, then: (it) => openItinerary(context, it)),
            ),
            TxStatus.berhasil => NgButton(
              'Lihat tempat',
              kind: BtnKind.secondary,
              expand: true,
              onPressed: place == null ? null : () => openPlace(context, place),
            ),
            TxStatus.pending => NgButton('Lanjutkan pembayaran', expand: true, onPressed: () => push(context, PaymentStatusPage(tx: tx))),
            TxStatus.gagal => NgButton('Coba bayar lagi', expand: true, onPressed: () => _retry(context, tx)),
          },
        ),
      ),
    );
  }
}
