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
  bool _localInitialized = false;
  bool _disposed = false;

  // Movable / reorderable tile state
  final List<String> _tileOrder = [];
  String? _pinnedPeerId; // null = auto first remote; 'local' = self in spotlight
  Offset _pipOffset = const Offset(16, 16); // distance from right/bottom before clamping
  bool _pipOffsetInitialized = false;
  int _pipSizeStep = 0; // 0: compact, 1: medium, 2: large
  String? _dragHoverId;

  // Live call duration ticker
  Timer? _durationTimer;
  Duration _elapsed = Duration.zero;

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
      _elapsed = DateTime.now().difference(started);
      _durationTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _disposed) return;
        final s = widget.controller.callStartedAt;
        if (s != null) {
          setState(() => _elapsed = DateTime.now().difference(s));
        }
      });
    } else {
      _durationTimer?.cancel();
      _durationTimer = null;
      _elapsed = Duration.zero;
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
      _localRenderer.srcObject = activeLocal;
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
    if (p?.camMuted == true && p?.screenSharing != true) return false;
    final stream = widget.controller.webrtc.remoteStreams[peerId];
    if (stream == null) return false;
    return stream.getVideoTracks().isNotEmpty;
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(isCompact ? 16 : 20);

    return GestureDetector(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: radius,
          color: const Color(0xFF0E1015),
          border: Border.all(
            color: highlighted
                ? AppTheme.accent
                : Colors.white.withValues(alpha: isCompact ? 0.24 : 0.10),
            width: highlighted ? 2.2 : 1,
          ),
          boxShadow: isCompact
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.40),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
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
                RTCVideoView(
                  renderer,
                  mirror: mirror && !screenSharing,
                  objectFit: screenSharing
                      ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                      : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: isDark
                          ? const [Color(0xFF161A22), Color(0xFF0D0F14)]
                          : const [Color(0xFF1F2430), Color(0xFF12151C)],
                    ),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: isCompact ? 42 : 68,
                          height: isCompact ? 42 : 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.accent.withValues(alpha: 0.18),
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.45),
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
                ),

              // Subtle top-right route/screen pill
              if (!isCompact && (screenSharing || badgeText != null))
                Positioned(
                  right: 10,
                  top: 10,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.52),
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
                        color: screenSharing ? AppTheme.accent : Colors.white,
                      ),
                    ),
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
                          color: Colors.black.withValues(alpha: 0.55),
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
                      color: Colors.black.withValues(alpha: 0.48),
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
              opacity: 0.88,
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

    // Ensure _tileOrder matches active remote renderers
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
                    child: const Icon(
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
        // Top Call Status, Quality, Layout & PiP Bar
        Padding(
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
                  decoration: const BoxDecoration(
                    color: AppTheme.accent,
                    shape: BoxShape.circle,
                  ),
                ),
                Text(
                  _formatDuration(_elapsed),
                  style: AppTheme.monoStyle(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                DropdownButtonHideUnderline(
                  child: DropdownButton<VideoQualityPreset>(
                    value: c.videoQuality,
                    isDense: true,
                    items: VideoQualityPreset.values
                        .map((q) => DropdownMenuItem(
                              value: q,
                              child: Text(
                                q.shortLabel,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ))
                        .toList(),
                    onChanged: (q) {
                      if (q != null) c.setQuality(q);
                    },
                  ),
                ),
                const Spacer(),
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
                  icon: const Icon(Icons.picture_in_picture_alt_rounded,
                      size: 19),
                  tooltip: 'Android PiP',
                ),
              ],
            ),
          ),
        ),

        // Interactive Movable Video Stage
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stageW = constraints.maxWidth;
              final stageH = constraints.maxHeight;

              if (!_pipOffsetInitialized) {
                _pipOffset = Offset(
                  (stageW - pipSize.width - 14).clamp(10, stageW),
                  (stageH - pipSize.height - 14).clamp(10, stageH),
                );
                _pipOffsetInitialized = true;
              }

              // Clamp floating tile safely inside stage bounds
              final maxX = (stageW - pipSize.width - 10).clamp(10.0, stageW);
              final maxY = (stageH - pipSize.height - 10).clamp(10.0, stageH);
              final clampedX = _pipOffset.dx.clamp(10.0, maxX);
              final clampedY = _pipOffset.dy.clamp(10.0, maxY);

              // Grid mode (drag-and-drop reorderable tiles!)
              if (!_spotlightMode) {
                final allIds = [..._tileOrder, _localTileId];
                return Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Column(
                    children: [
                      if (allIds.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'Hold & drag tiles to swap positions · Tap a tile to spotlight',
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
                            crossAxisCount: allIds.length <= 2 ? 1 : 2,
                            childAspectRatio: allIds.length <= 2 ? 1.05 : 0.80,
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
                              label: isLocal
                                  ? 'You'
                                  : (peer?.name ?? 'Peer'),
                              initials:
                                  isLocal ? myInitials : (peer?.initials ?? '?'),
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

              // Spotlight Mode with Freely Draggable Floating Tile
              final spotlightId = hasRemote
                  ? ((_pinnedPeerId == _localTileId ||
                          (_pinnedPeerId != null &&
                              _tileOrder.contains(_pinnedPeerId)))
                      ? _pinnedPeerId!
                      : _tileOrder.first)
                  : _localTileId;

              final floatingId = hasRemote
                  ? (spotlightId == _localTileId ? _tileOrder.first : _localTileId)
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
                          // Cycle floating tile size smoothly on tap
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

              return Stack(
                children: [
                  // Main spotlight view
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                      child: buildById(spotlightId, compact: false),
                    ),
                  ),

                  if (!hasRemote)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 18,
                      child: Center(
                        child: GlassSurface(
                          borderRadius: BorderRadius.circular(14),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: const Text(
                            'Waiting for peer to join the call…',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Extra remote participants strip (tap to swap into spotlight)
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

                  // Freely draggable floating tile (drag anywhere, tap resize, double-tap swap)
                  if (floatingId != null)
                    Positioned(
                      left: clampedX,
                      top: clampedY,
                      width: pipSize.width,
                      height: pipSize.height,
                      child: GestureDetector(
                        onPanUpdate: (details) {
                          setState(() {
                            _pipOffset = Offset(
                              (clampedX + details.delta.dx).clamp(10.0, maxX),
                              (clampedY + details.delta.dy).clamp(10.0, maxY),
                            );
                          });
                        },
                        child: buildById(floatingId, compact: true),
                      ),
                    ),
                ],
              );
            },
          ),
        ),

        // Floating Glassy Call Controls Dock
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(24),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                    onPressed: () => c.toggleCam().then((_) => _syncStreams()),
                    icon: Icon(activeLocalVideo
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded),
                    tooltip: activeLocalVideo ? 'Turn camera off' : 'Turn camera on',
                  ),
                  IconButton.filledTonal(
                    onPressed: c.webrtc.switchCamera,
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
                    onPressed: () =>
                        c.toggleScreenShare().then((_) => _syncStreams()),
                    icon: Icon(
                      c.webrtc.isScreenSharing
                          ? Icons.stop_screen_share_rounded
                          : Icons.screen_share_rounded,
                    ),
                    tooltip: c.webrtc.isScreenSharing
                        ? 'Stop sharing'
                        : 'Share screen',
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: AppTheme.danger,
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
      ],
    );
  }
}
