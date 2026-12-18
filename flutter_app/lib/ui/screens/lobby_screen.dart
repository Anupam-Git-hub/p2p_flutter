import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../../services/crypto_service.dart';
import '../theme/app_theme.dart';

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
    if (c.invitePrefilledFromLink) {
      setState(() {
        _selectedMode = c.signalingMode;
        if (c.roomName.isNotEmpty && _roomCtrl.text != c.roomName) {
          _roomCtrl.text = c.roomName;
        }
        if (_passCtrl.text != c.passphrase) {
          _passCtrl.text = c.passphrase;
        }
      });
    }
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

  Color _toneColor(SignalingMode m) => switch (m) {
        SignalingMode.cf => AppTheme.accent,
        SignalingMode.manual => const Color(0xFF3B82F6),
        SignalingMode.mqttEnc => const Color(0xFF71717A),
        SignalingMode.mqtt => const Color(0xFFF59E0B),
        SignalingMode.nearby => const Color(0xFF06B6D4),
      };

  void _openModeSelector() {
    final isDark = widget.controller.darkMode;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppTheme.cardDark : AppTheme.cardLight,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Connection method',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    'Ranked best to fallback',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ..._rankedModes.map((m) {
                final selected = m == _selectedMode;
                final toneColor = _toneColor(m);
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
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          width: selected ? 1.5 : 1,
                          color: selected
                              ? toneColor
                              : Theme.of(ctx).dividerColor,
                        ),
                        color: selected
                            ? toneColor.withValues(alpha: 0.08)
                            : Colors.transparent,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            selected
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: selected ? toneColor : null,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      m.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13.5,
                                      ),
                                    ),
                                    Text(
                                      m.badge,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: toneColor,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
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

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            // Header bar matching HTML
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
                Container(
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.cardDark : AppTheme.cardLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark ? AppTheme.borderDark : AppTheme.borderLight,
                    ),
                  ),
                  child: IconButton(
                    onPressed: c.toggleTheme,
                    icon: Icon(
                      isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                      size: 19,
                    ),
                    tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Hero copy matching HTML
            const Text(
              'Direct rooms for video, chat, and live maps.',
              style: TextStyle(
                fontSize: 27,
                height: 1.12,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.7,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Step into a shared or private room with no account, or transfer offline nearby over Bluetooth, Wi-Fi Direct, and Hotspot.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B),
                    height: 1.45,
                  ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: AppTheme.accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Web & Android interoperable · Video, voice, files, map & games.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // Main "Enter a room" Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Enter a room',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _pasteInviteLink,
                          icon: const Icon(Icons.link, size: 16),
                          label: const Text('Paste link',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    Text(
                      'Choose a display name, connection method, and room.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (c.invitePrefilledFromLink)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: AppTheme.accent.withValues(alpha: 0.12),
                            border: Border.all(
                                color: AppTheme.accent.withValues(alpha: 0.35)),
                          ),
                          child: const Text(
                            'Prefilled from invite link. Enter your name to join.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.accent,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),

                    // Display name with animated HTML example placeholders
                    Row(
                      children: const [
                        Text(
                          'Display name ',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text('*', style: TextStyle(color: Colors.red)),
                      ],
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
                            if (_nameError && _nameCtrl.text.trim().isNotEmpty) {
                              setState(() => _nameError = false);
                            } else {
                              setState(() {});
                            }
                          },
                          decoration: InputDecoration(
                            counterText: '',
                            enabledBorder: _nameError
                                ? OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide:
                                        const BorderSide(color: Colors.red),
                                  )
                                : null,
                            focusedBorder: _nameError
                                ? OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                        color: Colors.red, width: 1.4),
                                  )
                                : null,
                          ),
                        ),
                        if (_nameCtrl.text.isEmpty)
                          IgnorePointer(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 280),
                                child: Text(
                                  activeExample,
                                  key: ValueKey<int>(_exampleIdx),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: isDark
                                        ? const Color(0xFFA1A1AA)
                                        : const Color(0xFF71717A),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (_nameError)
                      const Padding(
                        padding: EdgeInsets.only(top: 5, left: 4),
                        child: Text(
                          'Please enter a display name.',
                          style: TextStyle(color: Colors.red, fontSize: 12),
                        ),
                      ),
                    if (prevName.isNotEmpty && _nameCtrl.text.isEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            _nameCtrl.text = prevName;
                            setState(() => _nameError = false);
                          },
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.only(top: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: Text(
                            'Use previous: $prevName',
                            style: const TextStyle(
                              fontSize: 12.5,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),

                    // Ranked Connection Method Selector matching HTML dropdown
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Connection method',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Ranked best to fallback',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _openModeSelector,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.inputDark : AppTheme.inputLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.borderDark
                                : AppTheme.borderLight,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _selectedMode.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_selectedMode.badge} · ${_selectedMode.subtitle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.unfold_more_rounded, size: 20),
                          ],
                        ),
                      ),
                    ),

                    // HTML method detail card
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: tone.withValues(alpha: 0.06),
                        border: Border.all(color: tone.withValues(alpha: 0.25)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedMode.summary,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Works: ${_selectedMode.worksIn}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11.5),
                          ),
                          Text(
                            'May fail: ${_selectedMode.mayFailIn}',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 11.5),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _selectedMode.limitSummary,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tone,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'STUN only (no TURN): relays are used only to find peers; media is direct peer-to-peer.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 11),
                    ),

                    if (_selectedMode.usesRoom) ...[
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _selectedMode == SignalingMode.nearby
                                ? 'Nearby Group Tag'
                                : 'Room code',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _roomCtrl.text =
                                    CryptoService.generateRandomRoom();
                                if (_selectedMode.requiresCrypto) {
                                  _passCtrl.text =
                                      CryptoService.generateRandomPassphrase();
                                }
                              });
                            },
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              _selectedMode.requiresCrypto
                                  ? 'Generate room & key'
                                  : 'Generate',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _roomCtrl,
                        decoration: const InputDecoration(
                          hintText: CryptoService.defaultRoom,
                        ),
                      ),
                    ],

                    if (_selectedMode.requiresCrypto) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Passphrase (optional extra lock)',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _passCtrl,
                        obscureText: _obscurePass,
                        decoration: InputDecoration(
                          hintText: 'Leave empty unless room uses a key',
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscurePass = !_obscurePass),
                            icon: Icon(
                              _obscurePass
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                            ),
                          ),
                        ),
                      ),
                    ],

                    // HTML 4-button Quality selector
                    const SizedBox(height: 14),
                    const Text(
                      'Quality',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: VideoQualityPreset.values.map((q) {
                        final selected = _selectedQuality == q;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: q == VideoQualityPreset.q720p ? 0 : 6,
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () =>
                                  setState(() => _selectedQuality = q),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 8, horizontal: 4),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context).dividerColor,
                                    width: selected ? 1.5 : 1,
                                  ),
                                  color: selected
                                      ? Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.1)
                                      : Colors.transparent,
                                ),
                                child: Column(
                                  children: [
                                    Text(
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
                                    const SizedBox(height: 2),
                                    Text(
                                      q.bitrateLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(fontSize: 10),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),

                    FilledButton(
                      onPressed: c.connecting ? null : () => _enter(initialTab: 1),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: c.connecting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Enter room'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed:
                                c.connecting ? null : () => _enter(initialTab: 0),
                            icon: const Icon(Icons.upload_file, size: 17),
                            label: const Text('File Share'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: c.connecting
                                ? null
                                : () {
                                    setState(() =>
                                        _selectedMode = SignalingMode.nearby);
                                    _enter(initialTab: 0);
                                  },
                            icon:
                                const Icon(Icons.bluetooth_searching, size: 17),
                            label: const Text('BT / Wi-Fi Share'),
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
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(
        Icons.hub_outlined,
        size: 17,
        color: isDark ? const Color(0xFF09090B) : Colors.white,
      ),
    );
  }
}
