import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;

/// Alamat streaming yang dipakai: mp31 (96 kbps, bitrate tetap) dari Jamendo, lebih kecil dan cepat
/// dilompati daripada mp32. Postingan lama yang tersimpan dengan mp32 ikut dialihkan.
String streamUrl(String url) => url.replaceFirst('format=mp32', 'format=mp31');

/// Pemutar satu bagian lagu (detik [start] sampai [end]) lewat ExoPlayer (just_audio). Bagian yang
/// sama tidak dimuat ulang; ganti lagu atau bagian memuat sumber baru.
class ClipPlayer {
  ja.AudioPlayer? _p;
  String? _key;

  /// Nomor permintaan putar terakhir. Pemuatan yang dibatalkan permintaan lebih baru diabaikan.
  int _gen = 0;

  /// Selesai memutar bagian tanpa diulang (pratinjau): dipakai untuk mengganti ikon putar.
  VoidCallback? onComplete;
  StreamSubscription<ja.ProcessingState>? _done;

  Future<void> play(String url, {required int start, required int end, bool loop = true}) async {
    final p = _p ??= ja.AudioPlayer();
    _done ??= p.processingStateStream.listen((s) {
      if (s == ja.ProcessingState.completed) onComplete?.call();
    });
    final u = streamUrl(url);
    final key = '$u|$start|$end|$loop';
    final gen = ++_gen;
    try {
      if (key != _key) {
        _key = key;
        // Langsung dimuat sebagai potongan (sekali muat), bukan seluruh lagu lalu dipotong.
        await p.setLoopMode(loop ? ja.LoopMode.one : ja.LoopMode.off);
        await p.setAudioSource(
          ja.ClippingAudioSource(child: ja.AudioSource.uri(Uri.parse(u)), start: Duration(seconds: start), end: Duration(seconds: end)),
        );
      } else if (p.processingState == ja.ProcessingState.completed) {
        await p.seek(Duration.zero);
      }
      if (gen != _gen) return;
      // play() baru selesai saat lagu berhenti, jadi tidak ditunggu.
      unawaited(p.play());
    } on ja.PlayerInterruptedException {
      // Dibatalkan permintaan lain (ganti lagu, berhenti, pindah halaman): bukan kegagalan.
      if (gen == _gen) _key = null;
    } catch (e) {
      if (gen == _gen) _key = null;
      rethrow;
    }
  }

  Future<void> pause() async => _p?.pause();

  Future<void> stop() async {
    _gen++;
    _key = null;
    await _p?.stop();
  }

  void dispose() {
    _done?.cancel();
    _p?.dispose();
    _p = null;
  }
}
