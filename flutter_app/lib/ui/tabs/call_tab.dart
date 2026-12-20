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

  bool _speakerOn = true;
  bool _mirrorLocal = true;
  bool _spotlightMode = true;
  bool _defaultFitAll = false;
  final Map<String, bool> _tileFitContain = {};
  bool _localInitialized = false;
  bool _disposed = false;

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
    bool highlighted = false,
    VoidCallback? onTap,
    VoidCallback? onDoubleTap,
  }) {
    final radius = BorderRadius.circular(isCompact ? 16 : 20);
    final isLocal = id == _localTileId;

    return GestureDetector(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: const Color(0xFF0E1015),
          border: Border.all(
            color: highlighted
                ? AppTheme.accent
                : Colors.white.withValues(alpha: isCompact ? 0.28 : 0.10),
            width: highlighted ? 2.2 : 1,
          ),
          boxShadow: isCompact
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.42),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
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

              // Lightweight top-right route/screen pill + Fit/Fill & Zoom controls
              if (!isCompact)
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
                            borderRadius: BorderRadius.circular(10),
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

              // Bottom-left name & mute pill
              Positioned(
                left: 8,
                bottom: 8,
                right: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 7 : 9,
                          vertical: isCompact ? 3 : 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(10),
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
                                  fontSize: isCompact ? 10.5 : 12,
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

              if (isCompact)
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    for (final pid in _remoteRenderers.keys) {
      if (!_tileOrder.contains(pid)) _tileOrder.add(pid);
    }
    _tileOrder.removeWhere((pid) => !_remoteRenderers.containsKey(pid));

    if (!c.inCall) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(24),
              padding: const EdgeInsets.all(26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: AppTheme.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      Icons.videocam_outlined,
                      size: 30,
                      color: AppTheme.accent,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Call Studio',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.peers.isEmpty
                        ? 'Connect at least 1 peer to start a direct IPv4/IPv6 encrypted voice or video call.'
                        : '${c.peers.length} peer${c.peers.length == 1 ? '' : 's'} ready in room.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 22),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: c.peers.isEmpty
                            ? null
                            : () => c
                                .startCall(video: true)
                                .then((_) => _syncStreams()),
                        icon: const Icon(Icons.videocam_rounded, size: 18),
                        label: const Text('Video Call'),
                      ),
                      OutlinedButton.icon(
                        onPressed: c.peers.isEmpty
                            ? null
                            : () => c
                                .startCall(video: false)
                                .then((_) => _syncStreams()),
                        icon: const Icon(Icons.call_rounded, size: 18),
                        label: const Text('Voice Call'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final activeLocalVideo = _hasActiveLocalVideo();
    final myInitials = c.displayName.trim().isEmpty
        ? 'Y'
        : c.displayName.trim().substring(0, 1).toUpperCase();
    final hasRemote = _tileOrder.isNotEmpty;
    final pipSize = _pipDimensions();

    return Column(
      children: [
        // Top Call Bar (isolated inside RepaintBoundary so drag never repaints blur!)
        RepaintBoundary(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(16),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(left: 2, right: 7),
                    decoration: BoxDecoration(
                      color: AppTheme.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  ValueListenableBuilder<Duration>(
                    valueListenable: _elapsed,
                    builder: (_, d, __) => Text(
                      _formatDuration(d),
                      style: AppTheme.monoStyle(
                        context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  DropdownButtonHideUnderline(
                    child: DropdownButton<VideoQualityPreset>(
                      value: c.videoQuality,
                      isDense: true,
                      dropdownColor: Theme.of(context).colorScheme.surface,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                      items: VideoQualityPreset.values
                          .map((q) => DropdownMenuItem(
                                value: q,
                                child: Text(q.shortLabel),
                              ))
                          .toList(),
                      onChanged: (q) {
                        if (q != null) c.setQuality(q);
                      },
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () {
                      setState(() {
                        _defaultFitAll = !_defaultFitAll;
                        _tileFitContain.clear();
                      });
                    },
                    icon: Icon(
                      _defaultFitAll
                          ? Icons.fit_screen_rounded
                          : Icons.aspect_ratio_rounded,
                      size: 19,
                      color: _defaultFitAll ? AppTheme.accent : null,
                    ),
                    tooltip: _defaultFitAll
                        ? 'Fit full frame (all tiles)'
                        : 'Auto fit (full screen shares)',
                  ),
                  IconButton(
                    onPressed: () =>
                        setState(() => _spotlightMode = !_spotlightMode),
                    icon: Icon(
                      _spotlightMode
                          ? Icons.grid_view_rounded
                          : Icons.picture_in_picture_rounded,
                      size: 19,
                    ),
                    tooltip: _spotlightMode ? 'Grid layout' : 'Spotlight layout',
                  ),
                  IconButton(
                    onPressed: () =>
                        setState(() => _mirrorLocal = !_mirrorLocal),
                    icon: Icon(
                      Icons.flip_rounded,
                      size: 19,
                      color: _mirrorLocal ? AppTheme.accent : null,
                    ),
                    tooltip: 'Mirror self view',
                  ),
                  IconButton(
                    onPressed: c.enterAndroidPip,
                    icon: const Icon(
                      Icons.picture_in_picture_alt_rounded,
                      size: 19,
                    ),
                    tooltip: 'Android PiP',
                  ),
                ],
              ),
            ),
          ),
        ),

        // Interactive Movable Video Stage
        Expanded(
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
                // Keep inside bounds smoothly after rotation or resize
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
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Column(
                    children: [
                      if (allIds.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Hold & drag to swap · Tap Fit/Expand to adjust view',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11),
                          ),
                        ),
                      Expanded(
                        child: GridView.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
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
                                    if (peer.latencyMs > 0)
                                      '${peer.latencyMs}ms',
                                  ].join(' · ');

                            final tile = _buildVideoTile(
                              id: id,
                              label: isLocal ? 'You' : (peer?.name ?? 'Peer'),
                              initials: isLocal
                                  ? myInitials
                                  : (peer?.initials ?? '?'),
                              renderer: isLocal
                                  ? (_localInitialized ? _localRenderer : null)
                                  : _remoteRenderers[id],
                              showVideo: isLocal
                                  ? activeLocalVideo
                                  : _peerHasVideo(id),
                              mirror: isLocal && _mirrorLocal,
                              micMuted: isLocal
                                  ? c.webrtc.micMuted
                                  : (peer?.micMuted ?? false),
                              screenSharing: isLocal
                                  ? c.webrtc.isScreenSharing
                                  : (peer?.screenSharing ?? false),
                              badgeText:
                                  (routeTag != null && routeTag.isNotEmpty)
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
                      ),
                    ],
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

              // Build floating tile ONCE outside ValueListenableBuilder so dragging
              // never rebuilds the tile or RTCVideoView!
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
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                        child: buildById(spotlightId, compact: false),
                      ),
                    ),
                  ),

                  if (!hasRemote)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 18,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(14),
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

                  // Pure GPU-composited Transform.translate drag (zero layout/blur rebuilds!)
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

        // Floating Glassy Call Controls Dock (isolated in RepaintBoundary)
        RepaintBoundary(
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: GlassSurface(
                borderRadius: BorderRadius.circular(24),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    IconButton.filledTonal(
                      onPressed: c.toggleMic,
                      icon: Icon(c.webrtc.micMuted
                          ? Icons.mic_off_rounded
                          : Icons.mic_rounded),
                      tooltip: c.webrtc.micMuted ? 'Unmute' : 'Mute',
                    ),
                    IconButton.filledTonal(
                      onPressed: () =>
                          c.toggleCam().then((_) => _syncStreams()),
                      icon: Icon(activeLocalVideo
                          ? Icons.videocam_rounded
                          : Icons.videocam_off_rounded),
                      tooltip:
                          activeLocalVideo ? 'Turn camera off' : 'Turn camera on',
                    ),
                    IconButton.filledTonal(
                      onPressed: c.webrtc.isScreenSharing
                          ? null
                          : c.webrtc.switchCamera,
                      icon: const Icon(Icons.cameraswitch_rounded),
                      tooltip: 'Switch camera',
                    ),
                    IconButton.filledTonal(
                      onPressed: () async {
                        _speakerOn = !_speakerOn;
                        try {
                          await Helper.setSpeakerphoneOn(_speakerOn);
                        } catch (_) {}
                        if (mounted) setState(() {});
                      },
                      icon: Icon(_speakerOn
                          ? Icons.volume_up_rounded
                          : Icons.hearing_rounded),
                      tooltip: _speakerOn ? 'Speaker on' : 'Earpiece',
                    ),
                    IconButton.filledTonal(
                      style: c.webrtc.isScreenSharing
                          ? IconButton.styleFrom(
                              backgroundColor: AppTheme.accent,
                              foregroundColor: Colors.white,
                            )
                          : null,
                      onPressed: c.screenShareBusy
                          ? null
                          : () => c.toggleScreenShare().then((_) => _syncStreams()),
                      icon: c.screenShareBusy
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: c.webrtc.isScreenSharing
                                    ? Colors.white
                                    : null,
                              ),
                            )
                          : Icon(
                              c.webrtc.isScreenSharing
                                  ? Icons.stop_screen_share_rounded
                                  : Icons.screen_share_rounded,
                              color: c.webrtc.isScreenSharing ? Colors.white : null,
                            ),
                      tooltip: c.webrtc.isScreenSharing
                          ? 'Stop sharing'
                          : 'Share screen',
                    ),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: AppTheme.danger,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => c.endCall(notifyPeers: true),
                      icon: const Icon(Icons.call_end_rounded,
                          color: Colors.white),
                      tooltip: 'End call',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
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
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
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
