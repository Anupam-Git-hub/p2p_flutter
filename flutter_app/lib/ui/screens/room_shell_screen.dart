import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../tabs/call_tab.dart';
import '../tabs/chat_tab.dart';
import '../tabs/file_share_tab.dart';
import '../tabs/game_tab.dart';
import '../tabs/map_tab.dart';
import '../theme/app_theme.dart';
import '../widgets/appearance_sheet.dart';
import '../widgets/leave_room_dialog.dart';
import '../widgets/peers_and_connection_sheets.dart';
import '../widgets/qr_pair_sheet.dart';

enum _RoomMenuAction {
  connection,
  peers,
  qrPair,
  safetyCode,
  ephemeralMode,
  appearance,
  toggleTheme,
  leave,
}

class RoomShellScreen extends StatefulWidget {
  final AppController controller;
  const RoomShellScreen({super.key, required this.controller});

  @override
  State<RoomShellScreen> createState() => _RoomShellScreenState();
}

class _RoomShellScreenState extends State<RoomShellScreen>
    with WidgetsBindingObserver {
  final GlobalKey _callTabKey = GlobalKey();
  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bindPipCallback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        controller.signalingMode == SignalingMode.nearby) {
      unawaited(controller.refreshNearbyReadiness(restartIfReadyNow: true));
    }
  }

  @override
  void didUpdateWidget(covariant RoomShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.onEnterPipCloseOverlays = null;
      _bindPipCallback();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.controller.onEnterPipCloseOverlays != null) {
      widget.controller.onEnterPipCloseOverlays = null;
    }
    super.dispose();
  }

  void _bindPipCallback() {
    widget.controller.onEnterPipCloseOverlays = () {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    };
  }

  Future<void> _confirmLeave(BuildContext context) async {
    final c = controller;
    final confirmed = await showLeaveRoomConfirmDialog(
      context,
      roomName: c.signalingMode == SignalingMode.nearby
          ? 'Nearby Share & Room'
          : c.roomName,
      inCall: c.inCall,
      sharingLocation: c.sharingLocation,
      activeTransfers: c.activeTransferCount,
      ephemeralMode: c.ephemeralMode,
    );
    if (confirmed) {
      await c.leaveRoom();
    }
  }

  void _openShareSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ShareRoomSheet(controller: controller),
    );
  }

  void _openQrPairing(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => QrPairSheet(controller: controller),
    );
  }

  void _openPeersSheet(BuildContext context) {
    showConnectedPeersSheet(
      context,
      controller: controller,
      onOpenShare: () => _openShareSheet(context),
      onOpenQrPair: () => _openQrPairing(context),
    );
  }

  void _openConnectionSheet(BuildContext context) {
    showConnectionMethodsSheet(
      context,
      controller: controller,
      onOpenShare: () => _openShareSheet(context),
      onOpenQrPair: () => _openQrPairing(context),
    );
  }

  void _showSafetyCodeDialog(BuildContext context) {
    final c = controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: c,
        builder: (_, __) {
          final roomSas = c.roomSafetyCode();
          return AlertDialog(
            title: Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 20,
                  color: AppTheme.accentText(isDark),
                ),
                const SizedBox(width: 8),
                const Text('Safety Fingerprint'),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Compare this code with your peer over voice or face-to-face to confirm end-to-end encryption.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                      color: AppTheme.accent.withValues(alpha: 0.10),
                      border: Border.all(
                        color: AppTheme.accent.withValues(alpha: 0.30),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ROOM CODE',
                          style: AppTheme.monoStyle(
                            ctx,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.accentText(isDark),
                          ),
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          roomSas.digits,
                          style: AppTheme.monoStyle(
                            ctx,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        SelectableText(
                          roomSas.words,
                          style: AppTheme.monoStyle(
                            ctx,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.accentText(isDark),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (c.peers.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'PEER-TO-PEER CODES',
                      style: AppTheme.monoStyle(
                        ctx,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...c.peers.values.map((p) {
                      final peerSas = c.safetyCodeForPeer(p.id);
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          border: Border.all(color: Theme.of(ctx).dividerColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            SelectableText(
                              '${peerSas.digits} · ${peerSas.words}',
                              style: AppTheme.monoStyle(ctx, fontSize: 11.5),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: '${roomSas.digits} (${roomSas.words})'),
                  );
                  c.showToast('Copied room safety code.');
                },
                child: const Text('Copy code'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  String _shortConnectionLabel(AppController c) {
    switch (c.signalingMode) {
      case SignalingMode.cf:
        return 'Cloudflare';
      case SignalingMode.manual:
        return 'Manual QR';
      case SignalingMode.mqttEnc:
        return 'MQTT Enc ${c.signaling.connectedBrokerCount}/${c.signaling.totalBrokerCount}';
      case SignalingMode.mqtt:
        return 'MQTT ${c.signaling.connectedBrokerCount}/${c.signaling.totalBrokerCount}';
      case SignalingMode.nearby:
        return 'Nearby';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    if (c.isInPipMode) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: const Color(0xFF0A0C10),
          body: CallTab(key: _callTabKey, controller: c),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline =
        isDark ? Colors.white.withValues(alpha: 0.08) : AppTheme.borderLight;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    final pages = [
      FileShareTab(controller: c),
      ChatTab(controller: c),
      CallTab(key: _callTabKey, controller: c),
      MapTab(controller: c),
      GameTab(controller: c),
    ];

    final sigError = c.signaling.status == 'error';
    final sigConnected = c.signaling.status == 'connected';
    final statusDotColor = sigError
        ? AppTheme.danger
        : (sigConnected
            ? AppTheme.accent
            : (isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706)));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmLeave(context);
        }
      },
      child: AmbientBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(56),
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppTheme.bgDark.withValues(alpha: 0.86)
                        : AppTheme.bgLight.withValues(alpha: 0.90),
                    border: Border(
                      bottom: BorderSide(color: hairline, width: 1),
                    ),
                  ),
                  child: AppBar(
                    backgroundColor: Colors.transparent,
                    toolbarHeight: 56,
                    titleSpacing: 14,
                    title: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _openConnectionSheet(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  margin: const EdgeInsets.only(right: 7),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: statusDotColor,
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    c.signalingMode == SignalingMode.nearby
                                        ? 'Nearby Share'
                                        : c.roomName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.headingStyle(
                                      context,
                                      fontSize: 15.5,
                                      letterSpacing: -0.35,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: muted,
                                ),
                              ],
                            ),
                            Text(
                              sigError
                                  ? 'Relay error · Tap for details'
                                  : (c.ephemeralMode
                                      ? '${_shortConnectionLabel(c)} · Ephemeral'
                                      : _shortConnectionLabel(c)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: sigError
                                    ? AppTheme.danger
                                    : (c.ephemeralMode
                                        ? AppTheme.accentText(isDark)
                                        : muted),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    actions: [
                      if (c.inCall && c.activeTabIndex != 2)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _CallReturnPill(
                            startedAt: c.callStartedAt,
                            onTap: () => c.setTab(2),
                          ),
                        ),
                      // Compact Peers Trigger (40px+ tap area)
                      Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: Material(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          child: InkWell(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusControl),
                            onTap: () => _openPeersSheet(context),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 36),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusControl,
                                ),
                                border: Border.all(color: hairline),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: c.peers.isNotEmpty
                                          ? AppTheme.accent
                                          : muted,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.people_outline_rounded,
                                    size: 15.5,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${c.peers.length}',
                                    style: AppTheme.monoStyle(
                                      context,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => _openShareSheet(context),
                        constraints:
                            const BoxConstraints(minWidth: 44, minHeight: 44),
                        icon: const Icon(Icons.share_outlined, size: 19),
                        tooltip: 'Share Room Invite',
                      ),
                      PopupMenuButton<_RoomMenuAction>(
                        tooltip: 'Room menu',
                        icon: const Icon(Icons.more_horiz_rounded, size: 21),
                        constraints: const BoxConstraints(minWidth: 210),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusCard),
                          side: BorderSide(color: hairline),
                        ),
                        onSelected: (action) {
                          switch (action) {
                            case _RoomMenuAction.connection:
                              _openConnectionSheet(context);
                              break;
                            case _RoomMenuAction.peers:
                              _openPeersSheet(context);
                              break;
                            case _RoomMenuAction.qrPair:
                              _openQrPairing(context);
                              break;
                            case _RoomMenuAction.safetyCode:
                              _showSafetyCodeDialog(context);
                              break;
                            case _RoomMenuAction.ephemeralMode:
                              c.toggleEphemeralMode();
                              break;
                            case _RoomMenuAction.appearance:
                              showAppearanceSheet(context, c);
                              break;
                            case _RoomMenuAction.toggleTheme:
                              c.toggleTheme();
                              break;
                            case _RoomMenuAction.leave:
                              _confirmLeave(context);
                              break;
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: _RoomMenuAction.connection,
                            child: Row(
                              children: [
                                const Icon(Icons.hub_outlined, size: 18),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Connection (${_shortConnectionLabel(c)})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: _RoomMenuAction.peers,
                            child: Row(
                              children: [
                                const Icon(Icons.people_outline_rounded,
                                    size: 18),
                                const SizedBox(width: 10),
                                Text('Connected peers (${c.peers.length})'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: _RoomMenuAction.qrPair,
                            child: Row(
                              children: [
                                Icon(Icons.qr_code_2_rounded, size: 18),
                                SizedBox(width: 10),
                                Text('Manual QR pair'),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: _RoomMenuAction.safetyCode,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.verified_user_outlined,
                                  size: 18,
                                  color: AppTheme.accentText(isDark),
                                ),
                                const SizedBox(width: 10),
                                const Text('Safety fingerprint'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: _RoomMenuAction.ephemeralMode,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.auto_delete_outlined,
                                  size: 18,
                                  color: c.ephemeralMode
                                      ? AppTheme.accentText(isDark)
                                      : null,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    c.ephemeralMode
                                        ? 'Ephemeral mode: ON'
                                        : 'Ephemeral mode: OFF',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (c.ephemeralMode)
                                  Icon(
                                    Icons.check_rounded,
                                    size: 17,
                                    color: AppTheme.accentText(isDark),
                                  ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: _RoomMenuAction.appearance,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.palette_outlined,
                                  size: 18,
                                  color: AppTheme.accentText(isDark),
                                ),
                                const SizedBox(width: 10),
                                const Text('Accent & colors'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: _RoomMenuAction.toggleTheme,
                            child: Row(
                              children: [
                                Icon(
                                  c.darkMode
                                      ? Icons.light_mode_outlined
                                      : Icons.dark_mode_outlined,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Text(c.darkMode ? 'Light mode' : 'Dark mode'),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          const PopupMenuItem(
                            value: _RoomMenuAction.leave,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.logout_rounded,
                                  size: 18,
                                  color: AppTheme.danger,
                                ),
                                SizedBox(width: 10),
                                Text(
                                  'Leave room',
                                  style: TextStyle(
                                    color: AppTheme.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: Column(
            children: [
              if (sigError && c.signaling.statusDetail != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    onTap: () => _openConnectionSheet(context),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                        color: AppTheme.danger.withValues(alpha: 0.10),
                        border: Border.all(
                          color: AppTheme.danger.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: AppTheme.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.signaling.statusDetail!,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              size: 16, color: muted),
                        ],
                      ),
                    ),
                  ),
                ),
              if (c.incomingCall != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: GlassSurface(
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    tint: AppTheme.accent.withValues(alpha: 0.12),
                    borderColor: AppTheme.accent.withValues(alpha: 0.35),
                    child: Row(
                      children: [
                        Icon(Icons.ring_volume,
                            color: AppTheme.accent, size: 19),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Incoming ${c.incomingCall!.video ? 'Video' : 'Voice'} Call · ${c.incomingCall!.peerName}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: c.declineIncomingCall,
                          child: const Text('Decline'),
                        ),
                        FilledButton(
                          onPressed: c.acceptIncomingCall,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          child: const Text('Accept'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (c.incomingTttInvite != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: GlassSurface(
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    tint: AppTheme.info.withValues(alpha: 0.12),
                    borderColor: AppTheme.info.withValues(alpha: 0.35),
                    child: Row(
                      children: [
                        const Icon(Icons.sports_esports,
                            color: AppTheme.info, size: 19),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${c.incomingTttInvite!.peerName} · Tic-Tac-Toe (${c.incomingTttInvite!.variant.name})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: c.declineIncomingTttInvite,
                          child: const Text('Decline'),
                        ),
                        FilledButton(
                          onPressed: c.acceptIncomingTttInvite,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.info,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          child: const Text('Play'),
                        ),
                      ],
                    ),
                  ),
                ),
              for (final req in c.incomingNearbyPairs)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: GlassSurface(
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    tint: AppTheme.accent.withValues(alpha: 0.14),
                    borderColor: AppTheme.accent.withValues(alpha: 0.40),
                    child: Row(
                      children: [
                        Icon(
                          req.isLan
                              ? Icons.wifi_tethering_rounded
                              : Icons.bluetooth_connected_rounded,
                          color: AppTheme.accentText(isDark),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${req.peerName} wants to pair',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                [
                                  req.mediumLabel,
                                  if (req.authToken != null &&
                                      req.authToken!.isNotEmpty)
                                    'Code ${req.authToken}',
                                  if (req.roomTag.isNotEmpty &&
                                      req.roomTag != c.roomName)
                                    'Room: ${req.roomTag}',
                                ].join(' · '),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              c.declineNearbyPairRequest(req.requestId),
                          child: const Text('Decline'),
                        ),
                        FilledButton(
                          onPressed: () =>
                              c.acceptNearbyPairRequest(req.requestId),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                          ),
                          child: const Text('Accept'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (c.permissionSettingsPrompt != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: GlassSurface(
                    blur: 14,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
                    tint: AppTheme.danger.withValues(alpha: isDark ? 0.16 : 0.1),
                    borderColor: AppTheme.danger.withValues(alpha: 0.4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.settings_outlined,
                          size: 16,
                          color: AppTheme.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            c.permissionSettingsPrompt!,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: c.dismissPermissionSettingsPrompt,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 30),
                          ),
                          child: const Text('Dismiss'),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          onPressed: c.openDeviceAppSettings,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.danger,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: const Size(0, 30),
                          ),
                          child: const Text('Settings'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (c.toasts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: GlassSurface(
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    tint: AppTheme.accent.withValues(alpha: isDark ? 0.12 : 0.09),
                    borderColor: AppTheme.accent.withValues(alpha: 0.25),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_outline,
                            size: 15, color: AppTheme.accentText(isDark)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            c.toasts.last,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: RepaintBoundary(
                  child: AnimatedSwitcher(
                    duration: AppTheme.motionDuration(
                      context,
                      const Duration(milliseconds: 180),
                    ),
                    switchInCurve: AppTheme.snappyCurve,
                    switchOutCurve: AppTheme.snappyCurve,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.015),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: anim,
                            curve: AppTheme.snappyCurve,
                          ),
                        ),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey<int>(c.activeTabIndex),
                      child: pages[c.activeTabIndex],
                    ),
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? AppTheme.bgDark.withValues(alpha: 0.88)
                      : AppTheme.bgLight.withValues(alpha: 0.92),
                  border: Border(
                    top: BorderSide(color: hairline, width: 1),
                  ),
                ),
                child: NavigationBar(
                  backgroundColor: Colors.transparent,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  selectedIndex: c.activeTabIndex,
                  onDestinationSelected: c.setTab,
                  destinations: [
                    NavigationDestination(
                      icon: Badge.count(
                        count: c.pendingFileOfferCount,
                        isLabelVisible:
                            c.pendingFileOfferCount > 0 && c.activeTabIndex != 0,
                        child: const Icon(Icons.folder_shared_outlined,
                            size: 21),
                      ),
                      selectedIcon: Badge.count(
                        count: c.pendingFileOfferCount,
                        isLabelVisible:
                            c.pendingFileOfferCount > 0 && c.activeTabIndex != 0,
                        child: const Icon(Icons.folder_shared, size: 21),
                      ),
                      label: 'Files',
                    ),
                    NavigationDestination(
                      icon: Badge.count(
                        count: c.unreadChatCount,
                        isLabelVisible:
                            c.unreadChatCount > 0 && c.activeTabIndex != 1,
                        child:
                            const Icon(Icons.chat_bubble_outline, size: 20),
                      ),
                      selectedIcon: Badge.count(
                        count: c.unreadChatCount,
                        isLabelVisible:
                            c.unreadChatCount > 0 && c.activeTabIndex != 1,
                        child: const Icon(Icons.chat_bubble, size: 20),
                      ),
                      label: 'Chat',
                    ),
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: c.inCall && c.activeTabIndex != 2,
                        smallSize: 8,
                        backgroundColor: AppTheme.accent,
                        child: const Icon(Icons.videocam_outlined, size: 22),
                      ),
                      selectedIcon: const Icon(Icons.videocam, size: 22),
                      label: 'Call',
                    ),
                    NavigationDestination(
                      icon: Badge.count(
                        count: c.locationPins.length +
                            (c.meetupPin != null ? 1 : 0),
                        isLabelVisible: (c.locationPins.isNotEmpty ||
                                c.meetupPin != null) &&
                            c.activeTabIndex != 3,
                        backgroundColor: AppTheme.accent,
                        child: const Icon(Icons.map_outlined, size: 21),
                      ),
                      selectedIcon: const Icon(Icons.map, size: 21),
                      label: 'Map',
                    ),
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: c.activeTabIndex != 4 &&
                            (c.incomingTttInvite != null ||
                                (c.ttt.mode == TttMode.peer &&
                                    c.ttt.opponentId != null)),
                        smallSize: 8,
                        backgroundColor: c.incomingTttInvite != null
                            ? AppTheme.info
                            : AppTheme.accent,
                        child: const Icon(Icons.grid_3x3_outlined, size: 21),
                      ),
                      selectedIcon: const Icon(Icons.grid_3x3, size: 21),
                      label: 'Game',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareRoomSheet extends StatefulWidget {
  final AppController controller;
  const _ShareRoomSheet({required this.controller});

  @override
  State<_ShareRoomSheet> createState() => _ShareRoomSheetState();
}

class _ShareRoomSheetState extends State<_ShareRoomSheet> {
  late final TextEditingController _siteCtrl;

  @override
  void initState() {
    super.initState();
    _siteCtrl = TextEditingController(text: widget.controller.webSiteBaseUrl);
  }

  @override
  void dispose() {
    _siteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final previewLink = c.buildWebsiteOrHashInvite();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            Text(
              'Share room link',
              style: AppTheme.headingStyle(context, fontSize: 17.5),
            ),
            const SizedBox(height: 5),
            Text(
              'Send one clickable HTTPS link—friends can open it in the browser or right inside the Android app.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: SelectableText(
                previewLink,
                style: AppTheme.monoStyle(context, fontSize: 11.5),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _siteCtrl,
              decoration: InputDecoration(
                labelText: 'Invite site URL',
                hintText: AppController.defaultWebSiteBaseUrl,
                suffixIcon: IconButton(
                  icon: const Icon(Icons.save_outlined, size: 19),
                  tooltip: 'Save website URL',
                  onPressed: () {
                    c.setWebSiteBaseUrl(_siteCtrl.text);
                    setState(() {});
                    c.showToast('Invite URL updated.');
                  },
                ),
              ),
              onSubmitted: (v) {
                c.setWebSiteBaseUrl(v);
                setState(() {});
              },
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                c.setWebSiteBaseUrl(_siteCtrl.text);
                final link = c.buildWebsiteOrHashInvite();
                Navigator.pop(context);
                Share.share(
                  'Join my P2P Room:\n$link',
                  subject: 'Join P2P Room: ${c.roomName}',
                );
              },
              icon: const Icon(Icons.share, size: 18),
              label: const Text('Share Invite Link'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      c.setWebSiteBaseUrl(_siteCtrl.text);
                      final link = c.buildWebsiteOrHashInvite();
                      Clipboard.setData(ClipboardData(text: link));
                      Navigator.pop(context);
                      c.showToast('Copied invite link.');
                    },
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: const Text('Copy Link'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final link = c.buildAppDeepLink();
                      Clipboard.setData(ClipboardData(text: link));
                      Navigator.pop(context);
                      c.showToast('Copied app-only link.');
                    },
                    icon: const Icon(Icons.android, size: 17),
                    label: const Text('App-Only'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CallReturnPill extends StatefulWidget {
  final DateTime? startedAt;
  final VoidCallback onTap;

  const _CallReturnPill({
    required this.startedAt,
    required this.onTap,
  });

  @override
  State<_CallReturnPill> createState() => _CallReturnPillState();
}

class _CallReturnPillState extends State<_CallReturnPill> {
  Timer? _timer;
  Duration _elapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _CallReturnPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt) _sync();
  }

  void _sync() {
    _timer?.cancel();
    final s = widget.startedAt;
    _elapsed = s == null ? Duration.zero : DateTime.now().difference(s);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final start = widget.startedAt;
      setState(() {
        _elapsed =
            start == null ? Duration.zero : DateTime.now().difference(start);
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mins = _elapsed.inMinutes.toString().padLeft(2, '0');
    final secs = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return Material(
      color: const Color(0xFF059669),
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        onTap: widget.onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Return · $mins:$secs',
                style: AppTheme.monoStyle(
                  context,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
