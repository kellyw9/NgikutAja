import 'package:flutter/material.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../core/text.dart';
import 'basics.dart';
import 'motion.dart';

enum BannerKind { warning, error, info, offline, success }

class NgBanner extends StatelessWidget {
  const NgBanner({super.key, this.kind = BannerKind.warning, this.title, this.text, this.action, this.onAction, this.icon, this.lead});
  final BannerKind kind;

  /// Pengganti ikon, misalnya centang beranimasi di banner check-in berhasil.
  final Widget? lead;
  final String? title;
  final String? text;
  final String? action;
  final VoidCallback? onAction;
  final String? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, ic) = switch (kind) {
      BannerKind.warning => (AppColors.yellowPale, AppColors.ink, 'warning'),
      BannerKind.error => (AppColors.negativePale, AppColors.negativeInk, 'error'),
      BannerKind.info => (AppColors.tealPale, AppColors.ink, 'info'),
      BannerKind.offline => (AppColors.ink, AppColors.white, 'cloud_off'),
      BannerKind.success => (AppColors.positivePale, AppColors.positiveInk, 'check_circle'),
    };
    final offline = kind == BannerKind.offline;
    // Teks panjang membuat aksi di kanan terjepit, jadi aksinya turun ke bawah teks.
    final below = action != null && (title?.length ?? 0) + (text?.length ?? 0) > 60;
    final trailing = action != null && !below;
    Widget actionButton(Alignment align) => Semantics(
      button: true,
      child: InkWell(
        onTap: onAction,
        borderRadius: BorderRadius.circular(4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Align(
            alignment: align,
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: trailing ? 8 : 0),
              child: Text(action!, style: AppText.bodyStrong.c(fg)),
            ),
          ),
        ),
      ),
    );
    final padding = offline
        ? const EdgeInsets.symmetric(horizontal: kMargin, vertical: 10)
        : trailing
        ? const EdgeInsets.fromLTRB(12, 1, 4, 1)
        : below
        ? const EdgeInsets.fromLTRB(12, 12, 12, 0)
        : const EdgeInsets.all(12);
    // Saat aksi di kanan, isi diberi jarak sendiri supaya sejajar dengan area ketuk 44.
    final inner = trailing ? const EdgeInsets.symmetric(vertical: 11) : EdgeInsets.zero;
    return Semantics(
      liveRegion: kind == BannerKind.error,
      container: true,
      child: Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: bg, borderRadius: offline ? null : BorderRadius.circular(AppRadius.card)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: inner,
              child: lead ?? AppIcon(icon ?? ic, size: 20, color: fg),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: inner,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null) Text(title!, style: AppText.bodyStrong.c(fg)),
                    if (title != null && text != null) const SizedBox(height: 2),
                    if (text != null) Text(text!, style: (offline ? AppText.small : AppText.body).c(fg)),
                    if (below) actionButton(Alignment.centerLeft),
                  ],
                ),
              ),
            ),
            if (trailing) ...[const SizedBox(width: 2), actionButton(Alignment.center)],
          ],
        ),
      ),
    );
  }
}

enum SnackKind { neutral, success, error }

void showNgSnack(BuildContext context, String text, {SnackKind kind = SnackKind.neutral, String? action, VoidCallback? onAction}) {
  final (bg, ic) = switch (kind) {
    SnackKind.neutral => (AppColors.ink, null),
    SnackKind.success => (AppColors.positive, 'check_circle'),
    SnackKind.error => (AppColors.negative, 'error'),
  };
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: bg,
      elevation: 0,
      margin: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
      duration: Duration(seconds: action != null ? 6 : 3),
      content: Row(
        children: [
          if (ic != null) ...[AppIcon(ic, size: 20, color: AppColors.white, filled: true), const SizedBox(width: 12)],
          Expanded(child: Text(text, style: AppText.body.white)),
          if (action != null) ...[
            const SizedBox(width: 12),
            Semantics(
              button: true,
              child: InkWell(
                onTap: () {
                  m.hideCurrentSnackBar();
                  onAction?.call();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(action, style: AppText.bodyStrong.c(kind == SnackKind.neutral ? AppColors.yellow : AppColors.white)),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Bottom sheet: pegangan, judul kiri + tombol tutup, isi dengan jarak 16.
///
/// [dispose]: controller milik isi sheet. Dibuang setelah sheet benar-benar hilang dari layar
/// (animasi tutup selesai), bukan saat Future-nya selesai, supaya TextField tidak memakai
/// controller yang sudah dibuang.
Future<T?> showNgSheet<T>(
  BuildContext context, {
  String? title,
  String? sub,
  required WidgetBuilder builder,
  bool scroll = false,
  List<ChangeNotifier> dispose = const [],
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surface,
    barrierColor: AppColors.scrim,
    elevation: 0,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet))),
    builder: (ctx) {
      final body = dispose.isEmpty ? builder(ctx) : _DisposeWith(controllers: dispose, child: builder(ctx));
      final content = Padding(padding: const EdgeInsets.fromLTRB(kMargin, 12, kMargin, 8), child: body);
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 8),
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.control, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(kMargin, 4, 4, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(header: true, child: Text(title, style: AppText.h2)),
                              if (sub != null) ...[const SizedBox(height: 2), Text(sub, style: AppText.small.muted)],
                            ],
                          ),
                        ),
                      ),
                      IconBtn('close', label: 'Tutup', onTap: () => Navigator.pop(ctx)),
                    ],
                  ),
                )
              else
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: IconBtn('close', label: 'Tutup', onTap: () => Navigator.pop(ctx)),
                  ),
                ),
              if (scroll) Flexible(child: SingleChildScrollView(child: content)) else content,
            ],
          ),
        ),
      );
    },
  );
}

/// Membuang [controllers] saat widget ini keluar dari pohon widget.
class _DisposeWith extends StatefulWidget {
  const _DisposeWith({required this.controllers, required this.child});
  final List<ChangeNotifier> controllers;
  final Widget child;

  @override
  State<_DisposeWith> createState() => _DisposeWithState();
}

class _DisposeWithState extends State<_DisposeWith> {
  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class DialogAction {
  const DialogAction(this.label, {this.kind = BtnKind.secondary, this.value});
  final String label;
  final BtnKind kind;
  final Object? value;
}

/// Dialog: radius 12, tombol bertumpuk selebar dialog, aksi utama di atas.
Future<Object?> showNgDialog(BuildContext context, {String? icon, required String title, required String body, required List<DialogAction> actions}) {
  return showDialog<Object?>(
    context: context,
    barrierColor: AppColors.scrim,
    builder: (ctx) => Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.dialog)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 326),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (icon != null) ...[
                AppIcon(icon, size: 28, color: const {'delete', 'logout', 'person_remove'}.contains(icon) ? AppColors.negative : AppColors.ink),
                const SizedBox(height: 10),
              ],
              Semantics(header: true, child: Text(title, style: AppText.h2)),
              const SizedBox(height: 10),
              Text(body, style: AppText.body.muted),
              const SizedBox(height: 20),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                NgButton(actions[i].label, kind: actions[i].kind, size: BtnSize.md, expand: true, onPressed: () => Navigator.pop(ctx, actions[i].value ?? i)),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// Empty state: ikon dalam kotak sunk, judul, kalimat, satu aksi.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.text, this.action, this.height = 260});
  final String icon;
  final String title;
  final String text;
  final Widget? action;
  final double height;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: height),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(AppRadius.card)),
            child: AppIcon(icon, size: 28),
          ),
          const SizedBox(height: 10),
          Text(title, style: AppText.h2, textAlign: TextAlign.center),
          const SizedBox(height: 10),
          Text(text, style: AppText.body.muted, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

class ErrorBlock extends StatelessWidget {
  const ErrorBlock(this.text, {super.key, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: AppColors.line),
    ),
    child: Row(
      children: [
        const AppIcon('error', size: 20, color: AppColors.negative),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Gagal memuat', style: AppText.bodyStrong),
              const SizedBox(height: 2),
              Text(text, style: AppText.small.muted),
            ],
          ),
        ),
        NgButton('Coba lagi', kind: BtnKind.text, size: BtnSize.md, onPressed: onRetry),
      ],
    ),
  );
}

Widget _bar(double w, [double h = 14]) => Container(
  width: w,
  height: h,
  decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(4)),
);

/// Skeleton datar seukuran Card Wisata (tanpa shimmer).
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Memuat itinerary',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 210,
          decoration: BoxDecoration(color: AppColors.sunk, borderRadius: BorderRadius.circular(AppRadius.card)),
        ),
        const SizedBox(height: 10),
        _bar(280, 18),
        const SizedBox(height: 8),
        _bar(200, 18),
        const SizedBox(height: 8),
        _bar(220, 12),
        const SizedBox(height: 10),
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(color: AppColors.sunk, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            _bar(120, 12),
            const Spacer(),
            _bar(90, 12),
          ],
        ),
      ],
    ),
  );
}

/// Layar status penuh (proses, berhasil, gagal): ikon dalam kotak, judul h1, kalimat, aksi di bawah.
class StatusView extends StatelessWidget {
  const StatusView({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.text,
    this.iconColor = AppColors.ink,
    this.middle,
    required this.actions,
    this.top = false,
    this.celebrate = false,
  });
  final String icon;
  final Color tone;
  final Color iconColor;
  final String title;
  final String text;
  final Widget? middle;
  final List<Widget> actions;

  /// true: isi mulai dari atas (status pembayaran), false: di tengah.
  final bool top;

  /// Momen berhasil: ikon membesar, lalu judul dan rincian muncul berurutan.
  final bool celebrate;

  Widget _in(int step, Widget w) => celebrate
      ? Entrance(
          delay: Duration(milliseconds: 120 + 70 * step),
          child: w,
        )
      : w;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(kMargin, top ? 28 : 24, kMargin, 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight - (top ? 52 : 48)),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!top) const Spacer(),
                () {
                  final box = Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(AppRadius.card)),
                    child: icon == 'progress_activity'
                        ? SpinIcon(size: 28, color: iconColor)
                        : celebrate && icon == 'check'
                        ? DrawnCheck(size: 32, color: iconColor, delay: const Duration(milliseconds: 260))
                        : AppIcon(icon, size: 28, color: iconColor),
                  );
                  return celebrate ? PopIn(child: box) : box;
                }(),
                const SizedBox(height: 20),
                _in(0, Semantics(liveRegion: true, child: Text(title, style: AppText.h1))),
                const SizedBox(height: 6),
                _in(1, Text(text, style: AppText.body.muted)),
                if (middle != null) ...[const SizedBox(height: 16), _in(2, middle!)],
                const Spacer(),
                const SizedBox(height: 20),
                for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(height: 12), actions[i]],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Peringatan kecil satu baris di bawah stop (jam buka, jarak). Tidak memblokir apa pun.
class WarningNote extends StatelessWidget {
  const WarningNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Warna peringatan mengikuti banner: dasar kuning pucat, ikon tinta.
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AppColors.yellowPale, borderRadius: BorderRadius.circular(4)),
          child: const AppIcon('warning', size: 14),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: AppText.small)),
      ],
    ),
  );
}
