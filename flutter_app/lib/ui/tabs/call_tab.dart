import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../theme/app_theme.dart';

class CallTab extends StatefulWidget {
  final AppController controller;
  const CallTab({super.key, required this.controller});

  @override
  State<CallTab> createState() => _CallTabState();
}

class _CallTabState extends State<CallTab> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final Map<String, RTCVideoRenderer> _remoteRenderers = {};

  bool _showStats = false;
  bool _mirrorLocal = true;
  bool _spotlightMode = true;
  bool _defaultFitAll = false;
  final Map<String, bool> _tileFitContain = {};
  bool _localInitialized = false;
  bool _disposed = false;
  bool _syncing = false;
  bool _syncPending = false;

  // Movable / reorderable tile state
  final List<String> _tileOrder = [];
  String? _pinnedPeerId; // null = auto first remote; _localTileId = self in spotlight
  // ValueNotifier moves ONLY the composited floating GPU layer with zero setState rebuilds!
  final ValueNotifier<Offset> _pipOffset = ValueNotifier<Offset>(Offset.zero);
  bool _pipOffsetInitialized = false;
  int _pipSizeStep = 0; // 0: compact, 1: medium, 2: large
  String? _dragHoverId;

  // Live call duration ticker (updates only the tiny timer label!)
  Timer? _durationTimer;
  final ValueNotifier<Duration> _elapsed = ValueNotifier<Duration>(Duration.zero);

  static const String _localTileId = '__local__';

  @override
  void initState() {
    super.initState();
    _initRenderers();
    _syncDurationTimer();
  }

  void _syncDurationTimer() {
    final started = widget.controller.callStartedAt;
    if (widget.controller.inCall && started != null) {
      _elapsed.value = DateTime.now().difference(started);
      _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (_disposed) return;
        final s = widget.controller.callStartedAt;
        if (s != null) {
          _elapsed.value = DateTime.now().difference(s);
        }
      });
    } else {
      _durationTimer?.cancel();
      _durationTimer = null;
      _elapsed.value = Duration.zero;
    }
  }

  String _formatDuration(Duration d) {
    final hrs = d.inHours;
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hrs > 0 ? '$hrs:$mins:$secs' : '$mins:$secs';
  }

  Future<void> _initRenderers() async {
    try {
      await _localRenderer.initialize();
      _localInitialized = true;
      if (!_disposed) await _syncStreams();
    } catch (_) {}
  }

  Future<void> _syncStreams() async {
    if (_disposed) return;
    if (_syncing) {
      _syncPending = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _syncPending = false;
        bool changed = false;
        final activeLocal = widget.controller.webrtc.isScreenSharing
            ? widget.controller.webrtc.screenStream
            : widget.controller.webrtc.localStream;
        if (_localInitialized && _localRenderer.srcObject != activeLocal) {
          try {
            if (_localRenderer.srcObject != null) {
              _localRenderer.srcObject = null;
            }
            _localRenderer.srcObject = activeLocal;
          } catch (_) {}
          changed = true;
        }

        final streams = widget.controller.webrtc.remoteStreams;
        for (final pid in _remoteRenderers.keys.toList()) {
          if (!streams.containsKey(pid)) {
            final old = _remoteRenderers.remove(pid);
            _tileOrder.remove(pid);
            if (_pinnedPeerId == pid) _pinnedPeerId = null;
            try {
              await old?.dispose();
            } catch (_) {}
            changed = true;
          }
        }
        for (final entry in streams.entries) {
          if (_disposed) return;
          var r = _remoteRenderers[entry.key];
          if (r == null) {
            r = RTCVideoRenderer();
            try {
              await r.initialize();
            } catch (_) {
              continue;
            }
            if (_disposed) {
              try {
                await r.dispose();
              } catch (_) {}
              return;
            }
            _remoteRenderers[entry.key] = r;
            if (!_tileOrder.contains(entry.key)) {
              _tileOrder.add(entry.key);
            }
            changed = true;
          }
          if (r.srcObject != entry.value) {
            r.srcObject = entry.value;
            changed = true;
          }
        }
        if (changed && mounted && !_disposed) setState(() {});
      } while (_syncPending && !_disposed);
    } finally {
      _syncing = false;
    }
  }

  @override
  void didUpdateWidget(covariant CallTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncStreams();
    _syncDurationTimer();
  }

  @override
  void dispose() {
    _disposed = true;
    _durationTimer?.cancel();
    _pipOffset.dispose();
    _elapsed.dispose();
    if (_localInitialized) {
      try {
        _localRenderer.srcObject = null;
        _localRenderer.dispose();
      } catch (_) {}
    }
    for (final r in _remoteRenderers.values) {
      try {
        r.srcObject = null;
        r.dispose();
      } catch (_) {}
    }
    _remoteRenderers.clear();
    super.dispose();
  }

  Size _pipDimensions() => switch (_pipSizeStep) {
        1 => const Size(140, 192),
        2 => const Size(172, 232),
        _ => const Size(110, 152),
      };

  void _swapTiles(String fromId, String toId) {
    if (fromId == toId) return;
    setState(() {
      if (fromId == _localTileId || toId == _localTileId) {
        final other = fromId == _localTileId ? toId : fromId;
        _pinnedPeerId = _pinnedPeerId == _localTileId ? other : _localTileId;
        return;
      }
      final i = _tileOrder.indexOf(fromId);
      final j = _tileOrder.indexOf(toId);
      if (i != -1 && j != -1) {
        final tmp = _tileOrder[i];
        _tileOrder[i] = _tileOrder[j];
        _tileOrder[j] = tmp;
      }
      if (_pinnedPeerId == fromId) {
        _pinnedPeerId = toId;
      } else if (_pinnedPeerId == toId) {
        _pinnedPeerId = fromId;
      }
    });
  }

  bool _hasActiveLocalVideo() {
    final c = widget.controller;
    if (c.webrtc.isScreenSharing) return c.webrtc.screenStream != null;
    final hasTrack =
        c.webrtc.localStream?.getVideoTracks().isNotEmpty ?? false;
    return hasTrack && !c.webrtc.camMuted;
  }

  bool _peerHasVideo(String peerId) {
    final p = widget.controller.peers[peerId];
    final stream = widget.controller.webrtc.remoteStreams[peerId];
    if (stream == null) return false;
    final tracks = stream.getVideoTracks();
    if (tracks.isEmpty) return false;
    if (p?.screenSharing == true) return true;
    // Allow live remote video track to show if peer didn't explicitly mute cam
    // (or if track itself is active and wider than tall, e.g. laptop screen share).
    if (p?.camMuted == true) {
      final r = _remoteRenderers[peerId];
      final v = r?.value;
      if (v != null && v.width > v.height * 1.18) return true;
      return false;
    }
    return true;
  }

  bool _shouldUseContain({
    required String id,
    required bool isLocal,
    required bool screenSharing,
    required RTCVideoValue? videoValue,
  }) {
    final override = _tileFitContain[id];
    if (override != null) return override;
    if (screenSharing) return true;
    if (_defaultFitAll) return true;
    // Automatically show full frame for wide landscape remote feeds (e.g. laptop screen shares)
    if (!isLocal &&
        videoValue != null &&
        videoValue.height > 0 &&
        videoValue.width > videoValue.height * 1.18) {
      return true;
    }
    return false;
  }

  void _openFullscreenViewer({
    required String id,
    required String label,
    required RTCVideoRenderer renderer,
    required bool mirror,
    required bool isLocal,
    required bool screenSharing,
  }) {
    final initialContain = _shouldUseContain(
      id: id,
      isLocal: isLocal,
      screenSharing: screenSharing,
      videoValue: renderer.value,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _FullscreenVideoViewer(
          controller: widget.controller,
          streamPeerId: isLocal ? null : id,
          label: label,
          renderer: renderer,
          mirror: mirror && !screenSharing,
          screenSharing: screenSharing,
          initialContain: initialContain,
          onFitChanged: (useContain) {
            if (mounted && !_disposed) {
              setState(() => _tileFitContain[id] = useContain);
            }
          },
        ),
      ),
    );
  }

  Widget _buildVideoTile({
    required String id,
    required String label,
    required String initials,
    required RTCVideoRenderer? renderer,
    required bool showVideo,
    required bool mirror,
    required bool micMuted,
    required bool screenSharing,
    String? badgeText,
    bool isCompact = false,
    bool isPipWindow = false,
    bool highlighted = false,
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    final radius = isPipWindow
        ? BorderRadius.zero
        : BorderRadius.circular(AppTheme.radiusCard);
    final isLocal = id == _localTileId;

    return GestureDetector(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: const Color(0xFF0A0C10),
          border: isPipWindow
              ? null
              : Border.all(
                  color: highlighted
                      ? AppTheme.accent
                      : Colors.white
                          .withValues(alpha: isCompact ? 0.28 : 0.12),
                  width: highlighted ? 2.0 : 1.0,
                ),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (showVideo && renderer != null)
                RepaintBoundary(
                  child: ValueListenableBuilder<RTCVideoValue>(
                    valueListenable: renderer,
                    builder: (_, videoVal, __) {
                      final useContain = _shouldUseContain(
                        id: id,
                        isLocal: isLocal,
                        screenSharing: screenSharing,
                        videoValue: videoVal,
                      );
                      return RTCVideoView(
                        renderer,
                        mirror: mirror && !screenSharing,
                        objectFit: useContain
                            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                            : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      );
                    },
                  ),
                )
              else
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF191D26), Color(0xFF0D0F14)],
                    ),
                  ),
                ),

              if (!showVideo || renderer == null)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: isCompact ? 42 : 68,
                        height: isCompact ? 42 : 68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (isLocal
                                  ? AppTheme.accent
                                  : AppTheme.peerColor(id, isDark: true))
                              .withValues(alpha: 0.22),
                          border: Border.all(
                            color: (isLocal
                                    ? AppTheme.accent
                                    : AppTheme.peerColor(id, isDark: true))
                                .withValues(alpha: 0.60),
                            width: 1.5,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initials,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: isCompact ? 15 : 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!isCompact) ...[
                        const SizedBox(height: 10),
                        Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // Lightweight top-right route/screen tag + Fit/Fill & Zoom controls
              if (!isCompact && !isPipWindow)
                Positioned(
                  right: 10,
                  top: 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (screenSharing || badgeText != null)
                        Container(
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.58),
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusControl),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Text(
                            screenSharing ? 'Sharing screen' : badgeText!,
                            style: AppTheme.monoStyle(
                              context,
                              fontSize: 10.5,
                              color: screenSharing
                                  ? AppTheme.accent
                                  : Colors.white,
                            ),
                          ),
                        ),
                      if (showVideo && renderer != null) ...[
                        ValueListenableBuilder<RTCVideoValue>(
                          valueListenable: renderer,
                          builder: (_, videoVal, __) {
                            final usingContain = _shouldUseContain(
                              id: id,
                              isLocal: isLocal,
                              screenSharing: screenSharing,
                              videoValue: videoVal,
                            );
                            return _TileMiniButton(
                              icon: usingContain
                                  ? Icons.zoom_out_map_rounded
                                  : Icons.fit_screen_rounded,
                              tooltip: usingContain
                                  ? 'Fill tile (crop)'
                                  : 'Fit full screen',
                              onTap: () {
                                setState(() {
                                  _tileFitContain[id] = !usingContain;
                                });
                              },
                            );
                          },
                        ),
                        const SizedBox(width: 5),
                        _TileMiniButton(
                          icon: Icons.open_in_full_rounded,
                          tooltip: 'Fullscreen & pinch zoom',
                          onTap: () => _openFullscreenViewer(
                            id: id,
                            label: label,
                            renderer: renderer,
                            mirror: mirror,
                            isLocal: isLocal,
                            screenSharing: screenSharing,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

              // Bottom-left name & mute chip
              Positioned(
                left: isPipWindow ? 6 : 8,
                bottom: isPipWindow ? 6 : 8,
                right: isPipWindow ? 6 : 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: (isCompact || isPipWindow) ? 7 : 9,
                          vertical: (isCompact || isPipWindow) ? 3 : 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (micMuted) ...[
                              const Icon(
                                Icons.mic_off_rounded,
                                size: 12,
                                color: Colors.redAccent,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: (isCompact || isPipWindow)
                                      ? 10.5
                                      : 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (isCompact && !isPipWindow)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.56),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.open_with_rounded,
                      size: 12,
                      color: Colors.white70,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDraggableGridTile({
    required String id,
    required Widget child,
  }) {
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != id,
      onMove: (_) {
        if (_dragHoverId != id) setState(() => _dragHoverId = id);
      },
      onLeave: (_) {
        if (_dragHoverId == id) setState(() => _dragHoverId = null);
      },
      onAcceptWithDetails: (d) {
        setState(() => _dragHoverId = null);
        _swapTiles(d.data, id);
      },
      builder: (ctx, _, __) {
        return LongPressDraggable<String>(
          data: id,
          feedback: Material(
            color: Colors.transparent,
            child: Opacity(
              opacity: 0.90,
              child: SizedBox(width: 150, height: 190, child: child),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.35, child: child),
          child: child,
        );
      },
    );
  }

  IconData _audioRouteIcon(AudioOutputRoute route) => switch (route) {
        AudioOutputRoute.speaker => Icons.volume_up_rounded,
        AudioOutputRoute.earpiece => Icons.hearing_rounded,
        AudioOutputRoute.bluetooth => Icons.bluetooth_audio_rounded,
      };

  Future<void> _showAudioOutputSheet(
    BuildContext context,
    AppController c,
  ) async {
    await c.refreshAudioOutputs(requestBtPermission: true);
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: c,
        builder: (_, __) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final earpieceTitle = c.wiredHeadsetAvailable
              ? 'Wired Headset / Earpiece'
              : 'Phone Earpiece';
          final btSub = c.bluetoothAvailable
              ? (c.bluetoothDeviceName != null &&
                      c.bluetoothDeviceName!.isNotEmpty
                  ? c.bluetoothDeviceName!
                  : 'Connected headset')
              : 'No Bluetooth headset detected';

          Widget routeTile({
            required AudioOutputRoute route,
            required IconData icon,
            required String title,
            required String subtitle,
            bool enabled = true,
          }) {
            final selected = c.audioOutputRoute == route;
            return ListTile(
              enabled: enabled,
              leading: Icon(
                icon,
                color: selected ? AppTheme.accentText(isDark) : null,
              ),
              title: Text(
                title,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
              trailing: selected
                  ? Icon(Icons.check_rounded, color: AppTheme.accentText(isDark))
                  : null,
              onTap: !enabled
                  ? null
                  : () async {
                      await c.setAudioOutput(route);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
            );
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).dividerColor,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      'Audio Output',
                      style: AppTheme.headingStyle(ctx, fontSize: 17),
                    ),
                  ),
                  const SizedBox(height: 6),
                  routeTile(
                    route: AudioOutputRoute.speaker,
                    icon: Icons.volume_up_rounded,
                    title: 'Speakerphone',
                    subtitle: 'Loudspeaker output',
                  ),
                  routeTile(
                    route: AudioOutputRoute.earpiece,
                    icon: Icons.hearing_rounded,
                    title: earpieceTitle,
                    subtitle: c.wiredHeadsetAvailable
                        ? 'Route audio to plugged headset'
                        : 'Private hold-to-ear speaker',
                  ),
                  routeTile(
                    route: AudioOutputRoute.bluetooth,
                    icon: Icons.bluetooth_audio_rounded,
                    title: 'Bluetooth Headset',
                    subtitle: btSub,
                    enabled: c.bluetoothAvailable,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPipStage(
    AppController c,
    bool activeLocalVideo,
    String myInitials,
  ) {
    Widget buildRemote(String pid) {
      final peer = c.peers[pid];
      return _buildVideoTile(
        id: pid,
        label: peer?.name ?? 'Peer',
        initials: peer?.initials ?? '?',
        renderer: _remoteRenderers[pid],
        showVideo: _peerHasVideo(pid),
        mirror: false,
        micMuted: peer?.micMuted ?? false,
        screenSharing: peer?.screenSharing ?? false,
        isPipWindow: true,
      );
    }

    final remoteIds = _tileOrder;
    if (remoteIds.isEmpty) {
      if (c.peers.isNotEmpty) {
        final peer = c.peers.values.first;
        return ColoredBox(
          color: const Color(0xFF0A0C10),
          child: SizedBox.expand(
            child: _buildVideoTile(
              id: peer.id,
              label: peer.name,
              initials: peer.initials,
              renderer: null,
              showVideo: false,
              mirror: false,
              micMuted: peer.micMuted,
              screenSharing: peer.screenSharing,
              isPipWindow: true,
            ),
          ),
        );
      }
      return ColoredBox(
        color: const Color(0xFF0A0C10),
        child: SizedBox.expand(
          child: _buildVideoTile(
            id: _localTileId,
            label: 'You',
            initials: myInitials,
            renderer: _localInitialized ? _localRenderer : null,
            showVideo: activeLocalVideo,
            mirror: _mirrorLocal,
            micMuted: c.webrtc.micMuted,
            screenSharing: c.webrtc.isScreenSharing,
            isPipWindow: true,
          ),
        ),
      );
    }

    if (remoteIds.length == 1) {
      return ColoredBox(
        color: const Color(0xFF0A0C10),
        child: SizedBox.expand(child: buildRemote(remoteIds.first)),
      );
    }

    if (remoteIds.length == 2) {
      return ColoredBox(
        color: const Color(0xFF0A0C10),
        child: Row(
          children: [
            Expanded(child: buildRemote(remoteIds[0])),
            const SizedBox(width: 2),
            Expanded(child: buildRemote(remoteIds[1])),
          ],
        ),
      );
    }

    final capped = remoteIds.take(4).toList();
    return ColoredBox(
      color: const Color(0xFF0A0C10),
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(child: buildRemote(capped[0])),
                const SizedBox(width: 2),
                Expanded(child: buildRemote(capped[1])),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Expanded(
            child: Row(
              children: [
                Expanded(child: buildRemote(capped[2])),
                if (capped.length > 3) ...[
                  const SizedBox(width: 2),
                  Expanded(child: buildRemote(capped[3])),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    for (final pid in _remoteRenderers.keys) {
      if (!_tileOrder.contains(pid)) _tileOrder.add(pid);
    }
    _tileOrder.removeWhere((pid) => !_remoteRenderers.containsKey(pid));

    final activeLocalVideo = _hasActiveLocalVideo();
    final myInitials = c.displayName.trim().isEmpty
        ? 'Y'
        : c.displayName.trim().substring(0, 1).toUpperCase();

    if (c.isInPipMode) {
      return _buildPipStage(c, activeLocalVideo, myInitials);
    }

    final hasRemote = _tileOrder.isNotEmpty;
    final pipSize = _pipDimensions();
    final stats = c.latestCallStats;

    if (!c.inCall) {
      final peerList = c.peers.values.toList();
      return Container(
        color: const Color(0xFF0B0C0E),
        width: double.infinity,
        height: double.infinity,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFF121418),
                  borderRadius: BorderRadius.circular(AppTheme.radiusModal),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.10),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.32),
                            ),
                          ),
                          child: const Icon(
                            Icons.videocam_outlined,
                            size: 22,
                            color: Color(0xFF34D399),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Start a call',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Your voice and video stream directly peer to peer.',
                                style: TextStyle(
                                  color: Color(0xFFA1A1AA),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    if (peerList.isEmpty) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'No one else has joined this room yet. Share the invite link or pair a peer to connect and ring them directly.',
                        style: TextStyle(
                          color: Color(0xFFA1A1AA),
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ] else ...[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 260),
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: peerList.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: Colors.white.withValues(alpha: 0.08),
                          ),
                          itemBuilder: (_, idx) {
                            final peer = peerList[idx];
                            final connected = peer.isConnected;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      CircleAvatar(
                                        radius: 18,
                                        backgroundColor: const Color(0xFF27272A),
                                        child: Text(
                                          peer.initials,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        right: -1,
                                        bottom: -1,
                                        child: Container(
                                          width: 10,
                                          height: 10,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: connected
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF71717A),
                                            border: Border.all(
                                              color: const Color(0xFF121418),
                                              width: 2,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          peer.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          connected
                                              ? (peer.latencyMs > 0
                                                  ? 'Ready · ${peer.latencyMs} ms'
                                                  : 'Ready')
                                              : 'Connecting…',
                                          style: const TextStyle(
                                            color: Color(0xFFA1A1AA),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    style: IconButton.styleFrom(
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.08),
                                      foregroundColor: Colors.white,
                                    ),
                                    onPressed: !connected
                                        ? null
                                        : () => c
                                            .startCall(video: false)
                                            .then((_) => _syncStreams()),
                                    icon: const Icon(Icons.call_rounded, size: 18),
                                    tooltip: 'Voice call',
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton.filled(
                                    style: IconButton.styleFrom(
                                      backgroundColor: const Color(0xFFF4F5F7),
                                      foregroundColor: const Color(0xFF09090B),
                                    ),
                                    onPressed: !connected
                                        ? null
                                        : () => c
                                            .startCall(video: true)
                                            .then((_) => _syncStreams()),
                                    icon: const Icon(
                                      Icons.videocam_rounded,
                                      size: 18,
                                    ),
                                    tooltip: 'Video call',
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.16),
                                ),
                              ),
                              onPressed: () => c
                                  .startCall(video: false)
                                  .then((_) => _syncStreams()),
                              icon: const Icon(Icons.call_rounded, size: 17),
                              label: const Text('Voice Call'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFF4F5F7),
                                foregroundColor: const Color(0xFF09090B),
                              ),
                              onPressed: () => c
                                  .startCall(video: true)
                                  .then((_) => _syncStreams()),
                              icon:
                                  const Icon(Icons.videocam_rounded, size: 18),
                              label: const Text('Video Call'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Active Call Stage (matches HTML Ea full-bleed dark studio + floating bottom dock)
    return ColoredBox(
      color: const Color(0xFF0B0C0E),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Full-bleed video stage above the floating bottom dock
          Positioned.fill(
            bottom: 84,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final stageW = constraints.maxWidth;
                final stageH = constraints.maxHeight;
                final maxX = (stageW - pipSize.width - 10).clamp(10.0, stageW);
                final maxY = (stageH - pipSize.height - 10).clamp(10.0, stageH);

                if (!_pipOffsetInitialized) {
                  _pipOffset.value = Offset(
                    (stageW - pipSize.width - 14).clamp(10.0, maxX),
                    (stageH - pipSize.height - 14).clamp(10.0, maxY),
                  );
                  _pipOffsetInitialized = true;
                } else {
                  final cur = _pipOffset.value;
                  final cx = cur.dx.clamp(10.0, maxX);
                  final cy = cur.dy.clamp(10.0, maxY);
                  if (cx != cur.dx || cy != cur.dy) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_disposed) {
                        _pipOffset.value = Offset(cx, cy);
                      }
                    });
                  }
                }

                if (!_spotlightMode) {
                  final allIds = [..._tileOrder, _localTileId];
                  final hasWideFeed = _tileOrder.any((pid) {
                    final p = c.peers[pid];
                    if (p?.screenSharing == true) return true;
                    final v = _remoteRenderers[pid]?.value;
                    return v != null && v.height > 0 && v.width > v.height * 1.18;
                  }) || c.webrtc.isScreenSharing;
                  final isLandscapeScreen = stageW > stageH;
                  final crossAxisCount = allIds.length <= 2
                      ? (isLandscapeScreen && allIds.length == 2 ? 2 : 1)
                      : 2;
                  final aspectRatio = allIds.length <= 2
                      ? (hasWideFeed ? 1.55 : (isLandscapeScreen ? 1.25 : 1.12))
                      : (hasWideFeed ? 1.18 : 0.85);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(12, 48, 12, 6),
                    child: GridView.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        childAspectRatio: aspectRatio,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: allIds.length,
                      itemBuilder: (_, idx) {
                        final id = allIds[idx];
                        final isLocal = id == _localTileId;
                        final peer = isLocal ? null : c.peers[id];
                        final routeTag = peer == null
                            ? null
                            : [
                                if (peer.ipFamily != null) peer.ipFamily!,
                                if (peer.latencyMs > 0) '${peer.latencyMs}ms',
                              ].join(' · ');

                        final tile = _buildVideoTile(
                          id: id,
                          label: isLocal ? 'You' : (peer?.name ?? 'Peer'),
                          initials: isLocal ? myInitials : (peer?.initials ?? '?'),
                          renderer: isLocal
                              ? (_localInitialized ? _localRenderer : null)
                              : _remoteRenderers[id],
                          showVideo:
                              isLocal ? activeLocalVideo : _peerHasVideo(id),
                          mirror: isLocal && _mirrorLocal,
                          micMuted: isLocal
                              ? c.webrtc.micMuted
                              : (peer?.micMuted ?? false),
                          screenSharing: isLocal
                              ? c.webrtc.isScreenSharing
                              : (peer?.screenSharing ?? false),
                          badgeText: (routeTag != null && routeTag.isNotEmpty)
                              ? routeTag
                              : null,
                          highlighted: _dragHoverId == id,
                          onTap: () {
                            setState(() {
                              _pinnedPeerId = id;
                              _spotlightMode = true;
                            });
                          },
                        );
                        return _buildDraggableGridTile(id: id, child: tile);
                      },
                    ),
                  );
                }

                // Spotlight Mode with GPU-composited zero-lag draggable floating tile
                final spotlightId = hasRemote
                    ? ((_pinnedPeerId == _localTileId ||
                            (_pinnedPeerId != null &&
                                _tileOrder.contains(_pinnedPeerId)))
                        ? _pinnedPeerId!
                        : _tileOrder.first)
                    : _localTileId;

                final floatingId = hasRemote
                    ? (spotlightId == _localTileId
                        ? _tileOrder.first
                        : _localTileId)
                    : null;

                final extraRemoteIds = hasRemote
                    ? _tileOrder
                        .where((id) => id != spotlightId && id != floatingId)
                        .toList()
                    : const <String>[];

                Widget buildById(String id, {bool compact = false}) {
                  final isLocal = id == _localTileId;
                  final peer = isLocal ? null : c.peers[id];
                  final routeTag = peer == null
                      ? null
                      : [
                          if (peer.ipFamily != null) peer.ipFamily!,
                          if (peer.latencyMs > 0) '${peer.latencyMs}ms',
                        ].join(' · ');

                  return _buildVideoTile(
                    id: id,
                    label: isLocal ? 'You' : (peer?.name ?? 'Peer'),
                    initials: isLocal ? myInitials : (peer?.initials ?? '?'),
                    renderer: isLocal
                        ? (_localInitialized ? _localRenderer : null)
                        : _remoteRenderers[id],
                    showVideo: isLocal ? activeLocalVideo : _peerHasVideo(id),
                    mirror: isLocal && _mirrorLocal,
                    micMuted:
                        isLocal ? c.webrtc.micMuted : (peer?.micMuted ?? false),
                    screenSharing: isLocal
                        ? c.webrtc.isScreenSharing
                        : (peer?.screenSharing ?? false),
                    badgeText: (routeTag != null && routeTag.isNotEmpty)
                        ? routeTag
                        : null,
                    isCompact: compact,
                    highlighted: _dragHoverId == id,
                    onTap: compact
                        ? () {
                            setState(() => _pipSizeStep = (_pipSizeStep + 1) % 3);
                          }
                        : null,
                    onDoubleTap: compact
                        ? () => _swapTiles(id, spotlightId)
                        : (floatingId != null
                            ? () => _swapTiles(floatingId, spotlightId)
                            : null),
                  );
                }

                final Widget? floatingTileChild = floatingId == null
                    ? null
                    : RepaintBoundary(
                        child: SizedBox(
                          width: pipSize.width,
                          height: pipSize.height,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (details) {
                              final cur = _pipOffset.value;
                              _pipOffset.value = Offset(
                                (cur.dx + details.delta.dx).clamp(10.0, maxX),
                                (cur.dy + details.delta.dy).clamp(10.0, maxY),
                              );
                            },
                            child: buildById(floatingId, compact: true),
                          ),
                        ),
                      );

                return Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: buildById(spotlightId, compact: false),
                        ),
                      ),
                    ),

                    if (!hasRemote)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 56,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusControl),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: const Text(
                              'Waiting for peer to join the call…',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),

                    if (extraRemoteIds.isNotEmpty)
                      Positioned(
                        left: 16,
                        bottom: 14,
                        right: pipSize.width + 26,
                        height: 100,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: extraRemoteIds.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final pid = extraRemoteIds[i];
                            return SizedBox(
                              width: 82,
                              child: GestureDetector(
                                onTap: () =>
                                    setState(() => _pinnedPeerId = pid),
                                child: buildById(pid, compact: true),
                              ),
                            );
                          },
                        ),
                      ),

                    if (floatingTileChild != null)
                      Positioned(
                        left: 0,
                        top: 0,
                        child: ValueListenableBuilder<Offset>(
                          valueListenable: _pipOffset,
                          child: floatingTileChild,
                          builder: (_, offset, child) => Transform.translate(
                            offset: offset,
                            child: child,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),

          // Minimal floating top-left timer + expandable call stats chip
          Positioned(
            left: 16,
            top: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Material(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                    onTap: () => setState(() => _showStats = !_showStats),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusControl),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          ValueListenableBuilder<Duration>(
                            valueListenable: _elapsed,
                            builder: (_, d, __) => Text(
                              _formatDuration(d),
                              style: AppTheme.monoStyle(
                                context,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            c.videoQuality.shortLabel,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.insights_rounded,
                            size: 14,
                            color: _showStats
                                ? const Color(0xFF34D399)
                                : Colors.white70,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_showStats) ...[
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.78),
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusControl),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: stats == null
                        ? Text(
                            'Sampling WebRTC metrics…',
                            style: AppTheme.monoStyle(
                              context,
                              fontSize: 11,
                              color: Colors.white70,
                            ),
                          )
                        : Wrap(
                            spacing: 10,
                            runSpacing: 4,
                            children: [
                              Text(
                                '↑ ${stats.outKbps.round()}k',
                                style: AppTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '↓ ${stats.inKbps.round()}k',
                                style: AppTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${stats.rttMs} ms',
                                style: AppTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                  color: stats.rttMs > 180
                                      ? const Color(0xFFF87171)
                                      : Colors.white,
                                ),
                              ),
                              Text(
                                'Loss ${stats.packetLossPct.toStringAsFixed(1)}%',
                                style: AppTheme.monoStyle(
                                  context,
                                  fontSize: 11,
                                  color: stats.packetLossPct > 3.0
                                      ? const Color(0xFFF87171)
                                      : Colors.white70,
                                ),
                              ),
                              if (stats.resolution.isNotEmpty)
                                Text(
                                  stats.resolution,
                                  style: AppTheme.monoStyle(
                                    context,
                                    fontSize: 11,
                                    color: Colors.white70,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ],
            ),
          ),

          // Bottom Center Floating Dark Dock (matches HTML Ea dock exactly)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14161B).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _DockIconButton(
                          icon: c.webrtc.micMuted
                              ? Icons.mic_off_rounded
                              : Icons.mic_rounded,
                          tooltip: c.webrtc.micMuted ? 'Unmute' : 'Mute',
                          dangerOff: c.webrtc.micMuted,
                          onTap: c.toggleMic,
                        ),
                        const SizedBox(width: 6),
                        _DockIconButton(
                          icon: activeLocalVideo
                              ? Icons.videocam_rounded
                              : Icons.videocam_off_rounded,
                          tooltip: activeLocalVideo
                              ? 'Turn camera off'
                              : 'Turn camera on',
                          dangerOff: !activeLocalVideo,
                          onTap: () =>
                              c.toggleCam().then((_) => _syncStreams()),
                        ),
                        const SizedBox(width: 6),
                        _DockIconButton(
                          icon: Icons.cameraswitch_rounded,
                          tooltip: 'Switch camera',
                          onTap: c.webrtc.isScreenSharing
                              ? null
                              : c.webrtc.switchCamera,
                        ),
                        const SizedBox(width: 6),
                        _DockIconButton(
                          icon: c.webrtc.isScreenSharing
                              ? Icons.stop_screen_share_rounded
                              : Icons.screen_share_rounded,
                          tooltip: c.webrtc.isScreenSharing
                              ? 'Stop presenting'
                              : 'Share screen',
                          activeGreen: c.webrtc.isScreenSharing,
                          loading: c.screenShareBusy,
                          onTap: c.screenShareBusy
                              ? null
                              : () => c
                                  .toggleScreenShare()
                                  .then((_) => _syncStreams()),
                        ),
                        Container(
                          width: 1,
                          height: 22,
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                        _DockIconButton(
                          icon: _audioRouteIcon(c.audioOutputRoute),
                          tooltip: 'Audio output: ${c.audioOutputRoute.label}',
                          onTap: () => _showAudioOutputSheet(context, c),
                        ),
                        const SizedBox(width: 6),
                        _DockIconButton(
                          icon: Icons.tune_rounded,
                          tooltip: 'Layout & quality',
                          onTap: () => _showLayoutAndQualitySheet(context, c),
                        ),
                        const SizedBox(width: 6),
                        _DockIconButton(
                          icon: Icons.picture_in_picture_alt_rounded,
                          tooltip: 'Picture-in-Picture',
                          onTap: c.enterAndroidPip,
                        ),
                        Container(
                          width: 1,
                          height: 22,
                          margin: const EdgeInsets.symmetric(horizontal: 8),
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                        Tooltip(
                          message: 'End call',
                          child: Material(
                            color: AppTheme.danger,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => c.endCall(notifyPeers: true),
                              child: const SizedBox(
                                width: 46,
                                height: 42,
                                child: Icon(
                                  Icons.call_end_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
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
    );
  }

  Future<void> _showLayoutAndQualitySheet(
    BuildContext context,
    AppController c,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => ListenableBuilder(
          listenable: c,
          builder: (_, __) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).dividerColor,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Text(
                    'Layout & Quality',
                    style: AppTheme.headingStyle(ctx, fontSize: 17),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'STAGE LAYOUT',
                    style: AppTheme.monoStyle(
                      ctx,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _SheetToggleButton(
                          icon: Icons.picture_in_picture_rounded,
                          label: 'Spotlight',
                          selected: _spotlightMode,
                          isDark: isDark,
                          onTap: () {
                            setState(() => _spotlightMode = true);
                            Navigator.pop(ctx);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SheetToggleButton(
                          icon: Icons.grid_view_rounded,
                          label: 'Grid',
                          selected: !_spotlightMode,
                          isDark: isDark,
                          onTap: () {
                            setState(() => _spotlightMode = false);
                            Navigator.pop(ctx);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'VIDEO QUALITY',
                    style: AppTheme.monoStyle(
                      ctx,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: VideoQualityPreset.values.map((q) {
                      final sel = c.videoQuality == q;
                      return ChoiceChip(
                        label: Text(q.shortLabel),
                        selected: sel,
                        onSelected: (_) => c.setQuality(q),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fit full frame (no crop)'),
                    value: _defaultFitAll,
                    onChanged: (v) {
                      setState(() {
                        _defaultFitAll = v;
                        _tileFitContain.clear();
                      });
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mirror self camera'),
                    value: _mirrorLocal,
                    onChanged: (v) {
                      setState(() => _mirrorLocal = v);
                      setSheetState(() {});
                    },
                  ),
                ],
              ),
            ),
          );
          },
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool dangerOff;
  final bool activeGreen;
  final bool loading;

  const _DockIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.dangerOff = false,
    this.activeGreen = false,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = activeGreen
        ? const Color(0xFF059669)
        : (dangerOff
            ? Colors.redAccent.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.09));
    final fg = dangerOff ? const Color(0xFFFCA5A5) : Colors.white;
    final border = dangerOff
        ? Border.all(color: Colors.redAccent.withValues(alpha: 0.35))
        : null;

    return Tooltip(
      message: tooltip,
      child: Opacity(
        opacity: onTap == null && !loading ? 0.35 : 1.0,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: border,
              ),
              child: loading
                  ? const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    )
                  : Icon(icon, size: 19, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetToggleButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _SheetToggleButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppTheme.accent.withValues(alpha: 0.14)
          : (isDark ? AppTheme.inputDark : AppTheme.inputLight),
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        onTap: onTap,
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            border: Border.all(
              color: selected ? AppTheme.accent : Theme.of(context).dividerColor,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? AppTheme.accentText(isDark) : null,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TileMiniButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _TileMiniButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.60),
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Icon(icon, size: 15, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _FullscreenVideoViewer extends StatefulWidget {
  final AppController controller;
  final String? streamPeerId;
  final String label;
  final RTCVideoRenderer renderer;
  final bool mirror;
  final bool screenSharing;
  final bool initialContain;
  final ValueChanged<bool> onFitChanged;

  const _FullscreenVideoViewer({
    required this.controller,
    required this.streamPeerId,
    required this.label,
    required this.renderer,
    required this.mirror,
    required this.screenSharing,
    required this.initialContain,
    required this.onFitChanged,
  });

  @override
  State<_FullscreenVideoViewer> createState() => _FullscreenVideoViewerState();
}

class _FullscreenVideoViewerState extends State<_FullscreenVideoViewer> {
  final TransformationController _transformCtrl = TransformationController();
  late bool _contain;

  @override
  void initState() {
    super.initState();
    _contain = widget.initialContain;
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _toggleFit() {
    setState(() {
      _contain = !_contain;
      _transformCtrl.value = Matrix4.identity();
    });
    widget.onFitChanged(_contain);
  }

  void _resetOrZoom() {
    if (!_transformCtrl.value.isIdentity()) {
      _transformCtrl.value = Matrix4.identity();
    } else {
      _transformCtrl.value = Matrix4.diagonal3Values(2.0, 2.0, 1.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (ctx, _) {
        final streamAlive = widget.controller.inCall &&
            (widget.streamPeerId == null
                ? (widget.controller.webrtc.isScreenSharing
                    ? widget.controller.webrtc.screenStream != null
                    : widget.controller.webrtc.localStream != null)
                : widget.controller.webrtc.remoteStreams
                    .containsKey(widget.streamPeerId));

        return Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (streamAlive)
                  GestureDetector(
                    onDoubleTap: _resetOrZoom,
                    child: InteractiveViewer(
                      transformationController: _transformCtrl,
                      minScale: 1.0,
                      maxScale: 4.5,
                      panEnabled: true,
                      scaleEnabled: true,
                      child: SizedBox.expand(
                        child: RTCVideoView(
                          widget.renderer,
                          mirror: widget.mirror,
                          objectFit: _contain
                              ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                              : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        ),
                      ),
                    ),
                  )
                else
                  const Center(
                    child: Text(
                      'Video stream ended',
                      style: TextStyle(color: Colors.white70, fontSize: 15),
                    ),
                  ),
            Positioned(
              left: 12,
              right: 12,
              top: 10,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.screenSharing) ...[
                          Icon(
                            Icons.screen_share_rounded,
                            size: 14,
                            color: AppTheme.accent,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          widget.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  _TileMiniButton(
                    icon: _contain
                        ? Icons.zoom_out_map_rounded
                        : Icons.fit_screen_rounded,
                    tooltip: _contain ? 'Fill screen' : 'Fit full screen',
                    onTap: _toggleFit,
                  ),
                  const SizedBox(width: 8),
                  _TileMiniButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Close fullscreen',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Pinch to zoom · Drag to pan · Double-tap to reset',
                    style: TextStyle(color: Colors.white70, fontSize: 11.5),
                  ),
                ),
              ),
            ),
              ],
            ),
          ),
        );
      },
    );
  }
}
