import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../theme/app_theme.dart';

class ChatTab extends StatefulWidget {
  final AppController controller;
  const ChatTab({super.key, required this.controller});

  @override
  State<ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<ChatTab> {
  static const List<String> _emojis = [
    '😀', '😂', '😍', '👍', '🙏', '🎉', '🔥', '😢', '😮', '❤️',
    '👏', '🤝', '✨', '🚀', '💯', '👌', '🤔', '😎', '🙌', '📍',
  ];

  static const List<String> _quickReactions = [
    '👍', '❤️', '😂', '🔥', '👏', '🎉',
  ];

  final _inputCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _clipboardCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _audioPlayer = AudioPlayer();
  StreamSubscription<void>? _playerCompleteSub;
  String? _playingId;
  bool _showEmojis = false;
  bool _searching = false;
  String _searchQuery = '';
  bool _showClipboard = false;
  ChatMessage? _replyingTo;
  int _lastMsgCount = 0;

  @override
  void initState() {
    super.initState();
    _playerCompleteSub = _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted && _playingId != null) {
        setState(() => _playingId = null);
      }
    });
  }

  @override
  void dispose() {
    _playerCompleteSub?.cancel();
    _inputCtrl.dispose();
    _searchCtrl.dispose();
    _clipboardCtrl.dispose();
    _scrollCtrl.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  void _showMessageActionsSheet(ChatMessage m) {
    final c = widget.controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: _quickReactions.map((emoji) {
                  final reacted =
                      m.reactions[emoji]?.contains(c.myPeerId) ?? false;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      Navigator.pop(ctx);
                      c.toggleReaction(m, emoji);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: reacted
                            ? AppTheme.accent.withValues(alpha: 0.16)
                            : (isDark ? AppTheme.inputDark : AppTheme.inputLight),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: reacted
                              ? AppTheme.accent
                              : Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 20)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              ListTile(
                dense: true,
                leading: const Icon(Icons.reply_rounded, size: 20),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _replyingTo = m);
                },
              ),
              if (m.text.trim().isNotEmpty)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.copy_rounded, size: 20),
                  title: const Text('Copy message'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Clipboard.setData(ClipboardData(text: m.text));
                    c.showToast('Copied to clipboard');
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final dur = AppTheme.motionDuration(
        context,
        const Duration(milliseconds: 190),
      );
      if (dur == Duration.zero) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      } else {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: dur,
          curve: AppTheme.snappyCurve,
        );
      }
    });
  }

  Future<void> _playAudio(ChatMessage msg) async {
    if (msg.localFilePath == null) return;
    if (_playingId == msg.id) {
      await _audioPlayer.stop();
      if (mounted) setState(() => _playingId = null);
      return;
    }
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(DeviceFileSource(msg.localFilePath!));
      if (mounted) setState(() => _playingId = msg.id);
    } catch (_) {
      widget.controller.showToast('Could not play voice note.');
    }
  }

  String _guessMime(String name) {
    final ext = p.extension(name).toLowerCase();
    if (['.jpg', '.jpeg', '.png', '.webp', '.gif'].contains(ext)) {
      return 'image/${ext == '.jpg' ? 'jpeg' : ext.replaceFirst('.', '')}';
    }
    if (['.mp4', '.mov', '.mkv', '.webm'].contains(ext)) return 'video/mp4';
    if (['.mp3', '.m4a', '.ogg', '.wav'].contains(ext)) return 'audio/mp4';
    if (ext == '.pdf') return 'application/pdf';
    if (ext == '.apk') return 'application/vnd.android.package-archive';
    return 'application/octet-stream';
  }

  Future<void> _attachFile() async {
    try {
      final res = await FilePicker.platform.pickFiles();
      final f = res?.files.firstOrNull;
      if (f?.path == null) return;
      final size = await File(f!.path!).length();
      await widget.controller.sendFileToRoomOrPeer(
        filePath: f.path!,
        fileName: f.name,
        mimeType: _guessMime(f.name),
        totalBytes: size,
      );
    } catch (_) {
      widget.controller.showToast('Could not open selected file.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final rawThreadMsgs = c.messages
        .where((m) => m.thread == c.activeChatThread)
        .toList();
    if (rawThreadMsgs.length > _lastMsgCount) {
      _lastMsgCount = rawThreadMsgs.length;
      if (_searchQuery.isEmpty) _scrollToBottom();
    } else if (rawThreadMsgs.length < _lastMsgCount) {
      _lastMsgCount = rawThreadMsgs.length;
    }
    final q = _searchQuery.trim().toLowerCase();
    final threadMsgs = q.isEmpty
        ? rawThreadMsgs
        : rawThreadMsgs.where((m) {
            return m.text.toLowerCase().contains(q) ||
                m.senderName.toLowerCase().contains(q) ||
                (m.fileName ?? '').toLowerCase().contains(q);
          }).toList();
    final typingNames = c.typingNamesForThread(c.activeChatThread);

    final threadOffers = c.incomingFileOffers
        .where((o) => o.thread == c.activeChatThread)
        .toList();
    final threadTransfers = c.transfers.values
        .where((t) =>
            t.thread == c.activeChatThread &&
            (t.status == TransferStatus.pendingOffer ||
                t.status == TransferStatus.transferring ||
                t.status == TransferStatus.failed))
        .toList();
    final roomHasOffer = c.incomingFileOffers.any((o) => o.thread == 'room');

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryBg = isDark ? const Color(0xFFF4F5F7) : const Color(0xFF09090B);
    final primaryFg = isDark ? const Color(0xFF09090B) : Colors.white;
    final subtleText = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    return Column(
      children: [
        // Thread selector + Search + Quick Clipboard toolbar
        Container(
          height: 52,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _ThreadPill(
                        label: 'Room Chat',
                        selected: c.activeChatThread == 'room',
                        isDark: isDark,
                        hasAlert: roomHasOffer,
                        onTap: () {
                          c.activeChatThread = 'room';
                          setState(() => _replyingTo = null);
                        },
                      ),
                    ),
                    ...c.peers.values.map((p) {
                      final peerHasOffer =
                          c.incomingFileOffers.any((o) => o.thread == p.id);
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _ThreadPill(
                          label: 'DM: ${p.name}',
                          selected: c.activeChatThread == p.id,
                          isDark: isDark,
                          hasAlert: peerHasOffer,
                          dotColor: p.isConnected
                              ? AppTheme.peerColor(p.id, isDark: isDark)
                              : (isDark
                                  ? const Color(0xFFFBBF24)
                                  : const Color(0xFFB45309)),
                          onTap: () {
                            c.activeChatThread = p.id;
                            setState(() => _replyingTo = null);
                          },
                        ),
                      );
                    }),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Quick Clipboard',
                onPressed: () =>
                    setState(() => _showClipboard = !_showClipboard),
                icon: Badge(
                  isLabelVisible: c.clipboardSnippets.isNotEmpty,
                  smallSize: 7,
                  backgroundColor: AppTheme.accent,
                  child: Icon(
                    Icons.content_paste_go_rounded,
                    size: 19,
                    color: _showClipboard ? AppTheme.accentText(isDark) : null,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Search messages',
                onPressed: () {
                  setState(() {
                    _searching = !_searching;
                    if (!_searching) {
                      _searchCtrl.clear();
                      _searchQuery = '';
                    }
                  });
                },
                icon: Icon(
                  _searching ? Icons.search_off_rounded : Icons.search_rounded,
                  size: 20,
                  color: _searching ? AppTheme.accentText(isDark) : null,
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),

        // Search input bar
        AnimatedSize(
          duration: AppTheme.motionDuration(context),
          curve: AppTheme.snappyCurve,
          child: !_searching
              ? const SizedBox.shrink()
              : Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.cardDark : Colors.white,
                    border: Border(
                      bottom: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.search_rounded, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          autofocus: true,
                          decoration: const InputDecoration(
                            hintText: 'Search messages or files…',
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.symmetric(vertical: 6),
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                      ),
                      if (q.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            '${threadMsgs.length}',
                            style: AppTheme.monoStyle(
                              context,
                              fontSize: 11.5,
                              color: subtleText,
                            ),
                          ),
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {
                            _searchQuery = '';
                            _searching = false;
                          });
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
        ),

        // Shared Quick Clipboard strip
        AnimatedSize(
          duration: AppTheme.motionDuration(context),
          curve: AppTheme.snappyCurve,
          child: !_showClipboard
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: isDark ? AppTheme.cardDark : Colors.white,
                    border: Border(
                      bottom: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.content_paste_rounded,
                            size: 15,
                            color: AppTheme.accentText(isDark),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Quick Clipboard',
                            style: AppTheme.headingStyle(context, fontSize: 12.5),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () async {
                              final data =
                                  await Clipboard.getData(Clipboard.kTextPlain);
                              final txt = data?.text?.trim() ?? '';
                              if (txt.isEmpty) {
                                c.showToast('Device clipboard is empty');
                                return;
                              }
                              c.sendClipboardSnippet(txt);
                            },
                            icon: const Icon(Icons.paste_rounded, size: 14),
                            label: const Text(
                              'Paste & Share',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _clipboardCtrl,
                              style: const TextStyle(fontSize: 12.5),
                              decoration: const InputDecoration(
                                hintText: 'Share code, URL or snippet…',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                              ),
                              onSubmitted: (v) {
                                c.sendClipboardSnippet(v);
                                _clipboardCtrl.clear();
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            onPressed: () {
                              c.sendClipboardSnippet(_clipboardCtrl.text);
                              _clipboardCtrl.clear();
                            },
                            child: const Text('Send', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      if (c.clipboardSnippets.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 54,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: c.clipboardSnippets.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final s = c.clipboardSnippets[idx];
                              return InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  Clipboard.setData(ClipboardData(text: s.text));
                                  c.showToast('Snippet copied to clipboard');
                                },
                                child: Container(
                                  width: 210,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? AppTheme.inputDark
                                        : AppTheme.inputLight,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: Theme.of(context).dividerColor,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        s.isSelf ? 'You · tap to copy' : '${s.senderName} · tap to copy',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: subtleText,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        s.text,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTheme.monoStyle(
                                          context,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
        ),

        Expanded(
          child: threadMsgs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 20,
                      ),
                      decoration: BoxDecoration(
                        color: isDark ? AppTheme.cardDark : Colors.white,
                        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.09)
                              : AppTheme.borderLight,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            c.activeChatThread == 'room'
                                ? Icons.forum_outlined
                                : Icons.lock_outline,
                            size: 26,
                            color: AppTheme.accentText(isDark),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            c.activeChatThread == 'room'
                                ? 'Shared room is ready'
                                : 'Private conversation',
                            style: AppTheme.headingStyle(
                              context,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            c.peers.isEmpty
                                ? 'Waiting for peers to join…'
                                : 'Say hello, send a voice note, or attach any file.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.all(14),
                  itemCount: threadMsgs.length,
                  itemBuilder: (ctx, i) {
                    final m = threadMsgs[i];
                    return _MessageEntrance(
                      key: ValueKey<String>('msg:${m.id}'),
                      child: Dismissible(
                        key: ValueKey<String>('swipe:${m.id}'),
                        direction: DismissDirection.startToEnd,
                        confirmDismiss: (_) async {
                          setState(() => _replyingTo = m);
                          return false;
                        },
                        background: Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Icon(
                              Icons.reply_rounded,
                              size: 20,
                              color: AppTheme.accentText(isDark),
                            ),
                          ),
                        ),
                        child: GestureDetector(
                          onLongPress: () => _showMessageActionsSheet(m),
                          child: Align(
                            alignment: m.isSelf
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              constraints: BoxConstraints(
                                maxWidth: MediaQuery.of(context).size.width * 0.78,
                              ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(16),
                            topRight: const Radius.circular(16),
                            bottomLeft: Radius.circular(m.isSelf ? 16 : 4),
                            bottomRight: Radius.circular(m.isSelf ? 4 : 16),
                          ),
                          color: m.isSelf
                              ? AppTheme.accent
                                  .withValues(alpha: isDark ? 0.14 : 0.09)
                              : (isDark ? AppTheme.cardDark : Colors.white),
                          border: Border.all(
                            color: m.isSelf
                                ? AppTheme.accent.withValues(alpha: 0.28)
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.09)
                                    : AppTheme.borderLight),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    m.isSelf ? 'You' : m.senderName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: m.isSelf
                                          ? AppTheme.accentText(isDark)
                                          : AppTheme.peerColor(
                                              m.senderId,
                                              isDark: isDark,
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _formatMsgTime(
                                    m.timestamp,
                                    MediaQuery.of(context).alwaysUse24HourFormat,
                                  ),
                                  style: AppTheme.monoStyle(
                                    context,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                    color: subtleText,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            if (m.replyToPreview != null &&
                                m.replyToPreview!.isNotEmpty)
                              Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.white.withValues(alpha: 0.05)
                                      : Colors.black.withValues(alpha: 0.04),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border(
                                    left: BorderSide(
                                      color: AppTheme.accent,
                                      width: 2.5,
                                    ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m.replyToSender ?? 'Reply',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.accentText(isDark),
                                      ),
                                    ),
                                    Text(
                                      m.replyToPreview!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: subtleText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (m.kind == ChatMessageKind.text)
                              Text(m.text)
                            else if (m.kind == ChatMessageKind.voiceNote)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkWell(
                                    onTap: () => _playAudio(m),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(_playingId == m.id
                                            ? Icons.stop_circle
                                            : Icons.play_circle_fill),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Voice Note (${AppTheme.formatBytes(m.fileSize ?? 0)})',
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!m.isSelf && m.localFilePath != null) ...[
                                    const SizedBox(width: 8),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      constraints: const BoxConstraints(),
                                      padding: const EdgeInsets.all(4),
                                      tooltip: 'Save to Downloads',
                                      icon: Icon(
                                        c.savedToDevicePaths
                                                .contains(m.localFilePath!)
                                            ? Icons.download_done_rounded
                                            : Icons.download_rounded,
                                        size: 17,
                                      ),
                                      onPressed: () =>
                                          c.saveReceivedFileToDevice(
                                        m.localFilePath!,
                                        fileName: m.fileName,
                                        mimeType: m.mimeType,
                                      ),
                                    ),
                                  ],
                                ],
                              )
                            else if (m.kind == ChatMessageKind.file)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (m.localFilePath != null &&
                                      c
                                          .inferMimeType(
                                            m.fileName ?? m.localFilePath!,
                                            m.mimeType,
                                          )
                                          .startsWith('image/'))
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.file(
                                          File(m.localFilePath!),
                                          height: 150,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const SizedBox.shrink(),
                                        ),
                                      ),
                                    ),
                                  InkWell(
                                    onTap: m.localFilePath != null
                                        ? () => c.openReceivedFile(
                                              m.localFilePath!,
                                              fileName: m.fileName,
                                              mimeType: m.mimeType,
                                            )
                                        : null,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          (m.fileName ?? '')
                                                  .toLowerCase()
                                                  .endsWith('.apk')
                                              ? Icons.android_rounded
                                              : Icons.attach_file,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            '${m.fileName ?? 'File'} · ${AppTheme.formatBytes(m.fileSize ?? 0)}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (m.localFilePath != null) ...[
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity: VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize
                                                .shrinkWrap,
                                          ),
                                          onPressed: () => c.openReceivedFile(
                                            m.localFilePath!,
                                            fileName: m.fileName,
                                            mimeType: m.mimeType,
                                          ),
                                          icon: Icon(
                                            (m.fileName ?? '')
                                                    .toLowerCase()
                                                    .endsWith('.apk')
                                                ? Icons.install_mobile_rounded
                                                : Icons.open_in_new_rounded,
                                            size: 14,
                                          ),
                                          label: Text(
                                            (m.fileName ?? '')
                                                    .toLowerCase()
                                                    .endsWith('.apk')
                                                ? 'Install'
                                                : 'Open',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        if (!m.isSelf)
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 4,
                                              ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () =>
                                                c.saveReceivedFileToDevice(
                                              m.localFilePath!,
                                              fileName: m.fileName,
                                              mimeType: m.mimeType,
                                            ),
                                            icon: Icon(
                                              c.savedToDevicePaths
                                                      .contains(m.localFilePath!)
                                                  ? Icons.download_done_rounded
                                                  : Icons.download_rounded,
                                              size: 14,
                                            ),
                                            label: Text(
                                              c.savedToDevicePaths
                                                      .contains(m.localFilePath!)
                                                  ? 'Saved'
                                                  : 'Save to device',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            if (m.reactions.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 4,
                                children: m.reactions.entries.map((e) {
                                  final mine = e.value.contains(c.myPeerId);
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => c.toggleReaction(m, e.key),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: mine
                                            ? AppTheme.accent
                                                .withValues(alpha: 0.16)
                                            : (isDark
                                                ? AppTheme.inputDark
                                                : AppTheme.inputLight),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: mine
                                              ? AppTheme.accent
                                              : Theme.of(context).dividerColor,
                                        ),
                                      ),
                                      child: Text(
                                        '${e.key} ${e.value.length}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    ),
                    ),
                    );
                  },
                ),
        ),

        // Incoming large file offers (>10 MB) & live/waiting transfers right in chat box
        AnimatedSize(
          duration: AppTheme.motionDuration(context),
          curve: AppTheme.snappyCurve,
          child: (threadOffers.isEmpty && threadTransfers.isEmpty)
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...threadOffers.map(
                        (offer) => Container(
                          key: ValueKey('offer:${offer.peerId}:${offer.transferId}'),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF14171E)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                            border: Border.all(
                              color: AppTheme.accent.withValues(alpha: 0.45),
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: AppTheme.accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.download_rounded,
                                  size: 18,
                                  color: AppTheme.accent,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      offer.fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: isDark
                                            ? const Color(0xFFF4F5F7)
                                            : const Color(0xFF09090B),
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      '${offer.peerName} · ${AppTheme.formatBytes(offer.size)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: subtleText,
                                      ),
                                    ),
                                    Text(
                                      offer.existingPartialBytes > 0
                                          ? 'Resume cached (${AppTheme.formatBytes(offer.existingPartialBytes)} saved)'
                                          : 'Direct stream · saves to device',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: offer.existingPartialBytes > 0
                                            ? AppTheme.accentText(isDark)
                                            : subtleText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: subtleText,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 6,
                                  ),
                                ),
                                onPressed: () =>
                                    c.declineIncomingFileOffer(offer),
                                child: const Text('Decline'),
                              ),
                              const SizedBox(width: 4),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: primaryBg,
                                  foregroundColor: primaryFg,
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 7,
                                  ),
                                ),
                                onPressed: () =>
                                    c.acceptIncomingFileOffer(offer),
                                child: Text(
                                  offer.existingPartialBytes > 0
                                      ? 'Resume'
                                      : 'Accept',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      ...threadTransfers.map((t) {
                        final isPendingOut =
                            t.status == TransferStatus.pendingOffer;
                        final isFailed = t.status == TransferStatus.failed;
                        return Container(
                          key: ValueKey('tx:${t.id}'),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF14171E)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                            border: Border.all(
                              color: isFailed
                                  ? AppTheme.danger.withValues(alpha: 0.45)
                                  : Theme.of(context).dividerColor,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isPendingOut
                                          ? 'Waiting for ${t.peerName} to accept ${t.fileName}'
                                          : t.fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? const Color(0xFFF4F5F7)
                                            : const Color(0xFF09090B),
                                      ),
                                    ),
                                  ),
                                  if (isPendingOut ||
                                      t.status == TransferStatus.transferring)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppTheme.danger,
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                      ),
                                      onPressed: () => c.cancelFileTransfer(t),
                                      child: const Text('Cancel'),
                                    ),
                                  if (isFailed && t.canResume)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            AppTheme.accentText(isDark),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                      ),
                                      onPressed: () => c.resumeFailedTransfer(t),
                                      child: const Text('Resume'),
                                    ),
                                  if (isFailed)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        c.transfers.remove(t.id);
                                        setState(() {});
                                      },
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                      ),
                                    ),
                                ],
                              ),
                              if (!isPendingOut && !isFailed) ...[
                                const SizedBox(height: 5),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: t.progress,
                                    minHeight: 4,
                                    color: AppTheme.accent,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Text(
                                isPendingOut
                                    ? '${AppTheme.formatBytes(t.totalBytes)} · No data sent yet'
                                    : (isFailed
                                        ? (t.errorMessage ?? 'Transfer failed')
                                        : '${AppTheme.formatBytes(t.transferredBytes)} / ${AppTheme.formatBytes(t.totalBytes)}'
                                            '${t.speedBps > 0 ? ' · ${AppTheme.formatBytes(t.speedBps.round())}/s' : ''}'
                                            '${t.eta != null ? ' · ~${t.eta!.inSeconds}s' : ''}'),
                                style: isFailed
                                    ? TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.danger,
                                      )
                                    : AppTheme.monoStyle(
                                        context,
                                        fontSize: 11,
                                        color: subtleText,
                                      ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
        ),

        AnimatedSize(
          duration: AppTheme.motionDuration(context),
          curve: AppTheme.snappyCurve,
          child: typingNames.isEmpty
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Text(
                    '${typingNames.join(', ')} ${typingNames.length == 1 ? 'is' : 'are'} typing…',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                        ),
                  ),
                ),
        ),

        AnimatedSize(
          duration: AppTheme.motionDuration(context),
          curve: AppTheme.snappyCurve,
          child: !_showEmojis
              ? const SizedBox.shrink()
              : Container(
                  height: 50,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                  ),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: _emojis
                        .map((e) => InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                final txt = _inputCtrl.text + e;
                                _inputCtrl.value = TextEditingValue(
                                  text: txt,
                                  selection: TextSelection.collapsed(
                                      offset: txt.length),
                                );
                                c.notifyTyping(true);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 10),
                                child: Text(e,
                                    style: const TextStyle(fontSize: 22)),
                              ),
                            ))
                        .toList(),
                  ),
                ),
        ),

        // Reply preview bar
        AnimatedSize(
          duration: AppTheme.motionDuration(context),
          curve: AppTheme.snappyCurve,
          child: _replyingTo == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.cardDark : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.accent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.reply_rounded,
                          size: 16,
                          color: AppTheme.accentText(isDark),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Replying to ${_replyingTo!.senderName}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accentText(isDark),
                                ),
                              ),
                              Text(
                                _replyingTo!.kind == ChatMessageKind.text
                                    ? _replyingTo!.text
                                    : (_replyingTo!.fileName ?? 'Attachment'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: subtleText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _replyingTo = null),
                          icon: const Icon(Icons.close_rounded, size: 17),
                        ),
                      ],
                    ),
                  ),
                ),
        ),

        // Clean Hairline-Bordered Docked Composer Bar
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? AppTheme.cardDark : Colors.white,
                borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : AppTheme.borderLight,
                ),
              ),
              padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () =>
                        setState(() => _showEmojis = !_showEmojis),
                    icon: Icon(
                      _showEmojis
                          ? Icons.keyboard_alt_outlined
                          : Icons.sentiment_satisfied_alt_outlined,
                      size: 21,
                    ),
                    tooltip: 'Emoji',
                  ),
                  IconButton(
                    onPressed: _attachFile,
                    icon: const Icon(Icons.attach_file, size: 20),
                    tooltip: 'Send file',
                  ),
                  IconButton(
                    onPressed: c.toggleVoiceNoteRecording,
                    icon: Icon(
                      c.isRecordingVoice ? Icons.stop_circle : Icons.mic_none,
                      size: 21,
                      color: c.isRecordingVoice ? Colors.red : null,
                    ),
                    tooltip: c.isRecordingVoice
                        ? 'Stop & Send Voice Note'
                        : 'Record Voice Note',
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFF4F5F7)
                            : const Color(0xFF09090B),
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Message…',
                        hintStyle: TextStyle(color: subtleText, fontSize: 14),
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (v) => c.notifyTyping(v.trim().isNotEmpty),
                      onSubmitted: (v) {
                        c.sendChatMessage(v, replyTo: _replyingTo);
                        _inputCtrl.clear();
                        if (_replyingTo != null) {
                          setState(() => _replyingTo = null);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: primaryBg,
                      foregroundColor: primaryFg,
                    ),
                    onPressed: () {
                      c.sendChatMessage(_inputCtrl.text, replyTo: _replyingTo);
                      _inputCtrl.clear();
                      setState(() {
                        _replyingTo = null;
                        _showEmojis = false;
                      });
                    },
                    icon: Icon(
                      Icons.arrow_upward_rounded,
                      size: 20,
                      color: primaryFg,
                    ),
                    tooltip: 'Send',
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _formatMsgTime(DateTime dt, bool use24h) {
    final local = dt.toLocal();
    final min = local.minute.toString().padLeft(2, '0');
    if (use24h) {
      final hr = local.hour.toString().padLeft(2, '0');
      return '$hr:$min';
    }
    final period = local.hour >= 12 ? 'PM' : 'AM';
    final h12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return '$h12:$min $period';
  }
}

class _ThreadPill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool isDark;
  final Color? dotColor;
  final bool hasAlert;
  final VoidCallback onTap;

  const _ThreadPill({
    required this.label,
    required this.selected,
    required this.isDark,
    this.dotColor,
    this.hasAlert = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (isDark ? const Color(0xFFF4F5F7) : const Color(0xFF09090B))
        : (isDark ? AppTheme.inputDark : Colors.white);
    final fg = selected
        ? (isDark ? const Color(0xFF09090B) : Colors.white)
        : (isDark ? const Color(0xFFF4F5F7) : const Color(0xFF09090B));
    final border = hasAlert && !selected
        ? AppTheme.accent
        : (selected
            ? bg
            : (isDark
                ? Colors.white.withValues(alpha: 0.12)
                : const Color(0xFFD4D4D8)));

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            border: Border.all(color: border, width: hasAlert && !selected ? 1.4 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? (isDark ? const Color(0xFF09090B) : AppTheme.accent)
                        : dotColor,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              if (hasAlert) ...[
                const SizedBox(width: 6),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.accent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageEntrance extends StatelessWidget {
  final Widget child;
  const _MessageEntrance({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dur = AppTheme.motionDuration(
      context,
      const Duration(milliseconds: 180),
    );
    if (dur == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: dur,
      curve: AppTheme.snappyCurve,
      child: child,
      builder: (_, t, ch) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1.0 - t) * 8),
          child: ch,
        ),
      ),
    );
  }
}
