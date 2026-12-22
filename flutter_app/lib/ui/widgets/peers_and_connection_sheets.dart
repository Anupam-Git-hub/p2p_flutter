import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../../services/crypto_service.dart';
import '../../services/signaling_service.dart';
import '../theme/app_theme.dart';

/// Opens a live-updating bottom sheet displaying every connected peer,
/// the connection methods used, IPv4/IPv6 route type, latency, and quick actions.
void showConnectedPeersSheet(
  BuildContext context, {
  required AppController controller,
  required VoidCallback onOpenShare,
  required VoidCallback onOpenQrPair,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ConnectedPeersSheet(
      controller: controller,
      onOpenShare: onOpenShare,
      onOpenQrPair: onOpenQrPair,
    ),
  );
}

/// Opens a live-updating bottom sheet matching the web HTML Connection modal:
/// active method summary, live relay/broker health, room details, and all 5 ranked methods.
void showConnectionMethodsSheet(
  BuildContext context, {
  required AppController controller,
  required VoidCallback onOpenShare,
  required VoidCallback onOpenQrPair,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ConnectionMethodsSheet(
      controller: controller,
      onOpenShare: onOpenShare,
      onOpenQrPair: onOpenQrPair,
    ),
  );
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: Theme.of(context).dividerColor,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

class _ConnectedPeersSheet extends StatelessWidget {
  final AppController controller;
  final VoidCallback onOpenShare;
  final VoidCallback onOpenQrPair;

  const _ConnectedPeersSheet({
    required this.controller,
    required this.onOpenShare,
    required this.onOpenQrPair,
  });

  String _candidateLabel(String? candidateType) => switch (candidateType) {
        'host' => 'Direct LAN',
        'srflx' => 'STUN Direct',
        'prflx' => 'Peer Direct',
        'relay' => 'Relay',
        _ => candidateType ?? '',
      };

  Color _statusDotColor(PeerInfo p, bool isDark) {
    if (p.isConnected) return AppTheme.accent;
    if (p.connectionState == 'failed' || p.connectionState == 'disconnected') {
      return AppTheme.danger;
    }
    return isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.62,
      minChildSize: 0.40,
      maxChildSize: 0.90,
      expand: false,
      builder: (ctx, scrollCtrl) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return ListenableBuilder(
          listenable: controller,
          builder: (_, __) {
            final peers = controller.peers.values.toList()
              ..sort((a, b) {
                if (a.isConnected != b.isConnected) {
                  return a.isConnected ? -1 : 1;
                }
                return a.name.toLowerCase().compareTo(b.name.toLowerCase());
              });
            final connectedCount = peers.where((p) => p.isConnected).length;
            final isManual = controller.signalingMode == SignalingMode.manual;
            final isNearby = controller.signalingMode == SignalingMode.nearby;
            final mutedColor =
                isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

            return SafeArea(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
                children: [
                  const _SheetHandle(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Connected peers',
                          style: AppTheme.headingStyle(ctx, fontSize: 18),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          border: Border.all(
                            color: (connectedCount > 0
                                    ? AppTheme.accent
                                    : Theme.of(ctx).dividerColor)
                                .withValues(alpha: 0.45),
                          ),
                          color: (connectedCount > 0
                                  ? AppTheme.accent
                                  : Theme.of(ctx).colorScheme.onSurface)
                              .withValues(alpha: 0.10),
                        ),
                        child: Text(
                          '$connectedCount/${peers.length} linked',
                          style: AppTheme.monoStyle(
                            ctx,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: connectedCount > 0
                                ? AppTheme.accentText(isDark)
                                : mutedColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                        tooltip: 'Close',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Active mode: ${controller.signalingMode.title}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  Builder(
                    builder: (_) {
                      final roomSas = controller.roomSafetyCode();
                      return Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: Theme.of(ctx).cardTheme.color,
                          border:
                              Border.all(color: Theme.of(ctx).dividerColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            InkWell(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(16),
                              ),
                              onTap: () {
                                Clipboard.setData(
                                  ClipboardData(
                                    text:
                                        '${roomSas.digits} (${roomSas.words})',
                                  ),
                                );
                                controller.showToast('Copied safety code.');
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 12, 12, 12),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.verified_user_outlined,
                                      size: 19,
                                      color: AppTheme.accentText(isDark),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Room safety code (SAS)',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${roomSas.digits} · ${roomSas.words}',
                                            style: AppTheme.monoStyle(
                                              ctx,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color:
                                                  AppTheme.accentText(isDark),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.copy_rounded,
                                      size: 16,
                                      color: mutedColor,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Divider(
                              height: 1,
                              color: Theme.of(ctx).dividerColor,
                            ),
                            SwitchListTile.adaptive(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 2,
                              ),
                              secondary: Icon(
                                Icons.auto_delete_outlined,
                                size: 19,
                                color: controller.ephemeralMode
                                    ? AppTheme.accentText(isDark)
                                    : mutedColor,
                              ),
                              title: const Text(
                                'Ephemeral disappearing mode',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: const Text(
                                'Auto-clear chat, clipboard, pins & unsaved cache on leave',
                                style: TextStyle(fontSize: 11.5),
                              ),
                              value: controller.ephemeralMode,
                              onChanged: (_) =>
                                  controller.toggleEphemeralMode(),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  if (peers.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: Theme.of(ctx).colorScheme.surfaceContainerHighest
                            .withValues(alpha: isDark ? 0.55 : 0.65),
                        border: Border.all(color: Theme.of(ctx).dividerColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isNearby
                                ? 'No paired devices yet. Open Nearby Radar to search available phones, tap Pair, and accept on the other device.'
                                : (isManual
                                    ? 'No connected peers yet. Pair directly via QR or code to connect, or practice against the local bot.'
                                    : 'No connected peers in this room yet. Share the invite link to connect live, or practice against the local bot.'),
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                  fontSize: 12.8,
                                  color: Theme.of(ctx).colorScheme.onSurface,
                                ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  if (isNearby) {
                                    controller.setTab(0);
                                  } else if (isManual) {
                                    onOpenQrPair();
                                  } else {
                                    onOpenShare();
                                  }
                                },
                                icon: Icon(
                                  isNearby
                                      ? Icons.radar_rounded
                                      : (isManual
                                          ? Icons.qr_code_2_rounded
                                          : Icons.share_outlined),
                                  size: 16,
                                ),
                                label: Text(
                                  isNearby
                                      ? 'Open Nearby Radar'
                                      : (isManual ? 'Pair peer' : 'Share invite'),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  controller.configureTtt(mode: TttMode.bot);
                                  controller.setTab(4);
                                },
                                icon: const Icon(
                                  Icons.sports_esports_outlined,
                                  size: 16,
                                ),
                                label: const Text('Play vs Bot'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else
                    ...peers.map((p) {
                      final dot = _statusDotColor(p, isDark);
                      final routeParts = <String>[
                        if (p.ipFamily != null) p.ipFamily!,
                        if (p.candidateType != null)
                          _candidateLabel(p.candidateType),
                        if (p.latencyMs > 0) '${p.latencyMs} ms',
                        if (p.lanAddress != null && p.lanAddress!.isNotEmpty)
                          p.lanAddress!,
                      ];
                      final stateText = p.isConnected
                          ? 'Connected'
                          : (p.connectionState.isEmpty
                              ? 'Connecting'
                              : p.connectionState);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          color: Theme.of(ctx).cardTheme.color,
                          border: Border.all(
                            color: p.isConnected
                                ? AppTheme.accent.withValues(alpha: 0.35)
                                : Theme.of(ctx).dividerColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: AppTheme.peerColor(
                                          p.id,
                                          isDark: Theme.of(ctx).brightness ==
                                              Brightness.dark,
                                        ).withValues(alpha: 0.16),
                                        border: Border.all(
                                          color: AppTheme.peerColor(
                                            p.id,
                                            isDark: Theme.of(ctx).brightness ==
                                                Brightness.dark,
                                          ).withValues(alpha: 0.45),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        p.initials,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.peerColor(
                                            p.id,
                                            isDark: Theme.of(ctx).brightness ==
                                                Brightness.dark,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: -1,
                                      bottom: -1,
                                      child: Container(
                                        width: 11,
                                        height: 11,
                                        decoration: BoxDecoration(
                                          color: dot,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Theme.of(ctx)
                                                .colorScheme
                                                .surface,
                                            width: 1.8,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        routeParts.isEmpty
                                            ? stateText
                                            : '$stateText · ${routeParts.join(' · ')}',
                                        style:
                                            Theme.of(ctx).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                if (p.inCall)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.videocam_rounded,
                                      size: 17,
                                      color: AppTheme.accent,
                                    ),
                                  ),
                                if (p.micMuted)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.mic_off_rounded,
                                      size: 16,
                                      color: AppTheme.danger,
                                    ),
                                  ),
                                if (p.screenSharing)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 4),
                                    child: Icon(
                                      Icons.screen_share_rounded,
                                      size: 16,
                                      color: AppTheme.info,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 9),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (p.via.isNotEmpty)
                                  ...p.via.map(
                                    (v) => _MethodTag(
                                      label: v,
                                      color: AppTheme.accent,
                                    ),
                                  )
                                else
                                  _MethodTag(
                                    label: p.nearbyEndpointId != null
                                        ? 'Nearby'
                                        : 'Direct P2P',
                                    color: AppTheme.info,
                                  ),
                                if (p.ipFamily != null)
                                  _MethodTag(
                                    label: p.ipFamily!,
                                    color: AppTheme.info,
                                  ),
                                _MethodTag(
                                  label: p.transport ==
                                          PeerTransportType.webrtcInternet
                                      ? 'WebRTC'
                                      : 'Offline Nearby',
                                  color: mutedColor,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Builder(
                              builder: (_) {
                                final peerSas =
                                    controller.safetyCodeForPeer(p.id);
                                return InkWell(
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusControl,
                                  ),
                                  onTap: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text:
                                            '${p.name} SAS: ${peerSas.digits} · ${peerSas.words}',
                                      ),
                                    );
                                    controller.showToast(
                                      'Copied ${p.name} safety code.',
                                    );
                                  },
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusControl,
                                      ),
                                      color: AppTheme.accent
                                          .withValues(alpha: 0.08),
                                      border: Border.all(
                                        color: AppTheme.accent
                                            .withValues(alpha: 0.25),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.verified_user_outlined,
                                          size: 14,
                                          color: AppTheme.accentText(isDark),
                                        ),
                                        const SizedBox(width: 7),
                                        Expanded(
                                          child: Text(
                                            'SAS ${peerSas.digits} · ${peerSas.words}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTheme.monoStyle(
                                              ctx,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color:
                                                  AppTheme.accentText(isDark),
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          Icons.copy_rounded,
                                          size: 13,
                                          color: mutedColor,
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                    ),
                                    onPressed: () {
                                      controller.activeChatThread = p.id;
                                      Navigator.pop(ctx);
                                      controller.setTab(1);
                                    },
                                    icon: const Icon(
                                      Icons.chat_bubble_outline,
                                      size: 15,
                                    ),
                                    label: const Text('DM'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      controller.setTab(2);
                                      if (!controller.inCall) {
                                        controller.startCall(video: true);
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.videocam_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Call'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      controller.setTab(4);
                                      controller.challengePeerTtt(p.id);
                                    },
                                    icon: const Icon(
                                      Icons.sports_esports_outlined,
                                      size: 15,
                                    ),
                                    label: const Text('Game'),
                                  ),
                                ),
                              ],
                            ),
                            if (!p.isConnected) ...[
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                  ),
                                  onPressed: () {
                                    controller.webrtc
                                        .retryPeerConnection(p.id);
                                    controller.showToast(
                                      'Retrying WebRTC with ${p.name}…',
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 15,
                                  ),
                                  label: const Text('Retry WebRTC connection'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  if (peers.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              onOpenShare();
                            },
                            icon: const Icon(Icons.share_outlined, size: 17),
                            label: const Text('Invite more'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              onOpenQrPair();
                            },
                            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                            label: const Text('Manual QR'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ConnectionMethodsSheet extends StatelessWidget {
  final AppController controller;
  final VoidCallback onOpenShare;
  final VoidCallback onOpenQrPair;

  const _ConnectionMethodsSheet({
    required this.controller,
    required this.onOpenShare,
    required this.onOpenQrPair,
  });

  static const List<SignalingMode> _rankedModes = [
    SignalingMode.cf,
    SignalingMode.manual,
    SignalingMode.mqttEnc,
    SignalingMode.mqtt,
    SignalingMode.nearby,
  ];

  Color _dotColor(String state, bool isDark) {
    switch (state) {
      case 'connected':
        return AppTheme.accent;
      case 'error':
        return AppTheme.danger;
      case 'connecting':
        return isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
      default:
        return isDark ? const Color(0xFF71717A) : const Color(0xFFA1A1AA);
    }
  }

  String _statusLabel(String state) => switch (state) {
        'connected' => 'Connected',
        'error' => 'Blocked or offline',
        'connecting' => 'Connecting…',
        _ => 'Idle',
      };

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      expand: false,
      builder: (ctx, scrollCtrl) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final mutedColor =
            isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

        return ListenableBuilder(
          listenable: controller,
          builder: (_, __) {
            final mode = controller.signalingMode;
            final sig = controller.signaling;
            final isManual = mode == SignalingMode.manual;
            final isMqtt =
                mode == SignalingMode.mqttEnc || mode == SignalingMode.mqtt;
            final isNearby = mode == SignalingMode.nearby;
            final linkedCount =
                controller.peers.values.where((p) => p.isConnected).length;
            final hasPass = controller.passphrase.trim().isNotEmpty;

            return SafeArea(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                children: [
                  const _SheetHandle(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Connection',
                          style: AppTheme.headingStyle(ctx, fontSize: 18),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                        tooltip: 'Close',
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Signaling and STUN only help devices find each other. Chat, files, calls, and locations go direct P2P (no TURN server).',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),

                  // Active Method highlight box (matches web HTML pc() modal)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: Theme.of(ctx)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: isDark ? 0.55 : 0.72),
                      border: Border.all(
                        color: AppTheme.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Expanded(
                              child: Text(
                                mode.title,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              mode.badge,
                              style: AppTheme.monoStyle(
                                ctx,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${mode.subtitle}'
                          '${mode.requiresCrypto ? ' · ${hasPass ? 'Passphrase active' : 'Room-code key'}' : ''}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Active room / Pairing row
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isManual ? 'Pairing mode' : 'Active room',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isManual
                                  ? 'Manual direct pairing'
                                  : CryptoService.sanitizeRoomName(
                                      controller.roomName,
                                    ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.monoStyle(
                                ctx,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      if (isManual)
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            onOpenQrPair();
                          },
                          icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                          label: const Text('Pair peer'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: () {
                            final link = controller.buildWebsiteOrHashInvite();
                            Clipboard.setData(ClipboardData(text: link));
                            controller.showToast('Copied invite link.');
                          },
                          icon: const Icon(Icons.copy_rounded, size: 15),
                          label: const Text('Copy link'),
                        ),
                    ],
                  ),
                  const Divider(height: 26),

                  // Live Signaling Health (per mode)
                  Text(
                    'Live signaling status',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  if (mode == SignalingMode.cf) ...[
                    _StatusRow(
                      dotColor: _dotColor(sig.status, isDark),
                      title: 'Cloudflare WebSocket Relay',
                      subtitle: sig.cfHost,
                      trailing: _statusLabel(sig.status),
                      trailingColor: _dotColor(sig.status, isDark),
                    ),
                    _StatusRow(
                      dotColor: SignalingService.hasBundledAppKey
                          ? AppTheme.accent
                          : _dotColor('connecting', isDark),
                      title: 'Relay App Key',
                      subtitle: SignalingService.hasBundledAppKey
                          ? 'Bundled (X-App-Key sent)'
                          : 'Not bundled (missing CF_APP_KEY)',
                      trailing: SignalingService.hasBundledAppKey
                          ? 'Active'
                          : 'Missing',
                      trailingColor: SignalingService.hasBundledAppKey
                          ? AppTheme.accent
                          : _dotColor('connecting', isDark),
                    ),
                  ] else if (isMqtt) ...[
                    ...sig.brokerStatuses.map(
                      (b) => _StatusRow(
                        dotColor: _dotColor(b.status, isDark),
                        title: b.name,
                        subtitle: b.host,
                        trailing: _statusLabel(b.status),
                        trailingColor: _dotColor(b.status, isDark),
                      ),
                    ),
                  ] else if (isManual) ...[
                    _StatusRow(
                      dotColor:
                          linkedCount > 0 ? AppTheme.accent : mutedColor,
                      title: 'Manual Copy-Paste / QR',
                      subtitle: 'No signaling server contacted',
                      trailing: linkedCount > 0
                          ? '$linkedCount linked'
                          : 'Ready',
                      trailingColor:
                          linkedCount > 0 ? AppTheme.accent : mutedColor,
                    ),
                  ] else if (isNearby) ...[
                    _StatusRow(
                      dotColor: _dotColor(sig.status, isDark),
                      title: 'Offline Nearby (App only)',
                      subtitle:
                          'Bluetooth · Wi-Fi Direct · Hotspot · Same Wi-Fi LAN',
                      trailing:
                          '${sig.nearby.discovered.length} available · $linkedCount paired',
                      trailingColor: _dotColor(sig.status, isDark),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            controller.setTab(0);
                          },
                          icon: const Icon(Icons.radar_rounded, size: 15),
                          label: const Text('Open Nearby Radar'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => controller.rescanNearby(),
                          icon: const Icon(Icons.refresh_rounded, size: 15),
                          label: const Text('Rescan'),
                        ),
                      ],
                    ),
                  ],

                  if (sig.statusDetail != null &&
                      sig.statusDetail!.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 2),
                      child: Text(
                        sig.statusDetail!,
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: sig.status == 'error'
                                  ? AppTheme.danger
                                  : null,
                            ),
                      ),
                    ),

                  const Divider(height: 24),
                  _DetailLine(
                    label: 'Room',
                    value: CryptoService.sanitizeRoomName(controller.roomName),
                    mono: true,
                  ),
                  if (sig.roomHashPrefix != null)
                    _DetailLine(
                      label: 'Hash',
                      value: sig.roomHashPrefix!,
                      mono: true,
                    ),
                  _DetailLine(
                    label: 'Peer ID',
                    value: controller.myPeerId,
                    mono: true,
                  ),

                  const Divider(height: 24),
                  Text(
                    'All connection methods (ranked)',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 8),
                  ..._rankedModes.map((m) {
                    final active = m == mode;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                        color: active
                            ? AppTheme.accent.withValues(alpha: 0.08)
                            : Theme.of(ctx).cardTheme.color,
                        border: Border.all(
                          color: active
                              ? AppTheme.accent.withValues(alpha: 0.50)
                              : Theme.of(ctx).dividerColor,
                          width: active ? 1.3 : 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m.title,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (active)
                                _MethodTag(
                                  label: 'Active',
                                  color: AppTheme.accent,
                                )
                              else
                                Text(
                                  m.badge.split('·').first.trim(),
                                  style: AppTheme.monoStyle(
                                    ctx,
                                    fontSize: 11,
                                    color: mutedColor,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            m.summary,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Works in: ${m.worksIn}',
                            style: Theme.of(ctx)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11.2),
                          ),
                          Text(
                            'Limit: ${m.limitSummary}',
                            style: Theme.of(ctx)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11.2),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _StatusRow extends StatelessWidget {
  final Color dotColor;
  final String title;
  final String subtitle;
  final String trailing;
  final Color trailingColor;

  const _StatusRow({
    required this.dotColor,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.trailingColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.monoStyle(
                    context,
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            trailing,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: trailingColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;

  const _DetailLine({
    required this.label,
    required this.value,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 68,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? AppTheme.monoStyle(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    )
                  : const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MethodTag extends StatelessWidget {
  final String label;
  final Color color;
  const _MethodTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
