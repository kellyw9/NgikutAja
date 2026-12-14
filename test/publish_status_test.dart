// "Terbitkan sebagai itinerary" dari trip hasil adopt: boleh untuk trip berstatus Diadopsi, Berjalan, maupun
// Selesai. Syarat lain tetap: hanya pemilik, hanya trip hasil adopt, dan harus ada kegiatan yang diubah dari
// itinerary asal.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/create/publish_page.dart';
import 'package:ngikutaja/features/trips/trip_detail_page.dart';
import 'package:ngikutaja/widgets/ui.dart';

import 'hp_fixes_test.dart' show host, newState, openPublishFromTrip, otherCreators;

void main() {
  // Hari ini di tes: 4 Nov 2026.
  final starts = {
    TripStatus.diadopsi: DateTime(2026, 12, 12),
    TripStatus.berjalan: DateTime(2026, 11, 3),
    TripStatus.selesai: DateTime(2026, 10, 1),
  };

  for (final MapEntry(key: status, value: start) in starts.entries) {
    testWidgets('Trip ${status.label}: menu "Terbitkan sebagai itinerary" membuka draft, syarat perubahan tetap', (tester) async {
      // Lebar cukup supaya baris hitung mundur di kepala trip tidak meluap (tidak terkait fitur ini).
      tester.view.physicalSize = const Size(600 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final s = newState();
      final src = otherCreators(s);
      final t = (await tester.runAsync(() => s.adopt(src, start, remindDayBefore: false, remindEach: false, offset: 0, offline: false)))!;
      expect(s.statusOf(t), status);

      // Tanpa perubahan: draft terbuka, tapi belum lolos syarat "Ada kegiatan yang diubah".
      final same = (await s.draftFromTrip(t)).draft!;
      expect(publishChecks(same, app: s).firstWhere((c) => c.$1.startsWith('Ada kegiatan')).$2, isFalse);
      s.deleteDraft(same);

      t.plan[0].removeLast();
      await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
      await tester.pumpAndSettle();
      await openPublishFromTrip(tester);
      expect(find.byType(CreateItineraryPage), findsOneWidget);
      final d = s.drafts.firstWhere((x) => x.sourceTripId == t.id);
      expect(d.basedOn!.itineraryId, src.id);
      expect(publishChecks(d, app: s).firstWhere((c) => c.$1.startsWith('Ada kegiatan')).$2, isTrue);
    });
  }

  testWidgets('Bukan pemilik: menu tidak ada, untuk status apa pun', (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final s = newState();
    final t = (await tester.runAsync(() => s.adopt(otherCreators(s), DateTime(2026, 11, 3), remindDayBefore: false, remindEach: false, offset: 0, offline: false)))!
      ..ownerId = 'orangLain';
    t.members.add(Member(name: 'Saya', handle: s.me.handle, role: MemberRole.editor, tint: 0, uid: s.me.id));
    await tester.pumpWidget(host(s, TripDetailPage(trip: t)));
    await tester.pumpAndSettle();
    await tester.tap(find.byWidgetPredicate((w) => w is IconBtn && w.label == 'Menu trip'));
    await tester.pumpAndSettle();
    expect(find.text('Terbitkan sebagai itinerary'), findsNothing);
  });
}
