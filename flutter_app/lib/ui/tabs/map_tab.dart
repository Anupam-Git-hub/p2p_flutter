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
  final ValueNotifier<LatLng?> _pickerCenter = ValueNotifier<LatLng?>(null);

  String? _selectedPinId;
  bool _selectedMeetup = false;
  bool _pickingMeetup = false;

  @override
  void dispose() {
    _pickerCenter.dispose();
    _mapCtrl.dispose();
    super.dispose();
  }

  Uri _googleMapsSearchUri(double lat, double lng) {
    final coords = '$lat,$lng';
    return Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(coords)}',
    );
  }

  Uri _googleMapsDirectionsUri(
    double lat,
    double lng,
    LocationPin? selfPin,
  ) {
    final dest = Uri.encodeComponent('$lat,$lng');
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
    final c = widget.controller;
    final pts = <LatLng>[
      ...c.locationPins.values.map((p) => LatLng(p.lat, p.lng)),
      if (c.meetupPin != null) LatLng(c.meetupPin!.lat, c.meetupPin!.lng),
    ];
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _mapCtrl.move(pts.first, 15);
    } else {
      _mapCtrl.fitCamera(
        CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.fromLTRB(56, 100, 56, 96),
        ),
      );
    }
  }

  void _enterMeetupPickMode({LatLng? focus}) {
    final center = focus ?? _mapCtrl.camera.center;
    if (focus != null) {
      _mapCtrl.move(focus, _mapCtrl.camera.zoom < 14 ? 15 : _mapCtrl.camera.zoom);
    }
    _pickerCenter.value = center;
    setState(() {
      _pickingMeetup = true;
      _selectedPinId = null;
      _selectedMeetup = false;
    });
  }

  void _commitMeetupPin(LatLng target) {
    final c = widget.controller;
    c.setMeetupPin(target.latitude, target.longitude);
    setState(() {
      _pickingMeetup = false;
      _selectedPinId = null;
      _selectedMeetup = true;
    });
    c.showToast('Shared "Meet here" pin with room.');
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
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Share GPS'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await c.startLocationSharing();
    if (c.sharingLocation) {
      _fitPins();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = Theme.of(context).dividerColor;
    final glassBg =
        (isDark ? const Color(0xFF111216) : Colors.white).withValues(alpha: 0.94);

    final pins = c.locationPins.values.toList();
    final meetup = c.meetupPin;
    final selectedPin =
        _selectedPinId != null ? c.locationPins[_selectedPinId] : null;
    final selectedMeetupActive = _selectedMeetup && meetup != null;

    LocationPin? selfPin;
    for (final p in pins) {
      if (p.isSelf) {
        selfPin = p;
        break;
      }
    }
    final initialCenter = pins.isNotEmpty
        ? LatLng(pins.first.lat, pins.first.lng)
        : (meetup != null
            ? LatLng(meetup.lat, meetup.lng)
            : const LatLng(20.5937, 78.9629));

    final remotePinsWithDist = pins
        .where((p) => !p.isSelf)
        .map((p) {
          final distLabel = selfPin != null
              ? '${c.formatDistance(c.distanceMetersBetween(selfPin.lat, selfPin.lng, p.lat, p.lng))} ${c.compassBearing(selfPin.lat, selfPin.lng, p.lat, p.lng)}'
              : null;
          return (pin: p, distLabel: distLabel);
        })
        .toList();

    final meetupDistLabel = (meetup != null && selfPin != null)
        ? '${c.formatDistance(c.distanceMetersBetween(selfPin.lat, selfPin.lng, meetup.lat, meetup.lng))} ${c.compassBearing(selfPin.lat, selfPin.lng, meetup.lat, meetup.lng)}'
        : null;

    final hasDetailOpen = selectedPin != null || selectedMeetupActive;
    final intervalVal =
        const [10, 15, 30, 60, 90, 120, 300, 600].contains(c.locationIntervalSec)
            ? c.locationIntervalSec
            : 15;

    return Stack(
      children: [
        // Full-bleed interactive map canvas (matches HTML Ec viewport)
        Positioned.fill(
          child: FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: (pins.isNotEmpty || meetup != null) ? 14 : 4,
              onPositionChanged: (camera, _) {
                if (_pickingMeetup) {
                  _pickerCenter.value = camera.center;
                }
              },
              onTap: (_, latLng) {
                if (_pickingMeetup) {
                  _commitMeetupPin(latLng);
                  return;
                }
                if (_selectedPinId != null || _selectedMeetup) {
                  setState(() {
                    _selectedPinId = null;
                    _selectedMeetup = false;
                  });
                }
              },
              onLongPress: (_, latLng) {
                _enterMeetupPickMode(focus: latLng);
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
                      color: (selectedPin.isSelf ? AppTheme.accent : AppTheme.info)
                          .withValues(alpha: 0.16),
                      borderColor:
                          (selectedPin.isSelf ? AppTheme.accent : AppTheme.info)
                              .withValues(alpha: 0.55),
                      borderStrokeWidth: 1.5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  ...pins.map((pin) {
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
                          if (_pickingMeetup) {
                            _commitMeetupPin(LatLng(pin.lat, pin.lng));
                            return;
                          }
                          setState(() {
                            _selectedMeetup = false;
                            _selectedPinId = isSelected ? null : pin.peerId;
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
                                borderRadius: BorderRadius.circular(8),
                                border: isSelected
                                    ? Border.all(
                                        color: Colors.white,
                                        width: 1.5,
                                      )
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
                  }),
                  if (meetup != null)
                    Marker(
                      point: LatLng(meetup.lat, meetup.lng),
                      width: 126,
                      height: 68,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (_pickingMeetup) {
                            _commitMeetupPin(LatLng(meetup.lat, meetup.lng));
                            return;
                          }
                          setState(() {
                            _selectedPinId = null;
                            _selectedMeetup = !_selectedMeetup;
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
                                color: const Color(0xFFD97706),
                                borderRadius: BorderRadius.circular(8),
                                border: _selectedMeetup
                                    ? Border.all(
                                        color: Colors.white,
                                        width: 1.5,
                                      )
                                    : null,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.flag_rounded,
                                    size: 11,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      meetup.label,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.assistant_photo_rounded,
                              color: const Color(0xFFD97706),
                              size: _selectedMeetup ? 34 : 30,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        // Center targeting crosshair for finger-friendly Meet Pin placement
        if (_pickingMeetup)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD97706),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.flag_rounded,
                            size: 11,
                            color: Colors.white,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Meet here',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.assistant_photo_rounded,
                      size: 36,
                      color: Color(0xFFD97706),
                    ),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFD97706).withValues(alpha: 0.25),
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                    const SizedBox(height: 36),
                  ],
                ),
              ),
            ),
          ),

        // Top floating overlay (top-left action cluster + top-right Map layer select)
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    // Primary GPS toggle (matches HTML "Share live location" / "Stop sharing")
                    Material(
                      color: c.sharingLocation
                          ? AppTheme.danger
                          : (isDark
                              ? const Color(0xFFF4F5F7)
                              : const Color(0xFF09090B)),
                      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                      child: InkWell(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusControl),
                        onTap: _confirmAndStartGps,
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                c.sharingLocation
                                    ? Icons.stop_rounded
                                    : Icons.my_location_rounded,
                                size: 15,
                                color: c.sharingLocation
                                    ? Colors.white
                                    : (isDark
                                        ? const Color(0xFF09090B)
                                        : Colors.white),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                c.sharingLocation
                                    ? 'Stop sharing'
                                    : 'Share live location',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: c.sharingLocation
                                      ? Colors.white
                                      : (isDark
                                          ? const Color(0xFF09090B)
                                          : Colors.white),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Fit pins
                    _FloatingMapChipButton(
                      glassBg: glassBg,
                      hairline: hairline,
                      icon: Icons.fit_screen_rounded,
                      label: 'Fit pins',
                      onTap: (pins.isEmpty && meetup == null) ? null : _fitPins,
                    ),

                    // Android Meet Pin touch placement toggle
                    _FloatingMapChipButton(
                      glassBg: _pickingMeetup
                          ? const Color(0xFFD97706)
                          : glassBg,
                      hairline: _pickingMeetup
                          ? const Color(0xFFD97706)
                          : hairline,
                      icon: Icons.flag_rounded,
                      iconColor: _pickingMeetup
                          ? Colors.white
                          : const Color(0xFFD97706),
                      textColor: _pickingMeetup ? Colors.white : null,
                      label: _pickingMeetup
                          ? 'Placing…'
                          : (meetup == null ? 'Meet pin' : 'Move meet pin'),
                      onTap: () {
                        if (_pickingMeetup) {
                          setState(() => _pickingMeetup = false);
                        } else {
                          _enterMeetupPickMode();
                        }
                      },
                    ),

                    // Update interval floating select
                    Container(
                      height: 36,
                      padding: const EdgeInsets.only(left: 10, right: 6),
                      decoration: BoxDecoration(
                        color: glassBg,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusControl),
                        border: Border.all(color: hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: Theme.of(context).textTheme.bodySmall?.color,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Interval',
                            style: TextStyle(
                              fontSize: 11.5,
                              color:
                                  Theme.of(context).textTheme.bodySmall?.color,
                            ),
                          ),
                          const SizedBox(width: 4),
                          DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              isDense: true,
                              dropdownColor:
                                  Theme.of(context).colorScheme.surface,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                              value: intervalVal,
                              items: const [10, 15, 30, 60, 90, 120, 300, 600]
                                  .map(
                                    (s) => DropdownMenuItem(
                                      value: s,
                                      child: Text(s < 60 ? '${s}s' : '${s ~/ 60}m'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) c.setLocationInterval(v);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),

              // Top-right Map Layer selector (matches HTML top-right dropdown)
              Container(
                height: 36,
                padding: const EdgeInsets.only(left: 9, right: 6),
                decoration: BoxDecoration(
                  color: glassBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                  border: Border.all(color: hairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.layers_outlined,
                      size: 14,
                      color: Theme.of(context).textTheme.bodySmall?.color,
                    ),
                    const SizedBox(width: 5),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<MapTileStyle>(
                        isDense: true,
                        dropdownColor: Theme.of(context).colorScheme.surface,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                        value: c.mapTileStyle,
                        items: MapTileStyle.values
                            .map(
                              (s) => DropdownMenuItem(
                                value: s,
                                child: Text(s.label),
                              ),
                            )
                            .toList(),
                        onChanged: (s) {
                          if (s != null) {
                            c.mapTileStyle = s;
                            setState(() {});
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
                ],
              ),
              if (_pickingMeetup)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: const Text(
                          'Move map under target or tap anywhere on map',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Bottom-right Zoom & Center-on-me floating rail
        if (!hasDetailOpen && !_pickingMeetup)
          Positioned(
            right: 12,
            bottom: 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MapOverlayIconButton(
                  icon: Icons.add_rounded,
                  tooltip: 'Zoom in',
                  onTap: () => _mapCtrl.move(
                    _mapCtrl.camera.center,
                    (_mapCtrl.camera.zoom + 1).clamp(2.0, 18.0),
                  ),
                ),
                const SizedBox(height: 6),
                _MapOverlayIconButton(
                  icon: Icons.remove_rounded,
                  tooltip: 'Zoom out',
                  onTap: () => _mapCtrl.move(
                    _mapCtrl.camera.center,
                    (_mapCtrl.camera.zoom - 1).clamp(2.0, 18.0),
                  ),
                ),
                if (selfPin != null) ...[
                  const SizedBox(height: 6),
                  _MapOverlayIconButton(
                    icon: Icons.gps_fixed_rounded,
                    tooltip: 'Center on me',
                    onTap: () {
                      _mapCtrl.move(
                        LatLng(selfPin!.lat, selfPin.lng),
                        15.5,
                      );
                    },
                  ),
                ],
              ],
            ),
          ),

        // Bottom-left compact status pill + peer distance chips (matches HTML bottom-3 left-3)
        if (!hasDetailOpen && !_pickingMeetup)
          Positioned(
            left: 12,
            bottom: 14,
            right: 60,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (remotePinsWithDist.isNotEmpty || meetup != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: SizedBox(
                      height: 32,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          if (meetup != null)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusControl,
                                ),
                                onTap: () {
                                  _mapCtrl.move(
                                    LatLng(meetup.lat, meetup.lng),
                                    15,
                                  );
                                  setState(() {
                                    _selectedPinId = null;
                                    _selectedMeetup = true;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.radiusControl,
                                    ),
                                    color: glassBg,
                                    border: Border.all(
                                      color: const Color(0xFFF59E0B)
                                          .withValues(alpha: 0.65),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.flag_rounded,
                                        size: 13,
                                        color: Color(0xFFD97706),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        meetupDistLabel != null
                                            ? '${meetup.label} · $meetupDistLabel'
                                            : meetup.label,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ...remotePinsWithDist.map((item) {
                            final p = item.pin;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusControl,
                                ),
                                onTap: () {
                                  _mapCtrl.move(LatLng(p.lat, p.lng), 15);
                                  setState(() {
                                    _selectedMeetup = false;
                                    _selectedPinId = p.peerId;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      AppTheme.radiusControl,
                                    ),
                                    color: glassBg,
                                    border: Border.all(color: hairline),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 7,
                                        height: 7,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: AppTheme.info,
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        item.distLabel != null
                                            ? '${p.name} · ${item.distLabel}'
                                            : p.name,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: glassBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                    border: Border.all(color: hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.sharingLocation
                              ? AppTheme.accent
                              : Theme.of(context).textTheme.bodySmall?.color,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          c.sharingLocation
                              ? 'Sharing every ${c.locationIntervalSec}s'
                                  '${selfPin != null && selfPin.accuracy > 0 ? ' · ±${selfPin.accuracy.round()} m' : ''}'
                              : (c.locationServiceDisabled
                                  ? 'Device GPS / Location is turned off'
                                  : (pins.isEmpty && meetup == null
                                      ? 'Long-press map or tap Meet pin'
                                      : '${pins.length} live pin${pins.length == 1 ? '' : 's'}')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (!c.sharingLocation && c.locationServiceDisabled) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: c.openNearbyLocationSettings,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.danger.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Enable GPS',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.danger,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

        // Interactive Touch Meet-Pin confirmation bar (bottom)
        if (_pickingMeetup)
          Positioned(
            left: 12,
            right: 12,
            bottom: 14,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  decoration: BoxDecoration(
                    color: glassBg,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    border: Border.all(
                      color: const Color(0xFFD97706).withValues(alpha: 0.6),
                    ),
                  ),
                  child: ValueListenableBuilder<LatLng?>(
                    valueListenable: _pickerCenter,
                    builder: (_, pos, __) {
                      final target = pos ?? _mapCtrl.camera.center;
                      final distStr = selfPin != null
                          ? '${c.formatDistance(c.distanceMetersBetween(selfPin.lat, selfPin.lng, target.latitude, target.longitude))} ${c.compassBearing(selfPin.lat, selfPin.lng, target.latitude, target.longitude)} from you'
                          : null;
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Place Meet Pin here',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  distStr != null
                                      ? '$distStr · ${target.latitude.toStringAsFixed(4)}, ${target.longitude.toStringAsFixed(4)}'
                                      : '${target.latitude.toStringAsFixed(5)}, ${target.longitude.toStringAsFixed(5)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.monoStyle(
                                    context,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () =>
                                setState(() => _pickingMeetup = false),
                            child: const Text('Cancel'),
                          ),
                          const SizedBox(width: 4),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFD97706),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                            ),
                            onPressed: () => _commitMeetupPin(target),
                            icon: const Icon(Icons.check_rounded, size: 16),
                            label: const Text('Set Pin'),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),

        // Selected pin / meetup popup detail card (matches HTML bottom-left card)
        if (!_pickingMeetup)
          Positioned(
            left: 12,
            right: 12,
            bottom: 14,
            child: AnimatedSwitcher(
              duration: AppTheme.motionDuration(context),
              switchInCurve: AppTheme.snappyCurve,
              switchOutCurve: AppTheme.snappyCurve,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.08),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: _buildPopupCard(
                context,
                c: c,
                isDark: isDark,
                hairline: hairline,
                selectedPin: selectedPin,
                selectedMeetup: selectedMeetupActive ? meetup : null,
                selfPin: selfPin,
                meetupDistLabel: meetupDistLabel,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPopupCard(
    BuildContext context, {
    required AppController c,
    required bool isDark,
    required Color hairline,
    required LocationPin? selectedPin,
    required MeetupPin? selectedMeetup,
    required LocationPin? selfPin,
    required String? meetupDistLabel,
  }) {
    if (selectedPin == null && selectedMeetup == null) {
      return const SizedBox.shrink();
    }

    final isMeetup = selectedMeetup != null;
    final lat = isMeetup ? selectedMeetup.lat : selectedPin!.lat;
    final lng = isMeetup ? selectedMeetup.lng : selectedPin!.lng;
    final title = isMeetup
        ? '${selectedMeetup.label} · by ${selectedMeetup.isSelf ? 'You' : selectedMeetup.setByName}'
        : (selectedPin!.isSelf
            ? '${selectedPin.name} (You)'
            : selectedPin.name);
    final updatedAt = isMeetup ? selectedMeetup.updatedAt : selectedPin!.updatedAt;
    final dotColor = isMeetup
        ? const Color(0xFFD97706)
        : (selectedPin!.isSelf ? AppTheme.accent : AppTheme.info);

    String? distanceInfo;
    if (isMeetup) {
      distanceInfo = meetupDistLabel != null ? '$meetupDistLabel from you' : null;
    } else if (!selectedPin!.isSelf && selfPin != null) {
      final meters = c.distanceMetersBetween(
        selfPin.lat,
        selfPin.lng,
        selectedPin.lat,
        selectedPin.lng,
      );
      final bearing = c.compassBearing(
        selfPin.lat,
        selfPin.lng,
        selectedPin.lat,
        selectedPin.lng,
      );
      distanceInfo = '${c.formatDistance(meters)} $bearing from you';
    }

    return Center(
      key: ValueKey<String>(
        isMeetup
            ? 'meetup_${selectedMeetup.lat}_${selectedMeetup.lng}'
            : selectedPin!.peerId,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: (isDark ? const Color(0xFF111216) : Colors.white)
                .withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(AppTheme.radiusCard),
            border: Border.all(color: hairline),
          ),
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
                      color: dotColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    _formatUpdatedAgo(updatedAt),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(fontSize: 11.5),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _selectedPinId = null;
                      _selectedMeetup = false;
                    }),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    tooltip: 'Close',
                  ),
                ],
              ),
              if (distanceInfo != null) ...[
                const SizedBox(height: 4),
                Text(
                  distanceInfo,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.accentText(isDark),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
                      '${(!isMeetup && selectedPin!.accuracy > 0) ? ' · ±${selectedPin.accuracy.round()} m' : ''}',
                      style: AppTheme.monoStyle(
                        context,
                        fontSize: 12,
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
                              '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                        ),
                      );
                      c.showToast('Copied coordinates.');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    tooltip: 'Copy coordinates',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        final ok = await launchUrl(
                          _googleMapsSearchUri(lat, lng),
                          mode: LaunchMode.externalApplication,
                        );
                        if (!ok) {
                          c.showToast('Could not open Google Maps.');
                        }
                      } catch (_) {
                        c.showToast('Could not open Google Maps.');
                      }
                    },
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Google Maps'),
                  ),
                  if (isMeetup || (selectedPin != null && !selectedPin.isSelf))
                    OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final ok = await launchUrl(
                            _googleMapsDirectionsUri(lat, lng, selfPin),
                            mode: LaunchMode.externalApplication,
                          );
                          if (!ok) {
                            c.showToast('Could not open directions.');
                          }
                        } catch (_) {
                          c.showToast('Could not open directions.');
                        }
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.directions_rounded, size: 16),
                      label: const Text('Directions'),
                    ),
                  if (isMeetup) ...[
                    OutlinedButton.icon(
                      onPressed: () =>
                          _enterMeetupPickMode(focus: LatLng(lat, lng)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.edit_location_alt_rounded, size: 16),
                      label: const Text('Move'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        c.clearMeetupPin();
                        setState(() => _selectedMeetup = false);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.danger,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Clear'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingMapChipButton extends StatelessWidget {
  final Color glassBg;
  final Color hairline;
  final IconData icon;
  final Color? iconColor;
  final Color? textColor;
  final String label;
  final VoidCallback? onTap;

  const _FloatingMapChipButton({
    required this.glassBg,
    required this.hairline,
    required this.icon,
    this.iconColor,
    this.textColor,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.5 : 1.0,
      child: Material(
        color: glassBg,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          onTap: onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(color: hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: iconColor),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapOverlayIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _MapOverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: (isDark ? const Color(0xFF111216) : Colors.white)
            .withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: Icon(icon, size: 19),
          ),
        ),
      ),
    );
  }
}
