// Tes asap: setiap halaman dirender di HP kecil (360x740) dan sedang (390x844).
// Gagal kalau ada error layout (misalnya teks meluber) atau exception saat build.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ngikutaja/app.dart';
import 'package:ngikutaja/data/app_state.dart';
import 'package:ngikutaja/data/models.dart';
import 'package:ngikutaja/features/auth/login_page.dart';
import 'package:ngikutaja/features/auth/onboarding_page.dart';
import 'package:ngikutaja/features/auth/register_page.dart';
import 'package:ngikutaja/features/auth/reset_password_page.dart';
import 'package:ngikutaja/features/create/add_stop_page.dart';
import 'package:ngikutaja/features/create/create_itinerary_page.dart';
import 'package:ngikutaja/features/create/day_editor_page.dart';
import 'package:ngikutaja/features/create/publish_page.dart';
import 'package:ngikutaja/features/explore/creator_profile_page.dart';
import 'package:ngikutaja/features/explore/itinerary_detail_page.dart';
import 'package:ngikutaja/features/explore/reviews_page.dart';
import 'package:ngikutaja/features/extras/journal_page.dart';
import 'package:ngikutaja/features/extras/memory_pages.dart';
import 'package:ngikutaja/features/extras/packing_page.dart';
import 'package:ngikutaja/features/extras/recap_page.dart';
import 'package:ngikutaja/features/extras/split_budget_page.dart';
import 'package:ngikutaja/features/extras/tips_page.dart';
import 'package:ngikutaja/features/notifications/notifications_page.dart';
import 'package:ngikutaja/features/profile/dashboard_page.dart';
import 'package:ngikutaja/features/profile/edit_profile_page.dart';
import 'package:ngikutaja/features/profile/people_page.dart';
import 'package:ngikutaja/features/profile/settings_page.dart';
import 'package:ngikutaja/features/profile/wishlist_page.dart';
import 'package:ngikutaja/features/friends/friends_pages.dart';
import 'package:ngikutaja/features/places/place_page.dart';
import 'package:ngikutaja/features/purchase/purchase_pages.dart';
import 'package:ngikutaja/data/places.dart';
import 'package:ngikutaja/features/shell/home_shell.dart';
import 'package:ngikutaja/features/travel/checkin_history_page.dart';
import 'package:ngikutaja/features/travel/checkin_page.dart';
import 'package:ngikutaja/features/travel/expenses_page.dart';
import 'package:ngikutaja/features/travel/offline_page.dart';
import 'package:ngikutaja/features/travel/travel_mode_page.dart';
import 'package:ngikutaja/features/trips/adopt_page.dart';
import 'package:ngikutaja/features/trips/customize_page.dart';
import 'package:ngikutaja/features/trips/members_page.dart';
import 'package:ngikutaja/features/trips/trip_detail_page.dart';

typedef PageFor = Widget Function(AppState s);

/// Pesanan contoh dengan dua tiket bernama panjang (cek teks tidak menumpuk).
OrderDraft _draft(AppState s) {
  final p = placeById('prambanan')!;
  return OrderDraft(place: p, lines: [OrderLine(p.offers[0], 2), OrderLine(p.offers[1], 3)], visitDate: s.today.add(const Duration(days: 3)));
}

final Map<String, PageFor> pages = {
  'onboarding': (s) => const OnboardingPage(),
  'login': (s) => const LoginPage(),
  'register': (s) => const RegisterPage(),
  'reset': (s) => const ResetPasswordPage(email: 'dinda.saragi@gmail.com'),
  'new password': (s) => const NewPasswordPage(email: 'dinda.saragi@gmail.com'),
  'explore': (s) => const HomeShell(),
  'detail': (s) => ItineraryDetailPage(it: s.itinerary('medan')),
  'detail tanpa jadwal': (s) => ItineraryDetailPage(it: s.itinerary('bandung')),
  'reviews': (s) => ReviewsPage(it: s.itinerary('medan')),
  'comments': (s) => ReviewsPage(it: s.itinerary('medan'), comments: true),
  'creator': (s) => CreatorProfilePage(c: s.seed.creators['rahmat']!),
  'create': (s) => CreateItineraryPage(draft: s.drafts[1]),
  'day editor': (s) => DayEditorPage(d: s.itinerary('samosirmotor')),
  'add stop': (s) => AddStopPage(stop: s.itinerary('medan').plan[0][0].copy(), city: 'Medan'),
  'pick location': (s) => const PickLocationPage(query: 'Soto Kesawan', city: 'Medan', photo: 'soto'),
  'publish': (s) => PublishPage(d: s.itinerary('samosirmotor')),
  'published': (s) => PublishedPage(d: s.itinerary('samosirmotor')),
  'adopt': (s) => AdoptPage(it: s.itinerary('medan')),
  'trip detail': (s) => TripDetailPage(trip: s.trips[1]),
  'trip detail berjalan': (s) => TripDetailPage(trip: s.trips[0]),
  'customize': (s) => CustomizePage(trip: s.trips[1]),
  'edit stop': (s) => EditStopPage(stop: s.trips[1].plan[0][3].copy(), dayLabel: 'Hari 1, Sabtu 12 Des'),
  'edit trip info': (s) => EditTripInfoPage(trip: s.trips[1]),
  'members': (s) => MembersPage(trip: s.trips[0]),
  'travel mode': (s) => TravelModePage(trip: s.trips[0]),
  'travel stop': (s) => TravelStopPage(trip: s.trips[0], day: 0, i: 2),
  'navigation': (s) => NavigationPage(trip: s.trips[0], day: 0, i: 2),
  'checkin': (s) => CheckinPage(trip: s.trips[0], day: 0, i: 2),
  'checkin jauh': (s) => CheckinPage(trip: s.trips[0], day: 0, i: 3),
  'riwayat check-in': (s) => CheckinHistoryPage(trip: s.trips[0]),
  'riwayat check-in kosong': (s) => CheckinHistoryPage(trip: s.trips[2]),
  'permission': (s) => PermissionDeniedPage(place: 'Bukit Holbung', onOpenSettings: () {}),
  'expenses': (s) => ExpensesPage(trip: s.trips[0]),
  'add expense': (s) => AddExpensePage(trip: s.trips[0]),
  'offline': (s) => const OfflinePage(),
  'split': (s) => SplitBudgetPage(trip: s.trips[0]),
  'packing': (s) => PackingPage(trip: s.trips[0]),
  'tips': (s) => TipsPage(trip: s.trips[0]),
  'tips kosong': (s) => TipsPage(trip: s.trips[1]),
  'tip': (s) => TipDetailPage(tip: s.seed.tips['Samosir']![0]),
  'journal': (s) => JournalPage(trip: s.trips[0]),
  'memory': (s) => PhotoMemoryPage(trip: s.trips[2]),
  'viewer': (s) => PhotoViewerPage(trip: s.trips[2], index: 1),
  'recap': (s) => RecapPage(trip: s.trips[2]),
  'place': (s) => PlacePage(place: placeById('maimun')!),
  'place tanpa tiket': (s) => PlacePage(place: placeById('malioboro')!),
  'place untuk trip': (s) => PlacePage(place: placeById('holbung')!),
  'place tanpa foto': (s) => PlacePage(place: placeById('masjidraya')!),
  'place tanpa foto 2': (s) => PlacePage(place: placeById('museumsumut')!),
  'places': (s) => const PlacesPage(),
  'confirm': (s) => OrderConfirmPage(draft: _draft(s)),
  'pay': (s) => PaymentPage(draft: _draft(s)),
  'pay status pending': (s) => PaymentStatusPage(tx: s.transactions[0]),
  'pay status berhasil': (s) => PaymentStatusPage(tx: s.transactions[1]),
  'pay status gagal': (s) => PaymentStatusPage(tx: s.transactions[2]),
  'history': (s) => const PurchaseHistoryPage(),
  'tx detail berhasil': (s) => TransactionDetailPage(tx: s.transactions[1]),
  'tx detail pending': (s) => TransactionDetailPage(tx: s.transactions[0]),
  'edit profile': (s) => const EditProfilePage(),
  'friends': (s) => const FriendsPage(),
  'friend requests': (s) => const FriendsPage(requests: true),
  'add friend': (s) => const AddFriendPage(),
  'contacts': (s) => const ContactFriendsPage(),
  'chats': (s) => const ChatListPage(),
  'chat': (s) => ChatPage(friend: s.friends.first),
  'chat kosong': (s) => ChatPage(friend: s.friends[1]),
  'followers': (s) => const PeoplePage(followers: true),
  'wishlist': (s) => const WishlistPage(),
  'dashboard': (s) => const DashboardPage(),
  'settings': (s) => const SettingsPage(),
  'notifications': (s) => const NotificationsPage(),
  'notification detail': (s) => NotificationDetailPage(n: s.notifications[0]),
};

void main() {
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/PlusJakartaSans-$w.ttf'));
    }
    await loader.load();
  });

  for (final size in const [Size(360, 740), Size(390, 844)]) {
    for (final e in pages.entries) {
      testWidgets('${e.key} @${size.width.toInt()}', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final s = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
          ..onboarded = true
          ..loggedIn = true;
        await tester.pumpWidget(
          AppScope(
            state: s,
            child: MaterialApp(theme: buildTheme(), home: e.value(s)),
          ),
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 800));
        expect(tester.takeException(), isNull);
      });
    }
  }

  // Semua status trip ikut dirender di tab Trip Saya.
  for (final st in TripStatus.values) {
    testWidgets('trip saya ${st.label} @360', (tester) async {
      tester.view.physicalSize = const Size(360, 740) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final s = AppState(null, now: DateTime(2026, 11, 4, 9, 41), watchNetwork: false)
        ..onboarded = true
        ..loggedIn = true;
      shellTab.value = tabTrips;
      tripsTab.value = st;
      addTearDown(() => shellTab.value = 0);
      await tester.pumpWidget(
        AppScope(
          state: s,
          child: MaterialApp(theme: buildTheme(), home: const HomeShell()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
    });
  }
}
