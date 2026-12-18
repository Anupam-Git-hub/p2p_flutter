import 'package:flutter/material.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';

class LobbyScreen extends StatefulWidget {
  final AppController controller;
  const LobbyScreen({super.key, required this.controller});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _roomCtrl;
  final TextEditingController _passCtrl = TextEditingController();
  late SignalingMode _selectedMode;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.controller.displayName);
    _roomCtrl = TextEditingController(text: widget.controller.roomName);
    _selectedMode = widget.controller.signalingMode;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _roomCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _enter({required int initialTab}) async {
    await widget.controller.joinRoom(
      name: _nameCtrl.text,
      room: _roomCtrl.text,
      mode: _selectedMode,
      secret: _passCtrl.text,
      initialTab: initialTab,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.hub, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'P2P Room',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  onPressed: c.toggleTheme,
                  icon: Icon(c.darkMode ? Icons.light_mode : Icons.dark_mode),
                  tooltip: 'Toggle theme',
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Direct Chat, Calls & Fast File Share',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Connect over Internet (Cloudflare / MQTT) OR completely offline via Bluetooth, Wi-Fi Direct, and Hotspot.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).textTheme.bodySmall?.color,
                  ),
            ),
            const SizedBox(height: 18),

            // Quick Priority Launchers
            Row(
              children: [
                Expanded(
                  child: _QuickLaunchCard(
                    icon: Icons.upload_file_rounded,
                    title: 'Internet File Share',
                    subtitle: 'Encrypted WebRTC stream',
                    color: const Color(0xFF10B981),
                    onTap: () {
                      setState(() => _selectedMode = SignalingMode.cf);
                      _enter(initialTab: 0);
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _QuickLaunchCard(
                    icon: Icons.bluetooth_searching_rounded,
                    title: 'Nearby Share',
                    subtitle: 'BT · Wi-Fi · Hotspot',
                    color: const Color(0xFF3B82F6),
                    onTap: () {
                      setState(() => _selectedMode = SignalingMode.nearby);
                      _enter(initialTab: 0);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Your Display Name',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_selectedMode.usesRoom) ...[
                      TextField(
                        controller: _roomCtrl,
                        decoration: InputDecoration(
                          labelText: _selectedMode == SignalingMode.nearby
                              ? 'Nearby Group Tag (Optional)'
                              : 'Room Name',
                          prefixIcon: const Icon(Icons.meeting_room_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (_selectedMode.requiresCrypto) ...[
                      TextField(
                        controller: _passCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Room Passphrase (Optional extra lock)',
                          hintText: 'Leave blank for default PBKDF2 room key',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    const Text(
                      'Choose Connection Mode (5 Options)',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    ...SignalingMode.values.map((m) {
                      final selected = m == _selectedMode;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _selectedMode = m),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                width: selected ? 1.6 : 1,
                                color: selected
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).dividerColor,
                              ),
                              color: selected
                                  ? Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.08)
                                  : null,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  selected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  color: selected
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              m.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                                  .withValues(alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              m.badge,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        m.subtitle,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: c.connecting ? null : () => _enter(initialTab: 0),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: c.connecting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.login_rounded),
                      label: Text(
                        c.connecting
                            ? 'Connecting...'
                            : 'Open Room (Files · Chat · Calls)',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickLaunchCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _QuickLaunchCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.35)),
          color: color.withValues(alpha: 0.09),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 8),
            Text(title,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 2),
            Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
