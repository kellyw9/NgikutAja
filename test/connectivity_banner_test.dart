import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/widgets/connectivity_banner.dart';

Widget _app(AppState s) => AppScope(
      state: s,
      child: MaterialApp(
        builder: (context, child) => ConnectivityBanner(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: Center(child: Text('Halaman'))),
      ),
    );

AppState _state() => AppState(null, now: DateTime(2026, 11, 4), watchNetwork: false);

void main() {
  testWidgets('Dibuka saat online: tidak ada banner', (tester) async {
    await tester.pumpWidget(_app(_state()));
    expect(find.text('Anda sedang offline'), findsNothing);
    expect(find.text('Anda kembali online'), findsNothing);
  });

  testWidgets('Online -> offline -> online menampilkan pesan yang sesuai, tidak berulang', (tester) async {
    final s = _state();
    await tester.pumpWidget(_app(s));

    s.setOnline(false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Anda sedang offline'), findsOneWidget);

    // Status yang sama dikirim lagi: tidak ada pesan tambahan.
    s.setOnline(false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Anda sedang offline'), findsOneWidget);
    expect(find.text('Anda kembali online'), findsNothing);

    s.setOnline(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Anda sedang offline'), findsNothing);
    expect(find.text('Anda kembali online'), findsOneWidget);

    // Hilang sendiri setelah beberapa detik.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Anda kembali online'), findsNothing);

    // Online lagi tanpa perubahan: tidak muncul apa-apa.
    s.setOnline(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Anda kembali online'), findsNothing);
  });

  testWidgets('Dibuka tanpa internet: banner offline tampil', (tester) async {
    final s = _state()..online = false;
    await tester.pumpWidget(_app(s));
    expect(find.text('Anda sedang offline'), findsOneWidget);
    expect(find.text('Anda kembali online'), findsNothing);
  });
}
