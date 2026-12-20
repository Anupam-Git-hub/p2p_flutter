import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../../services/crypto_service.dart';
import '../theme/app_theme.dart';
import '../widgets/appearance_sheet.dart';

class LobbyScreen extends StatefulWidget {
  final AppController controller;
  const LobbyScreen({super.key, required this.controller});

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  late final TextEditingController _roomCtrl;
  final TextEditingController _passCtrl = TextEditingController();

  late SignalingMode _selectedMode;
  late VideoQualityPreset _selectedQuality;
  int _exampleIdx = 0;
  bool _nameError = false;
  bool _obscurePass = true;
  bool _showMore = false;
  Timer? _exampleTimer;

  static const List<SignalingMode> _rankedModes = [
    SignalingMode.cf,
    SignalingMode.manual,
    SignalingMode.mqttEnc,
    SignalingMode.mqtt,
    SignalingMode.nearby,
  ];

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _roomCtrl = TextEditingController(text: c.roomName);
    _passCtrl.text = c.passphrase;
    _selectedMode = c.signalingMode;
    _selectedQuality = c.videoQuality;
    c.addListener(_syncFromController);

    _exampleTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && _nameCtrl.text.isEmpty) {
        setState(() {
          _exampleIdx =
              (_exampleIdx + 1) % CryptoService.exampleDisplayNames.length;
        });
      }
    });
  }

  void _syncFromController() {
    if (!mounted) return;
    final c = widget.controller;
    if (!c.invitePrefilledFromLink) return;
    final modeChanged = _selectedMode != c.signalingMode;
    final roomChanged = c.roomName.isNotEmpty && _roomCtrl.text != c.roomName;
    final passChanged = _passCtrl.text != c.passphrase;
    if (!modeChanged && !roomChanged && !passChanged) return;
    setState(() {
      _selectedMode = c.signalingMode;
      if (roomChanged) _roomCtrl.text = c.roomName;
      if (passChanged) _passCtrl.text = c.passphrase;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromController);
    _exampleTimer?.cancel();
    _nameCtrl.dispose();
    _roomCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _enter({int initialTab = 1}) async {
    FocusScope.of(context).unfocus();
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = true);
      return;
    }
    setState(() => _nameError = false);
    widget.controller.videoQuality = _selectedQuality;

    await widget.controller.joinRoom(
      name: name,
      room: _roomCtrl.text,
      mode: _selectedMode,
      secret: _passCtrl.text,
      initialTab: initialTab,
    );
  }

  Future<void> _pasteInviteLink() async {
    final clip = await Clipboard.getData('text/plain');
    final raw = (clip?.text ?? '').trim();
    if (raw.isEmpty) {
      widget.controller.showToast('Clipboard is empty.');
      return;
    }
    widget.controller.applyInviteLink(raw);
    _syncFromController();
  }

  void _generateRoom() {
    setState(() {
      _roomCtrl.text = CryptoService.generateRandomRoom();
      if (_selectedMode.requiresCrypto) {
        _passCtrl.text = CryptoService.generateRandomPassphrase();
      }
    });
  }

  String _shortModeLabel(SignalingMode m) => switch (m) {
        SignalingMode.cf => 'Cloudflare Relay',
        SignalingMode.manual => 'Manual QR / Code',
        SignalingMode.mqttEnc => 'Encrypted MQTT',
        SignalingMode.mqtt => 'Open MQTT (Legacy)',
        SignalingMode.nearby => 'Offline Nearby',
      };

  Color _toneColor(SignalingMode m) => switch (m) {
        SignalingMode.cf => AppTheme.accent,
        SignalingMode.manual => AppTheme.info,
        SignalingMode.mqttEnc => const Color(0xFF71717A),
        SignalingMode.mqtt => const Color(0xFFF59E0B),
        SignalingMode.nearby => const Color(0xFF06B6D4),
      };

  void _openModeSelector() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              const Text(
                'Connection method',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Ranked best to fallback · IPv4 & IPv6 direct P2P',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              ..._rankedModes.map((m) {
                final selected = m == _selectedMode;
                final tone = _toneColor(m);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() {
                        _selectedMode = m;
                        widget.controller.signalingMode = m;
                      });
                      Navigator.pop(ctx);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          width: selected ? 1.5 : 1,
                          color: selected
                              ? tone
                              : Theme.of(ctx).dividerColor,
                        ),
                        color: selected
                            ? tone.withValues(alpha: 0.09)
                            : Colors.transparent,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: selected ? tone : null,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _shortModeLabel(m),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      m.badge,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: tone,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  m.subtitle,
                                  style: Theme.of(ctx).textTheme.bodySmall,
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
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isDark = c.darkMode;
    final prevName = c.savedDisplayName;
    final activeExample = CryptoService.exampleDisplayNames[_exampleIdx];
    final tone = _toneColor(_selectedMode);

    return AmbientBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Minimal header
                    Row(
                      children: [
                        _P2pLogoMark(isDark: isDark),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'P2P Room',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        GlassSurface(
                          borderRadius: BorderRadius.circular(12),
                          blur: 10,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                onPressed: () => showAppearanceSheet(context, c),
                                icon: Icon(
                                  Icons.palette_outlined,
                                  size: 19,
                                  color: AppTheme.accentText(isDark),
                                ),
                                tooltip: 'Theme & colors',
                              ),
                              IconButton(
                                onPressed: c.toggleTheme,
                                icon: Icon(
                                  isDark
                                      ? Icons.light_mode_outlined
                                      : Icons.dark_mode_outlined,
                                  size: 19,
                                ),
                                tooltip: isDark ? 'Light mode' : 'Dark mode',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 30),

                    // Clean, uncluttered hero
                    Text(
                      'Direct rooms,\nzero accounts.',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontSize: 32,
                            height: 1.08,
                            letterSpacing: -1.0,
                          ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Chat, HD calls, files, maps & games across Web and Android.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isDark
                                ? const Color(0xFFA1A1AA)
                                : const Color(0xFF52525B),
                          ),
                    ),
                    const SizedBox(height: 24),

                    // Focused glassy entry card
                    GlassSurface(
                      borderRadius: BorderRadius.circular(24),
                      blur: 16,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (c.invitePrefilledFromLink)
                            Container(
                              margin: const EdgeInsets.only(bottom: 14),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: AppTheme.accent.withValues(alpha: 0.12),
                                border: Border.all(
                                  color: AppTheme.accent.withValues(alpha: 0.30),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.link_rounded,
                                    size: 16,
                                    color: AppTheme.accentText(isDark),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Room loaded from invite link.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.accentText(isDark),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Display Name
                          const Text(
                            'Display name',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              TextField(
                                controller: _nameCtrl,
                                maxLength: 30,
                                textInputAction: TextInputAction.next,
                                onChanged: (_) {
                                  if (_nameError &&
                                      _nameCtrl.text.trim().isNotEmpty) {
                                    setState(() => _nameError = false);
                                  } else {
                                    setState(() {});
                                  }
                                },
                                decoration: InputDecoration(
                                  counterText: '',
                                  enabledBorder: _nameError
                                      ? OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: const BorderSide(
                                              color: AppTheme.danger),
                                        )
                                      : null,
                                  focusedBorder: _nameError
                                      ? OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: const BorderSide(
                                            color: AppTheme.danger,
                                            width: 1.4,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                              if (_nameCtrl.text.isEmpty)
                                IgnorePointer(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14),
                                    child: AnimatedSwitcher(
                                      duration:
                                          const Duration(milliseconds: 280),
                                      child: Text(
                                        activeExample,
                                        key: ValueKey<int>(_exampleIdx),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: isDark
                                              ? const Color(0xFF71717A)
                                              : const Color(0xFF9CA3AF),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (_nameError)
                            const Padding(
                              padding: EdgeInsets.only(top: 5, left: 2),
                              child: Text(
                                'Enter a name to join.',
                                style: TextStyle(
                                  color: AppTheme.danger,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          if (prevName.isNotEmpty && _nameCtrl.text.isEmpty)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () {
                                    _nameCtrl.text = prevName;
                                    setState(() => _nameError = false);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      'Continue as $prevName',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? const Color(0xFFD4D4D8)
                                            : const Color(0xFF3F3F46),
                                        decoration: TextDecoration.underline,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          const SizedBox(height: 16),

                          // Compact Connection Method row
                          const Text(
                            'Connection',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _openModeSelector,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppTheme.inputDark.withValues(alpha: 0.85)
                                    : Colors.white.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.09)
                                      : AppTheme.borderLight,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: tone,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _shortModeLabel(_selectedMode),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _selectedMode.badge.split('·').first.trim(),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tone,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.unfold_more_rounded,
                                      size: 18),
                                ],
                              ),
                            ),
                          ),

                          if (_selectedMode.usesRoom) ...[
                            const SizedBox(height: 16),
                            Text(
                              _selectedMode == SignalingMode.nearby
                                  ? 'Group tag'
                                  : 'Room code',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _roomCtrl,
                              style: AppTheme.monoStyle(
                                context,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                              decoration: InputDecoration(
                                hintText: CryptoService.defaultRoom,
                                suffixIcon: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      onPressed: _pasteInviteLink,
                                      icon: const Icon(
                                        Icons.content_paste_rounded,
                                        size: 18,
                                      ),
                                      tooltip: 'Paste invite link',
                                    ),
                                    IconButton(
                                      onPressed: _generateRoom,
                                      icon: const Icon(
                                        Icons.casino_outlined,
                                        size: 19,
                                      ),
                                      tooltip: 'Generate room',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],

                          if (_selectedMode.requiresCrypto) ...[
                            const SizedBox(height: 14),
                            const Text(
                              'Passphrase (optional)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _passCtrl,
                              obscureText: _obscurePass,
                              decoration: InputDecoration(
                                hintText: 'Extra room lock',
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _obscurePass = !_obscurePass,
                                  ),
                                  icon: Icon(
                                    _obscurePass
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 20),

                          FilledButton(
                            onPressed:
                                c.connecting ? null : () => _enter(initialTab: 1),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: c.connecting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text(
                                    'Enter room',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),

                          const SizedBox(height: 12),

                          // Quiet collapsible drawer for quality & quick actions
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () =>
                                setState(() => _showMore = !_showMore),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    _showMore
                                        ? 'Hide options'
                                        : 'More options · ${_selectedQuality.shortLabel}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(width: 4),
                                  AnimatedRotation(
                                    turns: _showMore ? 0.5 : 0,
                                    duration: const Duration(milliseconds: 180),
                                    child: const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 17,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          AnimatedCrossFade(
                            duration: const Duration(milliseconds: 220),
                            crossFadeState: _showMore
                                ? CrossFadeState.showSecond
                                : CrossFadeState.showFirst,
                            firstChild: const SizedBox.shrink(),
                            secondChild: Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Video quality',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children:
                                        VideoQualityPreset.values.map((q) {
                                      final selected = _selectedQuality == q;
                                      return Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.only(
                                            right:
                                                q == VideoQualityPreset.q720p
                                                    ? 0
                                                    : 6,
                                          ),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            onTap: () => setState(
                                              () => _selectedQuality = q,
                                            ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: 9,
                                              ),
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: selected
                                                      ? Theme.of(context)
                                                          .colorScheme
                                                          .primary
                                                      : Theme.of(context)
                                                          .dividerColor,
                                                  width: selected ? 1.4 : 1,
                                                ),
                                                color: selected
                                                    ? Theme.of(context)
                                                        .colorScheme
                                                        .primary
                                                        .withValues(alpha: 0.1)
                                                    : Colors.transparent,
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                q.shortLabel,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                  color: selected
                                                      ? Theme.of(context)
                                                          .colorScheme
                                                          .primary
                                                      : null,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: c.connecting
                                              ? null
                                              : () => _enter(initialTab: 0),
                                          icon: const Icon(
                                            Icons.upload_file_outlined,
                                            size: 16,
                                          ),
                                          label: const Text('File Share'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: c.connecting
                                              ? null
                                              : () {
                                                  setState(() => _selectedMode =
                                                      SignalingMode.nearby);
                                                  _enter(initialTab: 0);
                                                },
                                          icon: const Icon(
                                            Icons.bluetooth_searching_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('Offline Nearby'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Direct IPv4/IPv6 peer-to-peer · End-to-end encrypted signaling',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11.5,
                          ),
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

class _P2pLogoMark extends StatelessWidget {
  final bool isDark;
  const _P2pLogoMark({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFFF4F5F7) : const Color(0xFF09090B),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(
        Icons.hub_outlined,
        size: 17,
        color: isDark ? const Color(0xFF09090B) : Colors.white,
      ),
    );
  }
}
