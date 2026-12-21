import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';
import '../theme/app_theme.dart';

/// Priority Tab 0: Unified Large File Share Hub
/// Supports multi-GB streaming over Internet (WebRTC DataChannel)
/// AND offline Nearby Share (Bluetooth · Wi-Fi Direct · Hotspot · Same Wi-Fi).
class FileShareTab extends StatefulWidget {
  final AppController controller;
  const FileShareTab({super.key, required this.controller});

  @override
  State<FileShareTab> createState() => _FileShareTabState();
}

class _FileShareTabState extends State<FileShareTab> {
  String _targetPeerOrRoom = 'room';

  Future<void> _pickAnyFiles() async {
    try {
      final res = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (res == null) return;
      for (final f in res.files) {
        if (f.path == null) continue;
        final file = File(f.path!);
        final size = await file.length();
        await widget.controller.sendFileToRoomOrPeer(
          filePath: f.path!,
          fileName: f.name,
          mimeType: _guessMime(f.name),
          totalBytes: size,
          thread: _targetPeerOrRoom,
        );
      }
    } catch (_) {
      widget.controller.showToast('Could not open selected file(s).');
    }
  }

  Future<void> _pickMedia({required bool video}) async {
    try {
      final picker = ImagePicker();
      final xfile = video
          ? await picker.pickVideo(source: ImageSource.gallery)
          : await picker.pickImage(source: ImageSource.gallery);
      if (xfile == null) return;
      final size = await xfile.length();
      await widget.controller.sendFileToRoomOrPeer(
        filePath: xfile.path,
        fileName: xfile.name,
        mimeType: video ? 'video/mp4' : 'image/jpeg',
        totalBytes: size,
        thread: _targetPeerOrRoom,
      );
    } catch (_) {
      widget.controller.showToast('Could not access gallery item.');
    }
  }

  Future<void> _pickFolderZip() async {
    try {
      final dirPath = await FilePicker.platform.getDirectoryPath();
      if (dirPath == null || dirPath.isEmpty) return;
      await widget.controller.sendBundledZipToRoomOrPeer(
        folderPath: dirPath,
        thread: _targetPeerOrRoom,
      );
    } catch (_) {
      widget.controller.showToast('Could not access selected folder.');
    }
  }

  Future<void> _pickMultiZip() async {
    try {
      final res = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (res == null) return;
      final paths = res.files.map((f) => f.path).whereType<String>().toList();
      if (paths.isEmpty) return;
      await widget.controller.sendBundledZipToRoomOrPeer(
        filePaths: paths,
        thread: _targetPeerOrRoom,
      );
    } catch (_) {
      widget.controller.showToast('Could not bundle selected files.');
    }
  }

  String _guessMime(String name) => widget.controller.inferMimeType(name);

  String _statusLabel(TransferStatus s) => switch (s) {
        TransferStatus.pendingOffer => 'Waiting for accept',
        TransferStatus.transferring => 'Transferring',
        TransferStatus.completed => 'Completed',
        TransferStatus.declined => 'Declined',
        TransferStatus.cancelled => 'Cancelled',
        TransferStatus.failed => 'Failed',
      };

  IconData _iconForFile(String name, String mime) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.apk')) return Icons.android_rounded;
    if (mime.startsWith('image/')) return Icons.image_outlined;
    if (mime.startsWith('video/')) return Icons.video_file_outlined;
    if (mime.startsWith('audio/')) return Icons.audio_file_outlined;
    if (mime == 'application/pdf' || lower.endsWith('.pdf')) {
      return Icons.picture_as_pdf_outlined;
    }
    if (mime.contains('zip') ||
        mime.contains('rar') ||
        mime.contains('7z') ||
        mime.contains('tar') ||
        mime.contains('gzip')) {
      return Icons.folder_zip_outlined;
    }
    if (mime.startsWith('text/') ||
        mime.contains('document') ||
        mime.contains('sheet') ||
        mime.contains('presentation') ||
        mime == 'application/json') {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hairline =
        isDark ? Colors.white.withValues(alpha: 0.09) : AppTheme.borderLight;
    final muted = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    final isNearby = c.signalingMode == SignalingMode.nearby;
    final nearbyDevices = c.signaling.nearby.discovered.values.toList();
    final transferList = c.transfers.values.toList().reversed.toList();
    if (_targetPeerOrRoom != 'room' && !c.peers.containsKey(_targetPeerOrRoom)) {
      _targetPeerOrRoom = 'room';
    }

    final streamTone = isNearby ? AppTheme.info : AppTheme.accentText(isDark);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
      children: [
        // Quiet architectural transport note (unboxed typography bar)
        Row(
          children: [
            Icon(
              isNearby
                  ? Icons.bluetooth_connected_rounded
                  : Icons.shield_outlined,
              size: 16,
              color: streamTone,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isNearby
                    ? 'Offline Nearby · Direct Bluetooth / Wi-Fi Direct stream'
                    : 'Direct P2P stream · Auto ≤10 MB · Prompt >10 MB',
                style: TextStyle(
                  fontSize: 12.2,
                  fontWeight: FontWeight.w500,
                  color: muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Nearby Radar (when in Nearby mode)
        if (isNearby) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.radar, size: 17, color: streamTone),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Nearby devices',
                          style: AppTheme.headingStyle(context, fontSize: 15),
                        ),
                      ),
                      Text(
                        '${nearbyDevices.length} found',
                        style: AppTheme.monoStyle(
                          context,
                          fontSize: 11.5,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (nearbyDevices.isEmpty)
                    Text(
                      'Scanning nearby phones over Bluetooth, Wi-Fi Direct & Mobile Hotspot. Open Nearby mode on the receiving phone.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: muted,
                      ),
                    )
                  else
                    for (var i = 0; i < nearbyDevices.length; i++) ...[
                      if (i > 0)
                        Divider(height: 16, thickness: 1, color: hairline),
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: AppTheme.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              nearbyDevices[i].isLanPeer
                                  ? Icons.wifi
                                  : Icons.bluetooth,
                              size: 18,
                              color: AppTheme.accentText(isDark),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  nearbyDevices[i].displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  nearbyDevices[i].mediumLabel,
                                  style: TextStyle(fontSize: 12, color: muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (nearbyDevices[i].connected)
                            Text(
                              'Connected',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.accentText(isDark),
                              ),
                            )
                          else
                            FilledButton(
                              onPressed: nearbyDevices[i].connecting
                                  ? null
                                  : () => c.signaling.nearby
                                      .connectToDiscovered(nearbyDevices[i]),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                              ),
                              child: Text(
                                nearbyDevices[i].connecting
                                    ? 'Pairing…'
                                    : 'Connect',
                              ),
                            ),
                        ],
                      ),
                    ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],

        // Primary Send Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Send any file',
                  style: AppTheme.headingStyle(context, fontSize: 15.5),
                ),
                const SizedBox(height: 2),
                Text(
                  'Photos, videos, APKs, ZIPs & documents of any size',
                  style: TextStyle(fontSize: 12.2, color: muted),
                ),
                const SizedBox(height: 12),
                if (c.peers.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: c.peers.containsKey(_targetPeerOrRoom)
                        ? _targetPeerOrRoom
                        : 'room',
                    dropdownColor: Theme.of(context).colorScheme.surface,
                    style: Theme.of(context).textTheme.bodyMedium,
                    decoration: const InputDecoration(labelText: 'Recipient'),
                    items: [
                      DropdownMenuItem(
                        value: 'room',
                        child: Text('Everyone in Room (${c.peers.length})'),
                      ),
                      ...c.peers.values.map((peer) => DropdownMenuItem(
                            value: peer.id,
                            child: Text('${peer.name} (${peer.via.join(', ')})'),
                          )),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _targetPeerOrRoom = v);
                    },
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.inputDark : AppTheme.inputLight,
                      borderRadius:
                          BorderRadius.circular(AppTheme.radiusControl),
                      border: Border.all(color: hairline),
                    ),
                    child: Text(
                      'Waiting for at least 1 connected peer before sending.',
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _pickAnyFiles,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('Pick Files or APKs'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickMedia(video: false),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                        ),
                        icon: const Icon(Icons.photo_library_outlined, size: 17),
                        label: const Text('Gallery Photo'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickMedia(video: true),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                        ),
                        icon: const Icon(Icons.video_file_outlined, size: 17),
                        label: const Text('Large Video'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickFolderZip,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                        ),
                        icon: const Icon(Icons.folder_zip_outlined, size: 17),
                        label: const Text('Folder → .zip'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickMultiZip,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(42),
                        ),
                        icon: const Icon(Icons.archive_outlined, size: 17),
                        label: const Text('Files → .zip'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Incoming Large File Prompts (>10 MB)
        if (c.incomingFileOffers.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Incoming requests',
            style: AppTheme.headingStyle(context, fontSize: 14.5),
          ),
          const SizedBox(height: 8),
          ...c.incomingFileOffers.map((offer) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${offer.peerName} wants to send ${offer.fileName}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        offer.existingPartialBytes > 0
                            ? '${AppTheme.formatBytes(offer.size)} · Cached ${AppTheme.formatBytes(offer.existingPartialBytes)} ready to resume'
                            : '${AppTheme.formatBytes(offer.size)} · Streams directly to device',
                        style: AppTheme.monoStyle(
                          context,
                          fontSize: 11.5,
                          color: offer.existingPartialBytes > 0
                              ? AppTheme.accentText(isDark)
                              : muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilledButton.icon(
                            onPressed: () => c.acceptIncomingFileOffer(offer),
                            icon: Icon(
                              offer.existingPartialBytes > 0
                                  ? Icons.play_arrow_rounded
                                  : Icons.download_rounded,
                              size: 17,
                            ),
                            label: Text(
                              offer.existingPartialBytes > 0
                                  ? 'Resume (${AppTheme.formatBytes(offer.existingPartialBytes)})'
                                  : 'Accept & Save',
                            ),
                          ),
                          if (offer.existingPartialBytes > 0)
                            OutlinedButton(
                              onPressed: () => c.acceptIncomingFileOffer(
                                offer,
                                resumeFromCache: false,
                              ),
                              child: const Text('Start over'),
                            ),
                          TextButton(
                            onPressed: () => c.declineIncomingFileOffer(offer),
                            child: const Text('Decline'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        ],

        // Live & Recent Transfers Queue
        if (transferList.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(
            'Transfers',
            style: AppTheme.headingStyle(context, fontSize: 14.5),
          ),
          const SizedBox(height: 8),
          ...transferList.map((t) {
            final isDone = t.status == TransferStatus.completed;
            final isFailed = t.status == TransferStatus.failed;
            final isApk = t.fileName.toLowerCase().endsWith('.apk');
            final isSaved =
                t.localPath != null && c.savedToDevicePaths.contains(t.localPath!);

            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          t.direction == TransferDirection.sending
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 16,
                          color: isFailed
                              ? AppTheme.danger
                              : (isDone
                                  ? AppTheme.accentText(isDark)
                                  : muted),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _statusLabel(t.status),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: isFailed
                                ? AppTheme.danger
                                : (isDone
                                    ? AppTheme.accentText(isDark)
                                    : muted),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: t.progress,
                        minHeight: 4,
                        color: isFailed ? AppTheme.danger : AppTheme.accent,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${AppTheme.formatBytes(t.transferredBytes)} / ${AppTheme.formatBytes(t.totalBytes)}'
                            '${t.speedBps > 0 ? ' · ${AppTheme.formatBytes(t.speedBps.round())}/s' : ''}'
                            '${t.eta != null ? ' · ~${t.eta!.inSeconds}s' : ''}',
                            style: AppTheme.monoStyle(
                              context,
                              fontSize: 11.2,
                              color: muted,
                            ),
                          ),
                        ),
                        if (isDone && t.localPath != null) ...[
                          if (t.direction == TransferDirection.receiving)
                            TextButton.icon(
                              onPressed: () => c.saveReceivedFileToDevice(
                                t.localPath!,
                                fileName: t.fileName,
                                mimeType: t.mimeType,
                              ),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: Icon(
                                isSaved
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.download_rounded,
                                size: 15,
                              ),
                              label: Text(isSaved ? 'Saved' : 'Save'),
                            ),
                          TextButton(
                            onPressed: () => c.openReceivedFile(
                              t.localPath!,
                              fileName: t.fileName,
                              mimeType: t.mimeType,
                            ),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            child: Text(isApk ? 'Install' : 'Open'),
                          ),
                        ],
                        if (isFailed && t.canResume)
                          TextButton.icon(
                            onPressed: () => c.resumeFailedTransfer(t),
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.accentText(isDark),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded, size: 16),
                            label: const Text('Resume'),
                          ),
                        if (t.status == TransferStatus.transferring ||
                            (t.status == TransferStatus.pendingOffer &&
                                t.direction == TransferDirection.sending))
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.danger,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => c.cancelFileTransfer(t),
                            child: const Text('Cancel'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],

        // Received Files Vault
        if (c.receivedFilePaths.isNotEmpty) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Received on device',
                  style: AppTheme.headingStyle(context, fontSize: 14.5),
                ),
              ),
              if (c.receivedFilePaths
                  .any((fp) => !c.savedToDevicePaths.contains(fp)))
                TextButton.icon(
                  onPressed: c.saveAllReceivedFilesToDevice,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.download_rounded, size: 16),
                  label: const Text('Save all'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Card(
            child: Column(
              children: [
                for (var i = 0;
                    i < c.receivedFilePaths.take(12).length;
                    i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: hairline),
                  Builder(builder: (_) {
                    final fp = c.receivedFilePaths[i];
                    final name = c.cleanReceivedFileName(fp);
                    final mime = c.inferMimeType(name);
                    final isApk = name.toLowerCase().endsWith('.apk');
                    final isSaved = c.savedToDevicePaths.contains(fp);

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: isApk
                                  ? AppTheme.accent.withValues(alpha: 0.12)
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.05)
                                      : Colors.black.withValues(alpha: 0.04)),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              _iconForFile(name, mime),
                              size: 18,
                              color: isApk
                                  ? AppTheme.accentText(isDark)
                                  : muted,
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13.2,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  isSaved
                                      ? 'Saved to Downloads/P2P Room'
                                      : 'Tap Save for Downloads',
                                  style: TextStyle(fontSize: 11.5, color: muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Save to Downloads',
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            icon: Icon(
                              isSaved
                                  ? Icons.download_done_rounded
                                  : Icons.download_rounded,
                              size: 19,
                              color:
                                  isSaved ? AppTheme.accentText(isDark) : null,
                            ),
                            onPressed: () => c.saveReceivedFileToDevice(
                              fp,
                              fileName: name,
                              mimeType: mime,
                            ),
                          ),
                          IconButton(
                            tooltip: isApk ? 'Install APK' : 'Open in default viewer',
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            icon: Icon(
                              isApk
                                  ? Icons.install_mobile_rounded
                                  : Icons.open_in_new_rounded,
                              size: 18,
                            ),
                            onPressed: () => c.openReceivedFile(
                              fp,
                              fileName: name,
                              mimeType: mime,
                            ),
                          ),
                          if (!isApk)
                            IconButton(
                              tooltip: 'Choose app to open',
                              constraints: const BoxConstraints(
                                minWidth: 36,
                                minHeight: 40,
                              ),
                              icon: const Icon(Icons.apps_rounded, size: 17),
                              onPressed: () => c.openReceivedFile(
                                fp,
                                fileName: name,
                                mimeType: mime,
                                chooseApp: true,
                              ),
                            ),
                          IconButton(
                            tooltip: 'Share',
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            icon: const Icon(Icons.share_outlined, size: 18),
                            onPressed: () => Share.shareXFiles([
                              XFile(fp, name: name, mimeType: mime),
                            ]),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}
