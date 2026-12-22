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

  static const List<({String step, String title, String note})> _statusSteps = [
    (
      step: '01',
      title: 'Pick a connection path',
      note: 'Use encrypted Internet relays or connect offline via QR, Bluetooth, and Wi-Fi Direct.',
    ),
    (
      step: '02',
      title: 'Set room code & passphrase',
      note: 'Your room code derives the room key; add an optional passphrase for extra AES lock.',
    ),
    (
      step: '03',
      title: 'Exchange files & calls directly',
      note: 'Media, messages, and multi-GB files stream straight between peers with zero accounts.',
    ),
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
    await widget.controller.setQuality(_selectedQuality);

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

  String _rankTag(SignalingMode m) => switch (m) {
        SignalingMode.cf => '#1',
        SignalingMode.manual => '#2',
        SignalingMode.mqttEnc => '#3',
        SignalingMode.mqtt => '#4',
        SignalingMode.nearby => '#5',
      };

  String _shortModeLabel(SignalingMode m) => switch (m) {
        SignalingMode.cf => 'Cloudflare Relay',
        SignalingMode.manual => 'Manual QR / Code',
        SignalingMode.mqttEnc => 'Encrypted MQTT',
        SignalingMode.mqtt => 'Open MQTT (Legacy)',
        SignalingMode.nearby => 'Offline Nearby',
      };

  String _shortBadge(SignalingMode m) =>
      m.badge.split('·').last.trim();

  String _plainModeSummary(SignalingMode m) => switch (m) {
        SignalingMode.cf =>
          'Encrypted Cloudflare relay discovers peers fast; all media and files flow direct P2P.',
        SignalingMode.manual =>
          'Pair two devices face-to-face by scanning QR or pasting a compact offer code.',
        SignalingMode.mqttEnc =>
          'Failover discovery across 3 public brokers with room-key encryption.',
        SignalingMode.mqtt =>
          'Plaintext topic discovery compatible with older web links.',
        SignalingMode.nearby =>
          'Works completely offline over Bluetooth, Wi-Fi Direct, Hotspot, and local Wi-Fi.',
      };

  Color _toneColor(SignalingMode m, {required bool isDark}) => switch (m) {
        SignalingMode.cf => AppTheme.accentText(isDark),
        SignalingMode.manual =>
          isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
        SignalingMode.mqttEnc =>
          isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B),
        SignalingMode.mqtt =>
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
        SignalingMode.nearby =>
          isDark ? const Color(0xFF22D3EE) : const Color(0xFF0E7490),
      };

  void _openConnectionPicker(BuildContext context) {
    FocusScope.of(context).unfocus();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final muted =
            isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
        final hairline = isDark
            ? Colors.white.withValues(alpha: 0.08)
            : AppTheme.borderLight;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                      color: Theme.of(ctx).dividerColor,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose connection',
                            style: AppTheme.headingStyle(ctx, fontSize: 18),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Signaling discovers peers; calls and files stay direct P2P.',
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ],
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
                const SizedBox(height: 14),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _rankedModes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final m = _rankedModes[index];
                      final selected = m == _selectedMode;
                      final tone = _toneColor(m, isDark: isDark);

                      return Material(
                        color: selected
                            ? tone.withValues(alpha: isDark ? 0.10 : 0.07)
                            : Colors.transparent,
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusCard),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusCard),
                          onTap: () {
                            setState(() {
                              _selectedMode = m;
                            });
                            Navigator.pop(ctx);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusCard),
                              border: Border.all(
                                color: selected
                                    ? tone.withValues(alpha: 0.55)
                                    : hairline,
                                width: selected ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    _rankTag(m),
                                    style: AppTheme.monoStyle(
                                      ctx,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: tone,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              _shortModeLabel(m),
                                              style: AppTheme.headingStyle(
                                                ctx,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            _shortBadge(m),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: selected ? tone : muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _plainModeSummary(m),
                                        style: TextStyle(
                                          fontSize: 12.2,
                                          height: 1.38,
                                          color: muted,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Works in: ${m.worksIn}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          height: 1.35,
                                          color: isDark
                                              ? const Color(0xFF71717A)
                                              : const Color(0xFF71717A),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selected) ...[
                                  const SizedBox(width: 8),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Icon(
                                      Icons.check_circle_rounded,
                                      size: 18,
                                      color: tone,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(BuildContext context, AppController c, bool isDark) {
    return Row(
      children: [
        _P2pLogoMark(isDark: isDark),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'P2P Room',
            style: AppTheme.headingStyle(
              context,
              fontSize: 17,
              letterSpacing: -0.4,
            ),
          ),
        ),
        IconButton(
          onPressed: () => showAppearanceSheet(context, c),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(
            Icons.palette_outlined,
            size: 20,
            color: AppTheme.accentText(isDark),
          ),
          tooltip: 'Theme & colors',
        ),
        IconButton(
          onPressed: c.toggleTheme,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            size: 20,
          ),
          tooltip: isDark ? 'Light mode' : 'Dark mode',
        ),
      ],
    );
  }

  Widget _buildStepNotes(BuildContext context, bool isDark) {
    final borderColor =
        isDark ? Colors.white.withValues(alpha: 0.08) : AppTheme.borderLight;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < _statusSteps.length; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _statusSteps[i].step,
                  style: AppTheme.monoStyle(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.accentText(isDark),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _statusSteps[i].title,
                        style: AppTheme.headingStyle(
                          context,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _statusSteps[i].note,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (i < _statusSteps.length - 1)
            Divider(height: 1, thickness: 1, color: borderColor),
        ],
      ],
    );
  }

  Widget _buildConnectionTrigger(
    BuildContext context,
    bool isDark,
    Color tone,
  ) {
    final borderColor =
        isDark ? Colors.white.withValues(alpha: 0.10) : AppTheme.borderLight;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: isDark ? AppTheme.inputDark : AppTheme.inputLight,
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            onTap: () => _openConnectionPicker(context),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                border: Border.all(color: borderColor, width: 1.0),
              ),
              child: Row(
                children: [
                  Text(
                    _rankTag(_selectedMode),
                    style: AppTheme.monoStyle(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tone,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      _shortModeLabel(_selectedMode),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _shortBadge(_selectedMode),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: muted,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 19,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            '${_plainModeSummary(_selectedMode)} · ${_selectedMode.worksIn}',
            style: TextStyle(
              fontSize: 11.8,
              height: 1.38,
              color: muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEntryForm(
    BuildContext context,
    AppController c,
    bool isDark,
    String prevName,
    String activeExample,
    Color tone,
  ) {
    final animDur = AppTheme.motionDuration(context);
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.invitePrefilledFromLink)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              color: AppTheme.accent.withValues(alpha: 0.10),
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
                    'Room prefilled from invite link.',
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

        // 1. Display Name
        Row(
          children: [
            Text(
              '1.',
              style: AppTheme.monoStyle(
                context,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
            const SizedBox(width: 6),
            const Text(
              'Display name',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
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
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusControl),
                        borderSide: const BorderSide(color: AppTheme.danger),
                      )
                    : null,
                focusedBorder: _nameError
                    ? OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusControl),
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
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: AnimatedSwitcher(
                    duration: AppTheme.motionDuration(
                      context,
                      const Duration(milliseconds: 200),
                    ),
                    switchInCurve: AppTheme.snappyCurve,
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
              style: TextStyle(color: AppTheme.danger, fontSize: 12),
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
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

        // 2. Connection picker trigger (opens spacious bottom sheet)
        Row(
          children: [
            Text(
              '2.',
              style: AppTheme.monoStyle(
                context,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
            const SizedBox(width: 6),
            const Text(
              'Connection',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _buildConnectionTrigger(context, isDark, tone),

        // 3. Clean mono inputs for Room ID & optional Passphrase
        if (_selectedMode.usesRoom) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                '3.',
                style: AppTheme.monoStyle(
                  context,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _selectedMode == SignalingMode.nearby
                    ? 'Group tag'
                    : 'Room ID',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
              hintStyle: AppTheme.monoStyle(
                context,
                fontSize: 13,
                color: const Color(0xFF71717A),
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: _pasteInviteLink,
                    icon: const Icon(Icons.content_paste_rounded, size: 17),
                    tooltip: 'Paste invite link',
                  ),
                  IconButton(
                    onPressed: _generateRoom,
                    icon: const Icon(Icons.casino_outlined, size: 18),
                    tooltip: 'Generate room ID',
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
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _passCtrl,
            obscureText: _obscurePass,
            style: AppTheme.monoStyle(
              context,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: 'Extra AES-256 lock',
              hintStyle: AppTheme.monoStyle(
                context,
                fontSize: 12.5,
                color: const Color(0xFF71717A),
              ),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscurePass = !_obscurePass),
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
          onPressed: c.connecting
              ? null
              : () => _enter(
                    initialTab: _selectedMode == SignalingMode.nearby ? 0 : 1,
                  ),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            ),
          ),
          child: c.connecting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text(
                  'Enter room',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
        ),

        const SizedBox(height: 12),

        // Quiet collapsible drawer for quality & quick actions
        InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          onTap: () => setState(() => _showMore = !_showMore),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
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
                  duration: animDur,
                  curve: AppTheme.snappyCurve,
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
          duration: animDur,
          sizeCurve: AppTheme.snappyCurve,
          crossFadeState:
              _showMore ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Video quality',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: VideoQualityPreset.values.map((q) {
                    final selected = _selectedQuality == q;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: q == VideoQualityPreset.q720p ? 0 : 6,
                        ),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusControl),
                          onTap: () => setState(() => _selectedQuality = q),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(AppTheme.radiusControl),
                              border: Border.all(
                                color: selected
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).dividerColor,
                                width: selected ? 1.4 : 1,
                              ),
                              color: selected
                                  ? Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.08)
                                  : Colors.transparent,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              q.shortLabel,
                              style: AppTheme.monoStyle(
                                context,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? Theme.of(context).colorScheme.primary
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
                        onPressed:
                            c.connecting ? null : () => _enter(initialTab: 0),
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: const Text('File Share'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: c.connecting
                            ? null
                            : () {
                                setState(
                                    () => _selectedMode = SignalingMode.nearby);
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isDark = c.darkMode;
    final prevName = c.savedDisplayName;
    final activeExample = CryptoService.exampleDisplayNames[_exampleIdx];
    final tone = _toneColor(_selectedMode, isDark: isDark);
    final hairline =
        isDark ? Colors.white.withValues(alpha: 0.10) : AppTheme.borderLight;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return AmbientBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 720;

              return Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: isWide ? 28 : 18,
                    vertical: isWide ? 24 : 14,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isWide ? 880 : 460,
                    ),
                    child: isWide
                        // Wide / Desktop / Tablet: Centered crisp split card
                        ? GlassSurface(
                            borderRadius: BorderRadius.circular(
                              AppTheme.radiusModal,
                            ),
                            padding: const EdgeInsets.all(28),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 26),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _buildHeader(context, c, isDark),
                                          const SizedBox(height: 26),
                                          Text(
                                            'Direct rooms,\nzero accounts.',
                                            style: Theme.of(context)
                                                .textTheme
                                                .headlineMedium
                                                ?.copyWith(
                                                  fontSize: 31,
                                                  height: 1.08,
                                                  letterSpacing: -0.9,
                                                ),
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            'Chat, HD calls, files, maps & games across Web and Android.',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(color: muted),
                                          ),
                                          const SizedBox(height: 20),
                                          Divider(
                                            height: 1,
                                            thickness: 1,
                                            color: hairline,
                                          ),
                                          const SizedBox(height: 8),
                                          _buildStepNotes(context, isDark),
                                          const Spacer(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  VerticalDivider(
                                    width: 1,
                                    thickness: 1,
                                    color: hairline,
                                  ),
                                  Expanded(
                                    flex: 6,
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 26),
                                      child: _buildEntryForm(
                                        context,
                                        c,
                                        isDark,
                                        prevName,
                                        activeExample,
                                        tone,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        // Compact Mobile layout: Clean hierarchy without nested card bloat
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeader(context, c, isDark),
                              const SizedBox(height: 20),
                              Text(
                                'Direct rooms,\nzero accounts.',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium
                                    ?.copyWith(
                                      fontSize: 29,
                                      height: 1.08,
                                      letterSpacing: -0.9,
                                    ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Chat, HD calls, files, maps & games across Web and Android.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(color: muted),
                              ),
                              const SizedBox(height: 18),
                              GlassSurface(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusModal,
                                ),
                                padding: const EdgeInsets.all(20),
                                child: _buildEntryForm(
                                  context,
                                  c,
                                  isDark,
                                  prevName,
                                  activeExample,
                                  tone,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 4),
                                child: _buildStepNotes(context, isDark),
                              ),
                            ],
                          ),
                  ),
                ),
              );
            },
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
