import 'dart:async';

import 'package:flutter/material.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../core/text.dart';
import '../data/app_state.dart';

enum _Phase { hidden, offline, backOnline }

/// Banner koneksi global, dipasang sekali di `MaterialApp.builder`.
///
/// Tidak membuat listener sendiri: status dibaca dari [AppState.online], yang diisi
/// satu listener koneksi (tervalidasi) milik AppState. Banner hanya bereaksi pada
/// PERUBAHAN status, jadi pindah halaman atau rebuild tidak memunculkan pesan lagi.
///
/// - offline: "Anda sedang offline", tetap tampil selama masih offline.
/// - offline -> online: "Anda kembali online" tampil 3 detik lalu hilang.
/// - dibuka dalam keadaan online: tidak ada pesan.
class ConnectivityBanner extends StatefulWidget {
  const ConnectivityBanner({super.key, required this.child});
  final Widget child;

  @override
  State<ConnectivityBanner> createState() => _ConnectivityBannerState();
}

class _ConnectivityBannerState extends State<ConnectivityBanner> {
  _Phase _phase = _Phase.hidden;
  bool? _last;
  Timer? _hideTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final online = AppScope.of(context).online;
    final last = _last;
    _last = online;
    if (last == online) return; // AppState berubah karena hal lain: abaikan.
    _hideTimer?.cancel();
    if (!online) {
      _phase = _Phase.offline;
    } else if (last == false) {
      _phase = _Phase.backOnline;
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _phase = _Phase.hidden);
      });
    } else {
      _phase = _Phase.hidden;
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showing = _phase != _Phase.hidden;
    final offline = _phase == _Phase.offline;
    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: showing
              ? Semantics(
                  liveRegion: true,
                  container: true,
                  child: Material(
                    color: offline ? AppColors.ink : AppColors.positiveInk,
                    child: SizedBox(
                      width: double.infinity,
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AppIcon(offline ? 'cloud_off' : 'check_circle', size: 16, color: AppColors.white),
                              const SizedBox(width: 8),
                              Text(
                                offline ? 'Anda sedang offline' : 'Anda kembali online',
                                style: AppText.smallStrong.c(AppColors.white),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        // Saat banner tampil, ia sudah menutupi status bar: halaman di bawahnya tidak perlu inset atas lagi.
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: showing, child: widget.child)),
      ],
    );
  }
}
