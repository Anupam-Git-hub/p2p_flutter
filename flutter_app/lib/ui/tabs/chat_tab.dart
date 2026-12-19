import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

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

  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _audioPlayer = AudioPlayer();
  String? _playingId;
  bool _showEmojis = false;
  int _lastMsgCount = 0;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      _scrollCtrl.animateTo(
        _scrollCtrl.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _playAudio(ChatMessage msg) async {
    if (msg.localFilePath == null) return;
    if (_playingId == msg.id) {
      await _audioPlayer.stop();
      setState(() => _playingId = null);
      return;
    }
    await _audioPlayer.play(DeviceFileSource(msg.localFilePath!));
    setState(() => _playingId = msg.id);
    _audioPlayer.onPlayerComplete.first.then((_) {
      if (mounted) setState(() => _playingId = null);
    });
  }

  Future<void> _attachFile() async {
    final res = await FilePicker.platform.pickFiles();
    final f = res?.files.firstOrNull;
    if (f?.path == null) return;
    final size = await File(f!.path!).length();
    await widget.controller.sendFileToRoomOrPeer(
      filePath: f.path!,
      fileName: f.name,
      mimeType: 'application/octet-stream',
      totalBytes: size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final threadMsgs = c.messages
        .where((m) => m.thread == c.activeChatThread)
        .toList();
    if (threadMsgs.length > _lastMsgCount) {
      _lastMsgCount = threadMsgs.length;
      _scrollToBottom();
    } else if (threadMsgs.length < _lastMsgCount) {
      _lastMsgCount = threadMsgs.length;
    }
    final typingNames = c.typingNamesForThread(c.activeChatThread);

    return Column(
      children: [
        // Thread selector chips (Room + Direct DMs)
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('Room Chat'),
                  selected: c.activeChatThread == 'room',
                  onSelected: (_) {
                    c.activeChatThread = 'room';
                    setState(() {});
                  },
                ),
              ),
              ...c.peers.values.map((p) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('DM: ${p.name}'),
                      selected: c.activeChatThread == p.id,
                      onSelected: (_) {
                        c.activeChatThread = p.id;
                        setState(() {});
                      },
                    ),
                  )),
            ],
          ),
        ),

        Expanded(
          child: threadMsgs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: GlassSurface(
                      borderRadius: BorderRadius.circular(20),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 18,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            c.activeChatThread == 'room'
                                ? Icons.forum_outlined
                                : Icons.lock_outline,
                            size: 28,
                            color: AppTheme.accent,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            c.activeChatThread == 'room'
                                ? 'Shared room is ready'
                                : 'Private conversation',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 5),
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
                    return Align(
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
                              ? Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.14)
                              : Theme.of(context)
                                  .cardTheme
                                  .color,
                          border: Border.all(
                            color: m.isSelf
                                ? AppTheme.accent.withValues(alpha: 0.25)
                                : Theme.of(context).dividerColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.isSelf ? 'You' : m.senderName,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (m.kind == ChatMessageKind.text)
                              Text(m.text)
                            else if (m.kind == ChatMessageKind.voiceNote)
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
                              )
                            else if (m.kind == ChatMessageKind.file)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (m.mimeType?.startsWith('image/') == true &&
                                      m.localFilePath != null)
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
                                        ? () => OpenFilex.open(m.localFilePath!)
                                        : null,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.attach_file, size: 18),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            '${m.fileName ?? 'File'} (${AppTheme.formatBytes(m.fileSize ?? 0)})',
                                            style: const TextStyle(
                                              decoration:
                                                  TextDecoration.underline,
                                            ),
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
                    );
                  },
                ),
        ),

        if (typingNames.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              '${typingNames.join(', ')} ${typingNames.length == 1 ? 'is' : 'are'} typing…',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontStyle: FontStyle.italic,
                  ),
            ),
          ),

        if (_showEmojis)
          Container(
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
                            selection:
                                TextSelection.collapsed(offset: txt.length),
                          );
                          c.notifyTyping(true);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 10),
                          child: Text(e, style: const TextStyle(fontSize: 22)),
                        ),
                      ))
                  .toList(),
            ),
          ),

        // Glassy Quick Composer Bar
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
            child: GlassSurface(
              borderRadius: BorderRadius.circular(20),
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
                      decoration: const InputDecoration(
                        hintText: 'Message…',
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 10,
                        ),
                      ),
                      onChanged: (v) => c.notifyTyping(v.trim().isNotEmpty),
                      onSubmitted: (v) {
                        c.sendChatMessage(v);
                        _inputCtrl.clear();
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    onPressed: () {
                      c.sendChatMessage(_inputCtrl.text);
                      _inputCtrl.clear();
                      if (_showEmojis) setState(() => _showEmojis = false);
                    },
                    icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
