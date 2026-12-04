import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../travel_mode/check_in_service.dart';

/// Radius check-in dari Travel Mode (100 m).
const checkInRadius = CheckInService.radiusMeters;

enum LocStatus { ok, serviceOff, denied, deniedForever, error }

/// Hasil membaca posisi HP.
class LocFix {
  const LocFix(this.status, {this.lat, this.lng, this.accuracy});
  const LocFix.ok(double this.lat, double this.lng, {this.accuracy}) : status = LocStatus.ok;
  final LocStatus status;
  final double? lat, lng;

  /// Perkiraan ketelitian GPS dalam meter.
  final double? accuracy;
}

/// Sumber posisi. Tes memakai sumber palsu lewat [locationSource].
abstract class LocationSource {
  Future<LocFix> current();
  Future<void> openAppSettings();
  Future<void> openLocationSettings();
}

/// Posisi dari GPS lewat geolocator, dengan urutan cek yang sama seperti CheckInService Travel Mode.
class GeoLocationSource implements LocationSource {
  @override
  Future<LocFix> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return const LocFix(LocStatus.serviceOff);
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return const LocFix(LocStatus.denied);
      if (permission == LocationPermission.deniedForever) return const LocFix(LocStatus.deniedForever);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return LocFix.ok(pos.latitude, pos.longitude, accuracy: pos.accuracy);
    } catch (e) {
      debugPrint('Gagal membaca lokasi: $e');
      return const LocFix(LocStatus.error);
    }
  }

  @override
  Future<void> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}

LocationSource locationSource = GeoLocationSource();

/// Jarak dua titik dalam meter.
double distanceMeters(double lat1, double lng1, double lat2, double lng2) => Geolocator.distanceBetween(lat1, lng1, lat2, lng2);

/// Tes widget tidak boleh mengambil gambar peta dari internet.
final bool liveMapTiles = kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST');
