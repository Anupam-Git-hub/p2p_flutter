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
import '../widgets/qr_pair_sheet.dart';

class RoomShellScreen extends StatelessWidget {
  final AppController controller;
  const RoomShellScreen({super.key, required this.controller});

  void _openShareSheet(BuildContext context) {
    final siteCtrl = TextEditingController(text: controller.webSiteBaseUrl);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Share Room (Web + App)',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Share an app deep link (opens P2P Room app directly) or your website room link.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: siteCtrl,
              decoration: InputDecoration(
                labelText: 'Website URL (optional)',
                hintText: 'https://your-site.example/p2p-room.html',
                suffixIcon: IconButton(
                  icon: const Icon(Icons.save_outlined),
                  tooltip: 'Save website URL',
                  onPressed: () {
                    controller.setWebSiteBaseUrl(siteCtrl.text);
                    controller.showToast('Website URL saved for invite links.');
                  },
                ),
              ),
              onSubmitted: controller.setWebSiteBaseUrl,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () {
                controller.setWebSiteBaseUrl(siteCtrl.text);
                final appUrl = controller.buildAppDeepLink();
                final webUrl = controller.buildWebsiteOrHashInvite();
                final msg = controller.webSiteBaseUrl.isNotEmpty
                    ? 'Join my P2P Room:\nApp: $appUrl\nWeb: $webUrl'
                    : 'Join my P2P Room:\nApp link: $appUrl\nWeb hash: $webUrl';
                Navigator.pop(ctx);
                Share.share(msg, subject: 'Join P2P Room: ${controller.roomName}');
              },
              icon: const Icon(Icons.share),
              label: const Text('Share Invite (Web + App Link)'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final link = controller.buildAppDeepLink();
                      Clipboard.setData(ClipboardData(text: link));
                      Navigator.pop(ctx);
                      controller.showToast('Copied app link ($link)');
                    },
                    icon: const Icon(Icons.android, size: 17),
                    label: const Text('Copy App Link'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      controller.setWebSiteBaseUrl(siteCtrl.text);
                      final link = controller.buildWebsiteOrHashInvite();
                      Clipboard.setData(ClipboardData(text: link));
                      Navigator.pop(ctx);
                      controller.showToast('Copied web invite ($link)');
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

  void _openInspector(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          shrinkWrap: true,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Connection Inspector',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _openShareSheet(context);
                  },
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Invite'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Mode: ${controller.signalingMode.title}'),
            Text(
                'Status: ${controller.signaling.statusDetail ?? controller.signaling.status}'),
            if (controller.signalingMode == SignalingMode.cf)
              Text(
                'Cloudflare App Key: ${SignalingService.hasBundledAppKey ? 'Bundled (X-App-Key sent)' : 'Not bundled in APK (missing CF_APP_KEY secret)'}',
                style: TextStyle(
                  color: SignalingService.hasBundledAppKey
                      ? const Color(0xFF10B981)
                      : Colors.amber,
                  fontWeight: FontWeight.w600,
                ),
              ),
            Text('Room: ${CryptoService.sanitizeRoomName(controller.roomName)}'),
            if (controller.signaling.roomHashPrefix != null)
              Text('Room Hash: ${controller.signaling.roomHashPrefix}'),
            Text('Your Peer ID: ${controller.myPeerId}'),
            const Divider(height: 22),
            Text('Connected Peers (${controller.peers.length})',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (controller.peers.isEmpty) const Text('No peers yet.'),
            ...controller.peers.values.map((p) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name),
                  subtitle: Text(
                    '${p.via.join(' · ')} · ${p.connectionState}'
                    '${p.latencyMs > 0 ? ' · Direct ${p.latencyMs} ms' : ''}',
                  ),
                  trailing: Icon(
                    p.isConnected ? Icons.check_circle : Icons.sync,
                    color: p.isConnected ? Colors.green : Colors.amber,
                  ),
                )),
          ],
        ),
      ),
    );
  }

  void _openQrPairing(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => QrPairSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pages = [
      FileShareTab(controller: c),
      ChatTab(controller: c),
      CallTab(controller: c),
      MapTab(controller: c),
      GameTab(controller: c),
    ];

    final sigError = c.signaling.status == 'error';

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              c.signalingMode == SignalingMode.nearby
                  ? 'Nearby Share & Room'
                  : c.roomName,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            Text(
              sigError
                  ? 'Relay error · Tap (i) for details'
                  : '${c.signalingMode.badge} · ${c.peers.length} peer(s)',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: sigError ? Colors.redAccent : null,
                  ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => _openShareSheet(context),
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Share Room Invite',
          ),
          IconButton(
            onPressed: () => _openQrPairing(context),
            icon: const Icon(Icons.qr_code_2),
            tooltip: 'Manual QR Pair',
          ),
          IconButton(
            onPressed: () => _openInspector(context),
            icon: Icon(
              Icons.info_outline,
              color: sigError ? Colors.redAccent : null,
            ),
            tooltip: 'Connection Inspector',
          ),
          IconButton(
            onPressed: c.toggleTheme,
            icon: Icon(c.darkMode ? Icons.light_mode : Icons.dark_mode),
          ),
          IconButton(
            onPressed: c.leaveRoom,
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Leave Room',
          ),
        ],
      ),
      body: Column(
        children: [
          if (sigError && c.signaling.statusDetail != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: Colors.red.withValues(alpha: 0.14),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 18, color: Colors.redAccent),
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

          if (c.incomingCall != null)
            MaterialBanner(
              content: Text(
                'Incoming ${c.incomingCall!.video ? 'Video' : 'Voice'} Call from ${c.incomingCall!.peerName}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              leading: const Icon(Icons.ring_volume, color: Color(0xFF10B981)),
              actions: [
                TextButton(
                  onPressed: c.declineIncomingCall,
                  child: const Text('Decline'),
                ),
                FilledButton(
                  onPressed: c.acceptIncomingCall,
                  child: const Text('Accept'),
                ),
              ],
            ),

          if (c.incomingTttInvite != null)
            MaterialBanner(
              content: Text(
                '${c.incomingTttInvite!.peerName} challenged you to Tic-Tac-Toe (${c.incomingTttInvite!.variant.name})',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              leading:
                  const Icon(Icons.sports_esports, color: Color(0xFF3B82F6)),
              actions: [
                TextButton(
                  onPressed: c.declineIncomingTttInvite,
                  child: const Text('Decline'),
                ),
                FilledButton(
                  onPressed: c.acceptIncomingTttInvite,
                  child: const Text('Play'),
                ),
              ],
            ),

          if (c.toasts.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              color: Theme.of(context)
                  .colorScheme
                  .secondary
                  .withValues(alpha: 0.14),
              child: Text(
                c.toasts.last,
                style:
                    const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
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
      bottomNavigationBar: NavigationBar(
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
    );
  }
}
