import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../core/text.dart';
import 'basics.dart';
import 'motion.dart';

const kDarkIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: AppColors.surface,
  systemNavigationBarIconBrightness: Brightness.dark,
);

const kLightIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: AppColors.ink,
  systemNavigationBarIconBrightness: Brightness.light,
);

/// App bar: tombol kembali, judul rata kiri (h2), subjudul kecil, aksi di kanan.
class NgAppBar extends StatelessWidget implements PreferredSizeWidget {
  const NgAppBar({
    super.key,
    this.title,
    this.sub,
    this.back = 'arrow_back',
    this.onBack,
    this.actions = const [],
    this.rule = false,
    this.center = false,
    this.trailingTitle,
  });

  final String? title;
  final String? sub;

  /// Ikon tombol kiri ('arrow_back' atau 'close'); null = tanpa tombol.
  final String? back;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final bool rule;
  final bool center;
  final Widget? trailingTitle;

  @override
  Size get preferredSize => Size.fromHeight(rule ? 57 : 56);

  @override
  Widget build(BuildContext context) {
    final titleCol = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        if (title != null && title!.isNotEmpty)
          Semantics(
            header: true,
            child: Text(title!, style: AppText.h2, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        if (sub != null) Text(sub!, style: AppText.small.muted, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kDarkIcons,
      child: Material(
        color: AppColors.ground,
        child: SafeArea(
          bottom: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 56,
                child: Padding(
                  padding: EdgeInsets.only(left: back != null ? 4 : kMargin, right: 4),
                  child: Row(
                    children: [
                      if (back != null) IconBtn(back!, label: back == 'close' ? 'Tutup' : 'Kembali', onTap: onBack ?? () => Navigator.maybePop(context)),
                      const SizedBox(width: 4),
                      Expanded(child: titleCol),
                      if (trailingTitle != null) ...[const SizedBox(width: 8), trailingTitle!, const SizedBox(width: 8)],
                      ...actions,
                      if (center && actions.isEmpty && trailingTitle == null) const SizedBox(width: 44),
                    ],
                  ),
                ),
              ),
              if (rule) Container(height: 1, color: AppColors.rule),
            ],
          ),
        ),
      ),
    );
  }
}

/// Judul halaman akar tab: h1 rata kiri.
class TabHeader extends StatelessWidget {
  const TabHeader(this.title, {super.key, this.actions = const [], this.sub});
  final String title;
  final List<Widget> actions;
  final String? sub;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(kMargin, 12, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(title, style: AppText.h1)),
              if (sub != null) ...[const SizedBox(height: 2), Text(sub!, style: AppText.small.muted)],
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}

class SectionHead extends StatelessWidget {
  const SectionHead(this.title, {super.key, this.action, this.onAction, this.sub, this.padded = true});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final String? sub;
  final bool padded;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: padded ? kMargin : 0, right: padded ? 4 : 0),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(title, style: AppText.h2)),
              if (sub != null) ...[const SizedBox(height: 2), Text(sub!, style: AppText.small.muted)],
            ],
          ),
        ),
        if (action != null)
          Padding(
            padding: EdgeInsets.only(right: padded ? 12 : 0),
            child: TextLink(action!, onTap: onAction),
          ),
      ],
    ),
  );
}

/// Padding isi bergulir yang ikut menjauhi bar navigasi HP (gesture bar atau tombol) pada
/// layar edge-to-edge: [padding] ditambah inset bawah sistem, jadi item atau tombol terakhir
/// bisa digulir sampai di atas bar itu. Saat inset 0, hasilnya sama persis dengan [padding].
EdgeInsets withNavInset(BuildContext context, EdgeInsets padding) =>
    padding.copyWith(bottom: padding.bottom + MediaQuery.paddingOf(context).bottom);

/// Bar aksi bawah yang menempel: garis atas, isi.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 1, color: AppColors.line),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin, vertical: 12),
            child: Row(
              children: [
                for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 12), children[i]],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Ringkasan angka tanpa kotak: label kecil di atas nilai, dipisah garis vertikal.
class FactStrip extends StatelessWidget {
  const FactStrip(this.cells, {super.key});
  final List<(String, String)> cells;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(height: 1, color: AppColors.rule),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cells.length; i++) ...[
                if (i > 0) Container(width: 1, color: AppColors.rule),
                // Lebar sel mengikuti panjang isi supaya label dan nilai panjang tetap satu baris.
                Expanded(
                  flex: 12 + (cells[i].$1.length > cells[i].$2.length ? cells[i].$1.length : cells[i].$2.length),
                  child: Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 12, right: i == cells.length - 1 ? 0 : 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cells[i].$1, style: AppText.small.muted),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(cells[i].$2, style: AppText.title, maxLines: 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      Container(height: 1, color: AppColors.rule),
    ],
  );
}

/// Daftar label-nilai (struk, rincian biaya). Nilai rata kanan.
class KeyValueBox extends StatelessWidget {
  const KeyValueBox(this.rows, {super.key, this.total, this.fill = AppColors.surfaceSoft});
  final List<(String, String)> rows;
  final (String, String)? total;
  final Color fill;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      children: [
        for (final r in rows) Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: _KeyValueRow(r.$1, r.$2)),
        if (total != null) ...[
          Container(height: 1, color: AppColors.line),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(child: Text(total!.$1, style: AppText.bodyStrong)),
                const SizedBox(width: 12),
                Text(total!.$2, style: AppText.h2),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

/// Label di kiri, nilai rata kanan. Lebar dibagi sesuai panjang teks: yang pendek
/// tidak dibungkus, yang panjang membungkus di kolomnya sendiri.
class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final labelStyle = AppText.body.muted, valueStyle = AppText.body;
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String s, TextStyle st) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: st),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = tp.width.ceilToDouble() + 1;
      tp.dispose();
      return w;
    }

    return _KeyValueLayout(
      labelWidth: widthOf(label, labelStyle),
      valueWidth: widthOf(value, valueStyle),
      children: [
        Text(label, style: labelStyle),
        Text(value, style: valueStyle, textAlign: TextAlign.right),
      ],
    );
  }
}

/// Tata letak dua anak untuk [_KeyValueRow]. Dibuat sendiri (bukan LayoutBuilder) karena
/// KeyValueBox juga dipakai di dalam IntrinsicHeight (StatusView), yang butuh ukuran intrinsik.
class _KeyValueLayout extends MultiChildRenderObjectWidget {
  const _KeyValueLayout({required this.labelWidth, required this.valueWidth, required super.children});
  final double labelWidth;
  final double valueWidth;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKeyValue(labelWidth, valueWidth);

  @override
  void updateRenderObject(BuildContext context, _RenderKeyValue r) => r
    ..lw = labelWidth
    ..vw = valueWidth;
}

class _KeyValueData extends ContainerBoxParentData<RenderBox> {}

class _RenderKeyValue extends RenderBox with ContainerRenderObjectMixin<RenderBox, _KeyValueData>, RenderBoxContainerDefaultsMixin<RenderBox, _KeyValueData> {
  _RenderKeyValue(this._lw, this._vw);
  static const _gap = 12.0;

  double _lw, _vw;
  set lw(double v) {
    if (v == _lw) return;
    _lw = v;
    markNeedsLayout();
  }

  set vw(double v) {
    if (v == _vw) return;
    _vw = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _KeyValueData) child.parentData = _KeyValueData();
  }

  RenderBox get _label => firstChild!;
  RenderBox get _value => childAfter(firstChild!)!;

  /// Muat satu baris: label selebar teksnya. Nilai pendek: label mengambil sisanya.
  /// Label pendek: nilai mengambil sisanya. Dua-duanya panjang: dibagi dua.
  double _labelWidthFor(double width) {
    if (!width.isFinite) return _lw;
    final avail = (width - _gap).clamp(0.0, double.infinity);
    if (_lw + _vw <= avail) return _lw;
    if (_vw <= avail / 2) return avail - _vw;
    if (_lw <= avail / 2) return _lw;
    return avail / 2;
  }

  double _heightFor(double width, double Function(RenderBox child, double w) h) {
    final l = _labelWidthFor(width);
    final v = width.isFinite ? (width - _gap - l).clamp(0.0, double.infinity) : _vw;
    return math.max(h(_label, l), h(_value, v));
  }

  @override
  double computeMinIntrinsicWidth(double height) => _label.getMinIntrinsicWidth(height) + _gap + _value.getMinIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicWidth(double height) => _lw + _gap + _vw;

  @override
  double computeMinIntrinsicHeight(double width) => _heightFor(width, (c, w) => c.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) => _heightFor(width, (c, w) => c.getMaxIntrinsicHeight(w));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : _lw + _gap + _vw;
    final l = _labelWidthFor(width);
    final h = math.max(
      _label.getDryLayout(BoxConstraints.tightFor(width: l)).height,
      _value.getDryLayout(BoxConstraints.tightFor(width: width - _gap - l)).height,
    );
    return constraints.constrain(Size(width, h));
  }

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth ? constraints.maxWidth : _lw + _gap + _vw;
    final l = _labelWidthFor(width);
    _label.layout(BoxConstraints.tightFor(width: l), parentUsesSize: true);
    _value.layout(BoxConstraints.tightFor(width: width - _gap - l), parentUsesSize: true);
    (_label.parentData! as _KeyValueData).offset = Offset.zero;
    (_value.parentData! as _KeyValueData).offset = Offset(l + _gap, 0);
    size = constraints.constrain(Size(width, math.max(_label.size.height, _value.size.height)));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => defaultHitTestChildren(result, position: position);
}

/// Baris daftar: ikon, judul, subjudul, chevron.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    this.icon,
    required this.title,
    this.sub,
    this.trailing = const AppIcon('chevron_right', size: 20, color: AppColors.muted),
    this.danger = false,
    this.lead,
    this.onTap,
    this.padH = kMargin,
  });
  final String? icon;
  final String title;
  final String? sub;
  final Widget? trailing;
  final bool danger;
  final Widget? lead;
  final VoidCallback? onTap;
  final double padH;

  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: sub != null ? 64 : 52),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: padH, vertical: 8),
        child: Row(
          children: [
            if (lead != null) ...[
              lead!,
              const SizedBox(width: 14),
            ] else if (icon != null) ...[
              AppIcon(icon!, size: 22, color: danger ? AppColors.negative : AppColors.ink),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.body.c(danger ? AppColors.negative : AppColors.ink)),
                  if (sub != null) ...[const SizedBox(height: 2), Text(sub!, style: AppText.small.muted)],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 14), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// Blok putih bergaris tipis berisi baris yang dipisah garis (inset dari kiri).
class BoxList extends StatelessWidget {
  const BoxList({super.key, required this.children, this.inset = 48, this.padV = 2});
  final List<Widget> children;
  final double inset;
  final double padV;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    padding: EdgeInsets.symmetric(vertical: padV),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.card),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) NgDivider(inset: inset, color: AppColors.line), children[i]],
      ],
    ),
  );
}

/// Kartu putih bergaris tipis.
class NgCard extends StatelessWidget {
  const NgCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.border = AppColors.line,
    this.borderWidth = 1,
    this.onTap,
    this.fill = AppColors.surface,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color border;
  final double borderWidth;
  final VoidCallback? onTap;
  final Color fill;

  @override
  Widget build(BuildContext context) => Material(
    color: fill,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.card),
      side: BorderSide(color: border, width: borderWidth),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      focusColor: AppColors.teal.withValues(alpha: .15),
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Foto sampul selebar layar dengan tombol kotak putih di atasnya.
const _kHeroIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: AppColors.surface,
  systemNavigationBarIconBrightness: Brightness.dark,
);

/// Dipasang di slot `appBar` halaman yang dibuka dengan [HeroPhoto] (bersama
/// `extendBodyBehindAppBar: true`). Status bar HP transparan: saat diam, foto tampil sampai ke
/// atas layar. Begitu halaman digulir, tombol kembali, judul, dan teks akan lewat di bawah jam,
/// jadi status bar diberi latar krem dan ikon gelap (seperti app bar Material yang berubah warna
/// saat isi digulir). Gulirannya dibaca dari ScrollNotificationObserver milik Scaffold, cara yang
/// sama dengan AppBar, jadi isi halaman tidak perlu dibungkus.
class HeroScrim extends StatefulWidget implements PreferredSizeWidget {
  const HeroScrim({super.key});

  @override
  Size get preferredSize => Size.zero;

  @override
  State<HeroScrim> createState() => _HeroScrimState();
}

class _HeroScrimState extends State<HeroScrim> {
  ScrollNotificationObserverState? _observer;
  bool _on = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_onScroll);
    _observer = ScrollNotificationObserver.maybeOf(context);
    _observer?.addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification n) {
    // Hanya daftar utama halaman (bukan carousel atau daftar di dalamnya).
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return;
    final on = n.metrics.pixels > 8;
    if (on != _on) setState(() => _on = on);
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: top,
      child: IgnorePointer(
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: _on ? kDarkIcons : _kHeroIcons,
          child: AnimatedOpacity(
            opacity: _on ? 1 : 0,
            duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 150),
            child: const ColoredBox(color: AppColors.ground),
          ),
        ),
      ),
    );
  }
}

class HeroPhoto extends StatelessWidget {
  const HeroPhoto(this.photo, {super.key, this.height = 260, this.left = 'arrow_back', this.onLeft, this.right = const [], this.semantic});
  final String? photo;
  final double height;
  final String? left;
  final VoidCallback? onLeft;
  final List<Widget> right;
  final String? semantic;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _kHeroIcons,
      child: SizedBox(
        height: height + top,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Photo(photo, semantic: semantic),
            // gradasi tipis di atas agar ikon status bar tetap terbaca di atas foto terang
            if (top > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: top + 24,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x660C4A57), Color(0x000C4A57)]),
                  ),
                ),
              ),
            if (left != null)
              Positioned(
                left: 12,
                top: top + 12,
                child: IconBtn(left!, label: 'Kembali', bg: AppColors.surface, size: 40, onTap: onLeft ?? () => Navigator.maybePop(context)),
              ),
            if (right.isNotEmpty)
              Positioned(
                right: 12,
                top: top + 12,
                child: Row(
                  children: [
                    for (var i = 0; i < right.length; i++) ...[if (i > 0) const SizedBox(width: 8), right[i]],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ikon kecil dalam kotak (header layar status, notifikasi).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.size = 56, this.fill = AppColors.sunk, this.color = AppColors.ink, this.iconSize = 28, this.border});
  final String icon;
  final double size;
  final Color fill;
  final Color color;
  final double iconSize;
  final Color? border;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(size >= 44 ? AppRadius.card : AppRadius.inner),
      border: border != null ? Border.all(color: border!) : null,
    ),
    child: icon == 'progress_activity' ? SpinIcon(size: iconSize, color: color) : AppIcon(icon, size: iconSize, color: color),
  );
}

/// Kerangka halaman standar: latar krem, app bar, isi bergulir, bar bawah opsional.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    this.appBar,
    required this.body,
    this.bottom,
    this.scroll = true,
    this.padding = const EdgeInsets.fromLTRB(kMargin, 8, kMargin, 24),
    this.background = AppColors.ground,
  });
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottom;
  final bool scroll;
  final EdgeInsets padding;
  final Color background;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: background,
    appBar: appBar,
    bottomNavigationBar: bottom,
    body: scroll ? SingleChildScrollView(padding: padding, child: body) : Padding(padding: padding, child: body),
  );
}

/// Kolom dengan jarak seragam antar anak.
class Gap extends StatelessWidget {
  const Gap(this.gap, {super.key, required this.children, this.cross = CrossAxisAlignment.stretch});
  final double gap;
  final List<Widget> children;
  final CrossAxisAlignment cross;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: cross,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
    ],
  );
}
