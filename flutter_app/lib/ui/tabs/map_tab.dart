import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../theme/app_theme.dart';

class MapTab extends StatefulWidget {
  final AppController controller;
  const MapTab({super.key, required this.controller});

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  final _mapCtrl = MapController();

  void _fitPins() {
    final pts = widget.controller.locationPins.values
        .map((p) => LatLng(p.lat, p.lng))
        .toList();
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _mapCtrl.move(pts.first, 15);
    } else {
      _mapCtrl.fitCamera(
        CameraFit.coordinates(
            coordinates: pts, padding: const EdgeInsets.all(56)),
      );
    }
  }

  Future<void> _confirmAndStartGps() async {
    final c = widget.controller;
    if (c.sharingLocation) {
      c.stopLocationSharing();
      return;
    }
    if (!c.locationConsentGiven) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Share Live Location?'),
          content: const Text(
            'Your GPS coordinates are sent peer-to-peer directly to peers in this room (never uploaded to any tracking server). Stop anytime.',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Share GPS')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await c.startLocationSharing();
    _fitPins();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final pins = c.locationPins.values.toList();
    final center = pins.isNotEmpty
        ? LatLng(pins.first.lat, pins.first.lng)
        : const LatLng(20.5937, 78.9629);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: GlassSurface(
            borderRadius: BorderRadius.circular(16),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilledButton.icon(
                    onPressed: _confirmAndStartGps,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.sharingLocation ? AppTheme.danger : null,
                      foregroundColor: c.sharingLocation ? Colors.white : null,
                    ),
                    icon: Icon(
                      c.sharingLocation
                          ? Icons.location_off
                          : Icons.my_location,
                      size: 17,
                    ),
                    label: Text(
                      c.sharingLocation ? 'Stop GPS' : 'Share GPS',
                    ),
                  ),
                  const SizedBox(width: 10),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isDense: true,
                      value: const [10, 15, 30, 60, 90, 120, 300, 600]
                              .contains(c.locationIntervalSec)
                          ? c.locationIntervalSec
                          : 15,
                      items: const [10, 15, 30, 60, 90, 120, 300, 600]
                          .map((s) => DropdownMenuItem(
                                value: s,
                                child: Text(s < 60 ? '${s}s' : '${s ~/ 60}m'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) c.setLocationInterval(v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<MapTileStyle>(
                      isDense: true,
                      value: c.mapTileStyle,
                      items: MapTileStyle.values
                          .map((s) =>
                              DropdownMenuItem(value: s, child: Text(s.label)))
                          .toList(),
                      onChanged: (s) {
                        if (s != null) {
                          c.mapTileStyle = s;
                          setState(() {});
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: pins.isEmpty ? null : _fitPins,
                    icon: const Icon(Icons.fit_screen, size: 17),
                    label: const Text('Fit'),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: center,
              initialZoom: pins.isNotEmpty ? 14 : 4,
            ),
            children: [
              TileLayer(
                urlTemplate: c.mapTileStyle.urlTemplate,
                userAgentPackageName: 'com.p2proom.app',
              ),
              if (c.mapTileStyle.overlayUrlTemplate != null)
                TileLayer(
                  urlTemplate: c.mapTileStyle.overlayUrlTemplate!,
                  userAgentPackageName: 'com.p2proom.app',
                ),
              MarkerLayer(
                markers: pins
                    .map((pin) => Marker(
                          point: LatLng(pin.lat, pin.lng),
                          width: 110,
                          height: 62,
                          child: GestureDetector(
                            onTap: () {
                              launchUrl(
                                Uri.parse(
                                  'https://www.google.com/maps/dir/?api=1&destination=${pin.lat},${pin.lng}',
                                ),
                                mode: LaunchMode.externalApplication,
                              );
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: pin.isSelf
                                        ? const Color(0xFF10B981)
                                        : Colors.blueAccent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    pin.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.location_on,
                                  color: pin.isSelf
                                      ? const Color(0xFF10B981)
                                      : Colors.blueAccent,
                                  size: 28,
                                ),
                              ],
                            ),
                          ),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
