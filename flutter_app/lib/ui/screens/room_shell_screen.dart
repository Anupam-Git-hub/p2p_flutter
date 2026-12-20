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
                                style: AppTheme.headingStyle(
                                  context,
                                  fontSize: 15.5,
                                  letterSpacing: -0.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          sigError
                              ? 'Relay error · Tap Connection for details'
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
                        onPressed: () => showAppearanceSheet(context, c),
                        icon: Icon(
                          Icons.palette_outlined,
                          size: 20,
                          color: AppTheme.accentText(isDark),
                        ),
                        tooltip: 'Theme & colors',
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
              // Dedicated quick-access buttons for Connected Peers & Connection Methods
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                child: Row(
                  children: [
                    Expanded(
                      child: _HeaderQuickButton(
                        icon: Icons.people_outline_rounded,
                        label: 'Peers (${c.peers.length})',
                        dotColor: c.peers.isNotEmpty
                            ? AppTheme.accent
                            : (isDark
                                ? const Color(0xFF71717A)
                                : const Color(0xFFA1A1AA)),
                        onTap: () => _openPeersSheet(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _HeaderQuickButton(
                        icon: Icons.hub_outlined,
                        label: _shortConnectionLabel(c),
                        dotColor: sigError
                            ? AppTheme.danger
                            : (sigConnected
                                ? AppTheme.accent
                                : (isDark
                                    ? const Color(0xFFFBBF24)
                                    : const Color(0xFFB45309))),
                        borderColor: sigError
                            ? AppTheme.danger.withValues(alpha: 0.45)
                            : null,
                        onTap: () => _openConnectionSheet(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (sigError && c.signaling.statusDetail != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: GlassSurface(
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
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
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    tint: AppTheme.accent.withValues(alpha: 0.14),
                    borderColor: AppTheme.accent.withValues(alpha: 0.35),
                    child: Row(
                      children: [
                        Icon(Icons.ring_volume,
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
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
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
                    blur: 12,
                    borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    tint: AppTheme.accent.withValues(alpha: isDark ? 0.14 : 0.10),
                    borderColor: AppTheme.accent.withValues(alpha: 0.25),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_outline,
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
                    duration: AppTheme.motionDuration(
                      context,
                      const Duration(milliseconds: 190),
                    ),
                    switchInCurve: AppTheme.snappyCurve,
                    switchOutCurve: AppTheme.snappyCurve,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.02),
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

class _HeaderQuickButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color dotColor;
  final Color? borderColor;
  final VoidCallback onTap;

  const _HeaderQuickButton({
    required this.icon,
    required this.label,
    required this.dotColor,
    this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark
        ? AppTheme.cardDark.withValues(alpha: 0.72)
        : Colors.white.withValues(alpha: 0.86);
    final stroke = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.black.withValues(alpha: 0.08));

    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: stroke),
          ),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Icon(icon, size: 15.5),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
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
              'Share Room Link (Web + App)',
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
