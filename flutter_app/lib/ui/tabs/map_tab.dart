import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  String? _selectedPinId;

  @override
  void dispose() {
    _mapCtrl.dispose();
    super.dispose();
  }

  Uri _googleMapsSearchUri(LocationPin pin) {
    final coords = '${pin.lat},${pin.lng}';
    return Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(coords)}',
    );
  }

  Uri _googleMapsDirectionsUri(LocationPin pin, LocationPin? selfPin) {
    final dest = Uri.encodeComponent('${pin.lat},${pin.lng}');
    if (selfPin != null) {
      final origin = Uri.encodeComponent('${selfPin.lat},${selfPin.lng}');
      return Uri.parse(
        'https://www.google.com/maps/dir/?api=1&origin=$origin&destination=$dest',
      );
    }
    return Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$dest',
    );
  }

  String _formatUpdatedAgo(DateTime updatedAt) {
    final secs = DateTime.now().difference(updatedAt).inSeconds;
    if (secs < 5) return 'just now';
    if (secs < 60) return '${secs}s ago';
    final mins = secs ~/ 60;
    if (mins < 60) return '${mins}m ago';
    return '${mins ~/ 60}h ago';
  }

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
    final selectedPin =
        _selectedPinId != null ? c.locationPins[_selectedPinId] : null;
    if (_selectedPinId != null && selectedPin == null) {
      _selectedPinId = null;
    }
    LocationPin? selfPin;
    for (final p in pins) {
      if (p.isSelf) {
        selfPin = p;
        break;
      }
    }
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
                      dropdownColor: Theme.of(context).colorScheme.surface,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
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
                      dropdownColor: Theme.of(context).colorScheme.surface,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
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
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapCtrl,
                options: MapOptions(
                  initialCenter: center,
                  initialZoom: pins.isNotEmpty ? 14 : 4,
                  onTap: (_, __) {
                    if (_selectedPinId != null) {
                      setState(() => _selectedPinId = null);
                    }
                  },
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
                  if (selectedPin != null && selectedPin.accuracy > 0)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: LatLng(selectedPin.lat, selectedPin.lng),
                          radius: selectedPin.accuracy,
                          useRadiusInMeter: true,
                          color: (selectedPin.isSelf
                                  ? AppTheme.accent
                                  : AppTheme.info)
                              .withValues(alpha: 0.16),
                          borderColor: (selectedPin.isSelf
                                  ? AppTheme.accent
                                  : AppTheme.info)
                              .withValues(alpha: 0.55),
                          borderStrokeWidth: 1.5,
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: pins
                        .map((pin) {
                          final isSelected = selectedPin?.peerId == pin.peerId;
                          final pinColor =
                              pin.isSelf ? AppTheme.accent : AppTheme.info;
                          return Marker(
                            point: LatLng(pin.lat, pin.lng),
                            width: 120,
                            height: 66,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                setState(() {
                                  _selectedPinId =
                                      isSelected ? null : pin.peerId;
                                });
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: pinColor,
                                      borderRadius: BorderRadius.circular(10),
                                      border: isSelected
                                          ? Border.all(
                                              color: Colors.white,
                                              width: 1.6,
                                            )
                                          : null,
                                      boxShadow: isSelected
                                          ? [
                                              BoxShadow(
                                                color: Colors.black
                                                    .withValues(alpha: 0.28),
                                                blurRadius: 8,
                                                offset: const Offset(0, 2),
                                              ),
                                            ]
                                          : null,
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
                                    color: pinColor,
                                    size: isSelected ? 32 : 28,
                                  ),
                                ],
                              ),
                            ),
                          );
                        })
                        .toList(),
                  ),
                ],
              ),

              // In-app coordinates & accuracy popup card (matches web HTML popup)
              Positioned(
                left: 12,
                right: 12,
                bottom: 14,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.14),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: selectedPin == null
                      ? const SizedBox.shrink()
                      : Center(
                          key: ValueKey<String>(selectedPin.peerId),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 420),
                            child: GlassSurface(
                              borderRadius: BorderRadius.circular(18),
                              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 9,
                                        height: 9,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: selectedPin.isSelf
                                              ? AppTheme.accent
                                              : AppTheme.info,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          selectedPin.isSelf
                                              ? '${selectedPin.name} (You)'
                                              : selectedPin.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        _formatUpdatedAgo(selectedPin.updatedAt),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(fontSize: 11.5),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            setState(() => _selectedPinId = null),
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                        ),
                                        tooltip: 'Close',
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: SelectableText(
                                          '${selectedPin.lat.toStringAsFixed(5)}, '
                                          '${selectedPin.lng.toStringAsFixed(5)}'
                                          '${selectedPin.accuracy > 0 ? ' · ±${selectedPin.accuracy.round()} m' : ''}',
                                          style: AppTheme.monoStyle(
                                            context,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          Clipboard.setData(
                                            ClipboardData(
                                              text:
                                                  '${selectedPin.lat.toStringAsFixed(5)}, ${selectedPin.lng.toStringAsFixed(5)}',
                                            ),
                                          );
                                          c.showToast('Copied coordinates.');
                                        },
                                        icon: const Icon(
                                          Icons.copy_rounded,
                                          size: 16,
                                        ),
                                        tooltip: 'Copy coordinates',
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      FilledButton.icon(
                                        onPressed: () {
                                          launchUrl(
                                            _googleMapsSearchUri(selectedPin),
                                            mode: LaunchMode.externalApplication,
                                          );
                                        },
                                        style: FilledButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                        ),
                                        icon: const Icon(
                                          Icons.open_in_new_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Google Maps'),
                                      ),
                                      if (!selectedPin.isSelf)
                                        OutlinedButton.icon(
                                          onPressed: () {
                                            launchUrl(
                                              _googleMapsDirectionsUri(
                                                selectedPin,
                                                selfPin,
                                              ),
                                              mode:
                                                  LaunchMode.externalApplication,
                                            );
                                          },
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 8,
                                            ),
                                          ),
                                          icon: const Icon(
                                            Icons.directions_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Directions'),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
