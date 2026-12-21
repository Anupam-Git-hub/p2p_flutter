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
  bool _selectedMeetup = false;

  @override
  void dispose() {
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
          padding: const EdgeInsets.all(56),
        ),
      );
    }
  }

  void _dropMeetupAtCenter() {
    final c = widget.controller;
    final center = _mapCtrl.camera.center;
    c.setMeetupPin(center.latitude, center.longitude);
    setState(() {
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
    _fitPins();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline = Theme.of(context).dividerColor;

    final pins = c.locationPins.values.toList();
    final meetup = c.meetupPin;
    final selectedPin =
        _selectedPinId != null ? c.locationPins[_selectedPinId] : null;
    if (_selectedPinId != null && selectedPin == null) {
      _selectedPinId = null;
    }
    if (_selectedMeetup && meetup == null) {
      _selectedMeetup = false;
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              borderRadius: BorderRadius.circular(AppTheme.radiusCard),
              border: Border.all(color: hairline),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  FilledButton.icon(
                    onPressed: _confirmAndStartGps,
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          c.sharingLocation ? AppTheme.danger : null,
                      foregroundColor: c.sharingLocation ? Colors.white : null,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    icon: Icon(
                      c.sharingLocation
                          ? Icons.location_off
                          : Icons.my_location,
                      size: 16,
                    ),
                    label: Text(
                      c.sharingLocation ? 'Stop GPS' : 'Share GPS',
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _dropMeetupAtCenter,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(
                      Icons.flag_rounded,
                      size: 16,
                      color: Color(0xFFF59E0B),
                    ),
                    label: Text(meetup == null ? 'Meet pin' : 'Move meet pin'),
                  ),
                  const SizedBox(width: 10),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      isDense: true,
                      dropdownColor: Theme.of(context).colorScheme.surface,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 12.5,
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
                            fontSize: 12.5,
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
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed:
                        (pins.isEmpty && meetup == null) ? null : _fitPins,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    icon: const Icon(Icons.fit_screen, size: 16),
                    label: const Text('Fit'),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (remotePinsWithDist.isNotEmpty || meetup != null)
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                if (meetup != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                      onTap: () {
                        _mapCtrl.move(LatLng(meetup.lat, meetup.lng), 15);
                        setState(() {
                          _selectedPinId = null;
                          _selectedMeetup = true;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                          border: Border.all(
                            color:
                                const Color(0xFFF59E0B).withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.flag_rounded,
                              size: 14,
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
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusControl),
                      onTap: () {
                        _mapCtrl.move(LatLng(p.lat, p.lng), 15);
                        setState(() {
                          _selectedMeetup = false;
                          _selectedPinId = p.peerId;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          color: Theme.of(context).cardTheme.color,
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
                            const SizedBox(width: 6),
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
        if (remotePinsWithDist.isNotEmpty || meetup != null)
          const SizedBox(height: 6),
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapCtrl,
                options: MapOptions(
                  initialCenter: center,
                  initialZoom: (pins.isNotEmpty || meetup != null) ? 14 : 4,
                  onTap: (_, __) {
                    if (_selectedPinId != null || _selectedMeetup) {
                      setState(() {
                        _selectedPinId = null;
                        _selectedMeetup = false;
                      });
                    }
                  },
                  onLongPress: (_, latLng) {
                    c.setMeetupPin(latLng.latitude, latLng.longitude);
                    setState(() {
                      _selectedPinId = null;
                      _selectedMeetup = true;
                    });
                    c.showToast('Dropped "Meet here" pin for room.');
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
                              setState(() {
                                _selectedMeetup = false;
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

              // Compact bottom-right zoom & quick-pin floating rail
              if (selectedPin == null && !(_selectedMeetup && meetup != null))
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

              // In-app coordinates, distance/bearing & meetup popup card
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
                    selectedMeetup: _selectedMeetup ? meetup : null,
                    selfPin: selfPin,
                    meetupDistLabel: meetupDistLabel,
                  ),
                ),
              ),
            ],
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
        isMeetup ? 'meetup_${selectedMeetup.lat}' : selectedPin!.peerId,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: (isDark
                    ? const Color(0xFF15181E)
                    : Colors.white)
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
                    onPressed: () {
                      launchUrl(
                        _googleMapsSearchUri(lat, lng),
                        mode: LaunchMode.externalApplication,
                      );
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
                      onPressed: () {
                        launchUrl(
                          _googleMapsDirectionsUri(lat, lng, selfPin),
                          mode: LaunchMode.externalApplication,
                        );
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
                  if (isMeetup)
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
                      label: const Text('Clear pin'),
                    ),
                ],
              ),
            ],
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
        color: (isDark ? const Color(0xFF15181E) : Colors.white)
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
