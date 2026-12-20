import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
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

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final isNearby = c.signalingMode == SignalingMode.nearby;
    final nearbyDevices = c.signaling.nearby.discovered.values.toList();
    final transferList = c.transfers.values.toList().reversed.toList();
    if (_targetPeerOrRoom != 'room' && !c.peers.containsKey(_targetPeerOrRoom)) {
      _targetPeerOrRoom = 'room';
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Glassy Transport Banner
        GlassSurface(
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
          padding: const EdgeInsets.all(14),
          tint: (isNearby ? AppTheme.info : AppTheme.accent)
              .withValues(alpha: 0.09),
          borderColor: (isNearby ? AppTheme.info : AppTheme.accent)
              .withValues(alpha: 0.28),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: (isNearby ? AppTheme.info : AppTheme.accent)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isNearby
                      ? Icons.bluetooth_connected_rounded
                      : Icons.cloud_done_outlined,
                  color: isNearby ? AppTheme.info : AppTheme.accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isNearby
                          ? 'Offline Nearby Active'
                          : 'Encrypted P2P File Stream',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isNearby
                          ? 'Bluetooth · Wi-Fi Direct · Hotspot · Streams directly to disk'
                          : 'Zero-server binary stream · Auto ≤10 MB · Prompt >10 MB',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Nearby Radar (when in Nearby mode)
        if (isNearby) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.radar, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Nearby Devices (Bluetooth / Wi-Fi / Hotspot)',
                          style: AppTheme.headingStyle(context, fontSize: 14.5),
                        ),
                      ),
                      Text(
                        '${nearbyDevices.length} found',
                        style: AppTheme.monoStyle(
                          context,
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (nearbyDevices.isEmpty)
                    Text(
                      'Scanning nearby phones over Bluetooth, Wi-Fi Direct & Mobile Hotspot... Make sure the other phone also opens Nearby mode.',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    ...nearbyDevices.map((dev) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor:
                                AppTheme.accent.withValues(alpha: 0.14),
                            foregroundColor:
                                Theme.of(context).colorScheme.onSurface,
                            child: Icon(dev.isLanPeer
                                ? Icons.wifi
                                : Icons.bluetooth),
                          ),
                          title: Text(dev.displayName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(dev.mediumLabel),
                          trailing: dev.connected
                              ? const Chip(label: Text('Connected'))
                              : FilledButton(
                                  onPressed: dev.connecting
                                      ? null
                                      : () => c.signaling.nearby
                                          .connectToDiscovered(dev),
                                  child: Text(
                                      dev.connecting ? 'Pairing...' : 'Connect'),
                                ),
                        )),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],

        // Send File Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Send Any File (Photos, Videos, APKs, ZIPs — Any Size)',
                  style: AppTheme.headingStyle(context, fontSize: 15),
                ),
                const SizedBox(height: 10),
                if (c.peers.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: c.peers.containsKey(_targetPeerOrRoom)
                        ? _targetPeerOrRoom
                        : 'room',
                    dropdownColor: Theme.of(context).colorScheme.surface,
                    style: Theme.of(context).textTheme.bodyMedium,
                    decoration: const InputDecoration(labelText: 'Send To'),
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
                  Text(
                    'Waiting for at least 1 connected peer before sending.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _pickAnyFiles,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Pick Any File(s)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _pickMedia(video: false),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Gallery Photo'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _pickMedia(video: true),
                      icon: const Icon(Icons.video_file_outlined),
                      label: const Text('Large Video'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Incoming Large File Prompts (>10 MB)
        if (c.incomingFileOffers.isNotEmpty) ...[
          const SizedBox(height: 14),
          ...c.incomingFileOffers.map((offer) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${offer.peerName} wants to send ${offer.fileName}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Size: ${AppTheme.formatBytes(offer.size)} · Streams directly to disk',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          FilledButton.icon(
                            onPressed: () => c.acceptIncomingFileOffer(offer),
                            icon: const Icon(Icons.download),
                            label: const Text('Accept & Save'),
                          ),
                          const SizedBox(width: 10),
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

        // Live Transfers Queue
        if (transferList.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Active & Recent Transfers',
            style: AppTheme.headingStyle(context, fontSize: 15),
          ),
          const SizedBox(height: 8),
          ...transferList.map((t) => Card(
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
                                ? Icons.upload_rounded
                                : Icons.download_rounded,
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              t.fileName,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(t.status.name,
                              style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: t.progress),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${AppTheme.formatBytes(t.transferredBytes)} / ${AppTheme.formatBytes(t.totalBytes)}'
                              '${t.speedBps > 0 ? ' · ${AppTheme.formatBytes(t.speedBps.round())}/s' : ''}'
                              '${t.eta != null ? ' · ~${t.eta!.inSeconds}s' : ''}',
                              style: AppTheme.monoStyle(
                                context,
                                fontSize: 11.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (t.status == TransferStatus.completed &&
                              t.localPath != null)
                            TextButton(
                              onPressed: () => OpenFilex.open(t.localPath!),
                              child: const Text('Open'),
                            ),
                          if (t.status == TransferStatus.transferring ||
                              (t.status == TransferStatus.pendingOffer &&
                                  t.direction == TransferDirection.sending))
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: AppTheme.danger,
                              ),
                              onPressed: () => c.cancelFileTransfer(t),
                              child: const Text('Cancel'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
        ],

        // Received Files Vault
        if (c.receivedFilePaths.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Received Files on Device',
            style: AppTheme.headingStyle(context, fontSize: 15),
          ),
          const SizedBox(height: 8),
          ...c.receivedFilePaths.take(12).map((fp) {
            final name = p.basename(fp);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: Text(name, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () => OpenFilex.open(fp),
                    ),
                    IconButton(
                      icon: const Icon(Icons.share),
                      onPressed: () => Share.shareXFiles([XFile(fp)]),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }
}
