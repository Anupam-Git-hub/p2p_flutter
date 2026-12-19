import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../../services/crypto_service.dart';
import '../../services/signaling_service.dart';
import '../tabs/call_tab.dart';
import '../tabs/chat_tab.dart';
import '../tabs/file_share_tab.dart';
import '../tabs/game_tab.dart';
import '../tabs/map_tab.dart';
import '../theme/app_theme.dart';
import '../widgets/leave_room_dialog.dart';
import '../widgets/qr_pair_sheet.dart';

class RoomShellScreen extends StatelessWidget {
  final AppController controller;
  const RoomShellScreen({super.key, required this.controller});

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

  void _openInspector(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: ListView(
            shrinkWrap: true,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).dividerColor,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Connection Inspector',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openShareSheet(context);
                    },
                    icon: const Icon(Icons.ios_share, size: 16),
                    label: const Text('Invite'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _InspectorRow(label: 'Mode', value: controller.signalingMode.title),
              _InspectorRow(
                label: 'Status',
                value:
                    controller.signaling.statusDetail ?? controller.signaling.status,
              ),
              if (controller.signalingMode == SignalingMode.cf)
                _InspectorRow(
                  label: 'App Key',
                  value: SignalingService.hasBundledAppKey
                      ? 'Bundled (X-App-Key sent)'
                      : 'Not bundled (missing CF_APP_KEY)',
                  valueColor: SignalingService.hasBundledAppKey
                      ? AppTheme.accent
                      : Colors.amber,
                ),
              _InspectorRow(
                label: 'Room',
                value: CryptoService.sanitizeRoomName(controller.roomName),
                mono: true,
              ),
              if (controller.signaling.roomHashPrefix != null)
                _InspectorRow(
                  label: 'Hash',
                  value: controller.signaling.roomHashPrefix!,
                  mono: true,
                ),
              _InspectorRow(
                label: 'Peer ID',
                value: controller.myPeerId,
                mono: true,
              ),
              const Divider(height: 24),
              Text(
                'Connected Peers (${controller.peers.length})',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              if (controller.peers.isEmpty)
                Text(
                  'No peers yet. Share the room link or wait on the same room name & key.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ...controller.peers.values.map(
                (p) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Theme.of(ctx).dividerColor),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${p.via.join(' · ')} · ${p.connectionState}'
                              '${p.ipFamily != null ? ' · ${p.ipFamily}' : ''}'
                              '${p.candidateType != null ? ' (${p.candidateType})' : ''}'
                              '${p.latencyMs > 0 ? ' · ${p.latencyMs} ms' : ''}',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        p.isConnected ? Icons.check_circle : Icons.sync,
                        size: 19,
                        color: p.isConnected ? AppTheme.accent : Colors.amber,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openQrPairing(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => QrPairSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pages = [
      FileShareTab(controller: c),
      ChatTab(controller: c),
      CallTab(controller: c),
      MapTab(controller: c),
      GameTab(controller: c),
    ];

    final sigError = c.signaling.status == 'error';
    final sigConnected = c.signaling.status == 'connected';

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
            preferredSize: const Size.fromHeight(60),
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppTheme.cardDark.withValues(alpha: 0.68)
                        : Colors.white.withValues(alpha: 0.72),
                    border: Border(
                      bottom: BorderSide(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06),
                      ),
                    ),
                  ),
                  child: AppBar(
                    backgroundColor: Colors.transparent,
                    titleSpacing: 14,
                    title: Column(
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
                                color: sigError
                                    ? Colors.redAccent
                                    : (sigConnected
                                        ? AppTheme.accent
                                        : Colors.amber),
                              ),
                            ),
                            Flexible(
                              child: Text(
                                c.signalingMode == SignalingMode.nearby
                                    ? 'Nearby Share'
                                    : c.roomName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          sigError
                              ? 'Relay error · Tap (i) for details'
                              : '${c.signalingMode.badge} · ${c.peers.length} peer${c.peers.length == 1 ? '' : 's'}',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                fontSize: 11.5,
                                color: sigError ? Colors.redAccent : null,
                              ),
                        ),
                      ],
                    ),
                    actions: [
                      IconButton(
                        onPressed: () => _openShareSheet(context),
                        icon: const Icon(Icons.share_outlined, size: 20),
                        tooltip: 'Share Room Invite',
                      ),
                      IconButton(
                        onPressed: () => _openQrPairing(context),
                        icon: const Icon(Icons.qr_code_2, size: 21),
                        tooltip: 'Manual QR Pair',
                      ),
                      IconButton(
                        onPressed: () => _openInspector(context),
                        icon: Icon(
                          Icons.info_outline,
                          size: 20,
                          color: sigError ? Colors.redAccent : null,
                        ),
                        tooltip: 'Connection Inspector',
                      ),
                      IconButton(
                        onPressed: c.toggleTheme,
                        icon: Icon(
                          c.darkMode
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 20,
                        ),
                        tooltip: 'Toggle Theme',
                      ),
                      IconButton(
                        onPressed: () => _confirmLeave(context),
                        icon: const Icon(
                          Icons.logout_rounded,
                          size: 20,
                          color: AppTheme.danger,
                        ),
                        tooltip: 'Leave Room',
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
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    tint: Colors.red.withValues(alpha: isDark ? 0.16 : 0.10),
                    borderColor: Colors.red.withValues(alpha: 0.30),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 17,
                          color: Colors.redAccent,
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
                      ],
                    ),
                  ),
                ),
              if (c.incomingCall != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    tint: AppTheme.accent.withValues(alpha: 0.14),
                    borderColor: AppTheme.accent.withValues(alpha: 0.35),
                    child: Row(
                      children: [
                        const Icon(Icons.ring_volume,
                            color: AppTheme.accent, size: 20),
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
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(16),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    tint: AppTheme.info.withValues(alpha: 0.14),
                    borderColor: AppTheme.info.withValues(alpha: 0.35),
                    child: Row(
                      children: [
                        const Icon(Icons.sports_esports,
                            color: AppTheme.info, size: 20),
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
              if (c.toasts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: GlassSurface(
                    borderRadius: BorderRadius.circular(12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    tint: AppTheme.accent.withValues(alpha: isDark ? 0.14 : 0.10),
                    borderColor: AppTheme.accent.withValues(alpha: 0.25),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outline,
                            size: 15, color: AppTheme.accent),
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
                    duration: const Duration(milliseconds: 180),
                    switchInCurve: Curves.easeOutCubic,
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
                      ? AppTheme.cardDark.withValues(alpha: 0.70)
                      : Colors.white.withValues(alpha: 0.76),
                  border: Border(
                    top: BorderSide(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                  ),
                ),
                child: NavigationBar(
                  backgroundColor: Colors.transparent,
                  selectedIndex: c.activeTabIndex,
                  onDestinationSelected: c.setTab,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.folder_shared_outlined),
                      selectedIcon: Icon(Icons.folder_shared),
                      label: 'Files',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.chat_bubble_outline),
                      selectedIcon: Icon(Icons.chat_bubble),
                      label: 'Chat',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.videocam_outlined),
                      selectedIcon: Icon(Icons.videocam),
                      label: 'Call',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.map_outlined),
                      selectedIcon: Icon(Icons.map),
                      label: 'Map',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.grid_3x3_outlined),
                      selectedIcon: Icon(Icons.grid_3x3),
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

class _InspectorRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool mono;

  const _InspectorRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 74,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? AppTheme.monoStyle(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: valueColor,
                    )
                  : TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: valueColor,
                    ),
            ),
          ),
        ],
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
            const Text(
              'Share Room (Web + App)',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Share an app deep link or your website room link so others join straight into this room.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _siteCtrl,
              decoration: InputDecoration(
                labelText: 'Website URL (optional)',
                hintText: 'https://anupam-git-hub.github.io/p2p_connect',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.save_outlined, size: 19),
                  tooltip: 'Save website URL',
                  onPressed: () {
                    c.setWebSiteBaseUrl(_siteCtrl.text);
                    c.showToast('Website URL saved for invite links.');
                  },
                ),
              ),
              onSubmitted: c.setWebSiteBaseUrl,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                c.setWebSiteBaseUrl(_siteCtrl.text);
                final appUrl = c.buildAppDeepLink();
                final webUrl = c.buildWebsiteOrHashInvite();
                final msg = c.webSiteBaseUrl.isNotEmpty
                    ? 'Join my P2P Room:\nApp: $appUrl\nWeb: $webUrl'
                    : 'Join my P2P Room:\nApp link: $appUrl\nWeb hash: $webUrl';
                Navigator.pop(context);
                Share.share(msg, subject: 'Join P2P Room: ${c.roomName}');
              },
              icon: const Icon(Icons.share, size: 18),
              label: const Text('Share Invite (Web + App)'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final link = c.buildAppDeepLink();
                      Clipboard.setData(ClipboardData(text: link));
                      Navigator.pop(context);
                      c.showToast('Copied app link.');
                    },
                    icon: const Icon(Icons.android, size: 17),
                    label: const Text('Copy App Link'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      c.setWebSiteBaseUrl(_siteCtrl.text);
                      final link = c.buildWebsiteOrHashInvite();
                      Clipboard.setData(ClipboardData(text: link));
                      Navigator.pop(context);
                      c.showToast('Copied web link.');
                    },
                    icon: const Icon(Icons.language, size: 17),
                    label: const Text('Copy Web Link'),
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
