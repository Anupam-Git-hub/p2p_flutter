import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../../services/crypto_service.dart';
import '../tabs/call_tab.dart';
import '../tabs/chat_tab.dart';
import '../tabs/file_share_tab.dart';
import '../tabs/game_tab.dart';
import '../tabs/map_tab.dart';
import '../widgets/qr_pair_sheet.dart';

class RoomShellScreen extends StatelessWidget {
  final AppController controller;
  const RoomShellScreen({super.key, required this.controller});

  void _copyRoomLink() {
    final m = controller.signalingMode.id;
    final r = Uri.encodeComponent(controller.roomName);
    final k = controller.passphrase.trim();
    final hash = k.isNotEmpty && controller.signalingMode.requiresCrypto
        ? 'm=$m&room=$r&k=${Uri.encodeComponent(k)}'
        : 'm=$m&room=$r';
    Clipboard.setData(ClipboardData(text: '#$hash'));
    controller.showToast('Copied room link parameters (#$hash)');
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
                  onPressed: _copyRoomLink,
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy Invite'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Mode: ${controller.signalingMode.title}'),
            Text(
                'Status: ${controller.signaling.statusDetail ?? controller.signaling.status}'),
            Text('Room: ${CryptoService.sanitizeRoomName(controller.roomName)}'),
            Text('Your Peer ID: ${controller.myPeerId}'),
            const Divider(height: 22),
            Text('Connected Peers (${controller.peers.length})',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (controller.peers.isEmpty) const Text('No peers yet.'),
            ...controller.peers.values.map((p) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(p.name),
                  subtitle: Text('${p.via.join(' · ')} · ${p.connectionState}'),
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
              '${c.signalingMode.badge} · ${c.peers.length} peer(s)',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _copyRoomLink,
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Copy Room Invite',
          ),
          IconButton(
            onPressed: () => _openQrPairing(context),
            icon: const Icon(Icons.qr_code_2),
            tooltip: 'Manual QR Pair',
          ),
          IconButton(
            onPressed: () => _openInspector(context),
            icon: const Icon(Icons.info_outline),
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
