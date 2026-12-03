import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/colors.dart';
import '../core/icons.dart';
import '../core/text.dart';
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
