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
  final _inputCtrl = TextEditingController();
  final _audioPlayer = AudioPlayer();
  String? _playingId;

  @override
  void dispose() {
    _inputCtrl.dispose();
    _audioPlayer.dispose();
    super.dispose();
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
                  child: Text(
                    c.peers.isEmpty
                        ? 'Waiting for peers to join...'
                        : 'Say hello or send a voice note / file!',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : ListView.builder(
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
                          borderRadius: BorderRadius.circular(14),
                          color: m.isSelf
                              ? Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.16)
                              : Theme.of(context).cardTheme.color,
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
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

        // Quick Composer Bar
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            child: Row(
              children: [
                IconButton(
                  onPressed: _attachFile,
                  icon: const Icon(Icons.attach_file),
                  tooltip: 'Send file',
                ),
                IconButton(
                  onPressed: c.toggleVoiceNoteRecording,
                  icon: Icon(
                    c.isRecordingVoice ? Icons.stop_circle : Icons.mic_none,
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
                      hintText: 'Message...',
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      c.sendChatMessage(v);
                      _inputCtrl.clear();
                    },
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: () {
                    c.sendChatMessage(_inputCtrl.text);
                    _inputCtrl.clear();
                  },
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
