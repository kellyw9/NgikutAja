import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../core/text.dart';
import '../features/service/geo_api.dart' show roadPath;
import '../features/service/location_service.dart' show liveMapTiles;

export 'package:flutter_map/flutter_map.dart' show MapController;
export 'package:latlong2/latlong.dart' show LatLng;

/// Peta OpenStreetMap sungguhan (paket flutter_map dari Travel Mode).
/// [target]: titik tempat, [me]: posisi HP, [ring]: radius check-in dalam meter di sekitar [target].
class LiveMap extends StatelessWidget {
  const LiveMap({
    super.key,
    required this.center,
    this.zoom = 16,
    this.target,
    this.me,
    this.ring,
    this.onTap,
    this.controller,
  });

  final LatLng center;
  final double zoom;
  final LatLng? target;
  final LatLng? me;
  final double? ring;
  final ValueChanged<LatLng>? onTap;
  final MapController? controller;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppColors.mapLand,
    child: FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        onTap: onTap == null ? null : (_, p) => onTap!(p),
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
      ),
      children: [
        if (liveMapTiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.example.ngikutaja',
          ),
        if (target != null && ring != null)
          CircleLayer(
            circles: [
              CircleMarker(
                point: target!,
                radius: ring!,
                useRadiusInMeter: true,
                color: AppColors.teal.withValues(alpha: .14),
                borderColor: AppColors.teal,
                borderStrokeWidth: 1.5,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (me != null)
              Marker(
                point: me!,
                width: 22,
                height: 22,
                child: Semantics(
                  label: 'Posisi saya',
                  child: Container(
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: AppColors.white, shape: BoxShape.circle),
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: const BoxDecoration(color: AppColors.myLocation, shape: BoxShape.circle),
                    ),
                  ),
                ),
              ),
            if (target != null)
              Marker(
                point: target!,
                width: 48,
                height: 48,
                alignment: Alignment.topCenter,
                child: const AppIcon('location_on', size: 48, filled: true),
              ),
          ],
        ),
        // Atribusi wajib menurut aturan pemakaian tile OpenStreetMap.
        Align(
          alignment: Alignment.bottomRight,
          child: Container(
            margin: const EdgeInsets.all(4),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: AppColors.white.withValues(alpha: .85),
            child: Text('© OpenStreetMap', style: AppText.small.copyWith(fontSize: 10)),
          ),
        ),
      ],
    ),
  );
}

/// Peta rute satu hari: penanda bernomor sesuai urutan stop, dihubungkan garis rute. Garis mengikuti
/// jalan (OSRM) kalau [roads] aktif dan tersedia, kalau tidak garis lurus antar titik. Peta otomatis
/// memuat semua titik. [interactive] false = pratinjau diam di dalam halaman yang digulir.
class RouteMap extends StatefulWidget {
  const RouteMap({super.key, required this.stops, this.interactive = false, this.roads = false});

  /// Nomor stop (sesuai jadwal) dan titiknya, berurutan.
  final List<(int, LatLng)> stops;
  final bool interactive;
  final bool roads;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  Future<List<(double, double)>?>? _road;

  @override
  void initState() {
    super.initState();
    if (widget.roads && widget.stops.length > 1) {
      _road = roadPath([for (final (_, p) in widget.stops) (p.latitude, p.longitude)]).catchError((Object e) {
        debugPrint('Garis rute jalan gagal: $e');
        return null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pts = [for (final (_, p) in widget.stops) p];
    return FutureBuilder<List<(double, double)>?>(
      future: _road,
      builder: (_, snap) {
        final road = snap.data;
        final line = road == null ? pts : [for (final (lat, lng) in road) LatLng(lat, lng)];
        return ColoredBox(
          color: AppColors.mapLand,
          child: FlutterMap(
            options: MapOptions(
              initialCenter: pts.first,
              initialZoom: 15,
              initialCameraFit: pts.length > 1 ? CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(40), maxZoom: 16) : null,
              interactionOptions: InteractionOptions(flags: widget.interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none),
            ),
            children: [
              if (liveMapTiles)
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.ngikutaja',
                ),
              if (line.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(points: line, strokeWidth: 4, color: AppColors.teal, borderStrokeWidth: 1.5, borderColor: AppColors.white),
                  ],
                ),
              MarkerLayer(
                markers: [
                  for (final (n, p) in widget.stops)
                    Marker(
                      point: p,
                      width: 30,
                      height: 30,
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.ink, width: 2),
                          boxShadow: const [BoxShadow(color: Color(0x330C4A57), blurRadius: 4)],
                        ),
                        child: Text('$n', style: AppText.smallStrong),
                      ),
                    ),
                ],
              ),
              Align(
                alignment: Alignment.bottomRight,
                child: Container(
                  margin: const EdgeInsets.all(4),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  color: AppColors.white.withValues(alpha: .85),
                  child: Text('© OpenStreetMap', style: AppText.small.copyWith(fontSize: 10)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
