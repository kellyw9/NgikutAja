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
    try {
      if (key != _key) {
        _key = key;
        await p.setUrl(u);
        await p.setClip(start: Duration(seconds: start), end: Duration(seconds: end));
        await p.setLoopMode(loop ? ja.LoopMode.one : ja.LoopMode.off);
      } else if (p.processingState == ja.ProcessingState.completed) {
        await p.seek(Duration.zero);
      }
      // play() baru selesai saat lagu berhenti, jadi tidak ditunggu.
      unawaited(p.play());
    } catch (e) {
      _key = null;
      rethrow;
    }
  }

  Future<void> pause() async => _p?.pause();

  Future<void> stop() async {
    await _p?.stop();
    _key = null;
  }

  void dispose() {
    _done?.cancel();
    _p?.dispose();
    _p = null;
  }
}
