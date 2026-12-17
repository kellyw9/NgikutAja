import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/app_state.dart';
import 'features/service/reminder_service.dart';
import 'firebase_options.dart';
import 'features/service/firebase_messaging_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final messagingService = FirebaseMessagingService();
  messagingService.listenTokenRefresh();

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {
    prefs = null; // hanya preferensi lokal (onboarding/minat) yang tidak tersimpan; login tetap lewat Firebase
  }
  final state = AppState(prefs);
  // Pengingat jadwal trip (Travel Mode) mengikuti trip dan pengaturan pengingat.
  ReminderScheduler.start(state);
  runApp(NgikutAjaApp(state: state));
}