import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../../models/p2p_models.dart';
import '../../services/app_controller.dart';

class CallTab extends StatefulWidget {
  final AppController controller;
  const CallTab({super.key, required this.controller});

  @override
  State<CallTab> createState() => _CallTabState();
}

class _CallTabState extends State<CallTab> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final Map<String, RTCVideoRenderer> _remoteRenderers = {};
  bool _speakerOn = true;

  @override
  void initState() {
    super.initState();
    _initRenderers();
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    _syncStreams();
  }

  Future<void> _syncStreams() async {
    bool changed = false;
    final activeLocal = widget.controller.webrtc.isScreenSharing
        ? widget.controller.webrtc.screenStream
        : widget.controller.webrtc.localStream;
    if (_localRenderer.srcObject != activeLocal) {
      _localRenderer.srcObject = activeLocal;
      changed = true;
    }

    final streams = widget.controller.webrtc.remoteStreams;
    for (final pid in _remoteRenderers.keys.toList()) {
      if (!streams.containsKey(pid)) {
        await _remoteRenderers[pid]?.dispose();
        _remoteRenderers.remove(pid);
        changed = true;
      }
    }
    for (final entry in streams.entries) {
      var r = _remoteRenderers[entry.key];
      if (r == null) {
        r = RTCVideoRenderer();
        await r.initialize();
        _remoteRenderers[entry.key] = r;
        changed = true;
      }
      if (r.srcObject != entry.value) {
        r.srcObject = entry.value;
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant CallTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncStreams();
  }

  @override
  void dispose() {
    _localRenderer.dispose();
    for (final r in _remoteRenderers.values) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final remoteEntries = _remoteRenderers.entries.toList();

    if (!c.inCall) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_outlined, size: 56),
              const SizedBox(height: 12),
              const Text(
                'WebRTC Audio & Video Call Studio',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                c.peers.isEmpty
                    ? 'Connect at least 1 peer (Internet, Wi-Fi LAN, or QR) to start a call.'
                    : '${c.peers.length} peer(s) ready in room.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: c.peers.isEmpty
                        ? null
                        : () => c.startCall(video: true).then((_) => _syncStreams()),
                    icon: const Icon(Icons.videocam),
                    label: const Text('Start Video Call'),
                  ),
                  OutlinedButton.icon(
                    onPressed: c.peers.isEmpty
                        ? null
                        : () => c.startCall(video: false).then((_) => _syncStreams()),
                    icon: const Icon(Icons.call),
                    label: const Text('Voice Call'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        // Top Quality + Android PiP Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              DropdownButton<VideoQualityPreset>(
                value: c.videoQuality,
                items: VideoQualityPreset.values
                    .map((q) => DropdownMenuItem(value: q, child: Text(q.label)))
                    .toList(),
                onChanged: (q) {
                  if (q != null) c.setQuality(q);
                },
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: c.enterAndroidPip,
                icon: const Icon(Icons.picture_in_picture_alt, size: 18),
                label: const Text('PiP'),
              ),
            ],
          ),
        ),

        // Video Grid + Self Preview
        Expanded(
          child: Stack(
            children: [
              if (remoteEntries.isEmpty)
                const Center(
                  child: Text('Waiting for peer video/audio stream...'),
                )
              else
                GridView.builder(
                  padding: const EdgeInsets.all(10),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: remoteEntries.length == 1 ? 1 : 2,
                    childAspectRatio: 0.78,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: remoteEntries.length,
                  itemBuilder: (ctx, i) {
                    final e = remoteEntries[i];
                    final pName = c.peers[e.key]?.name ?? 'Peer';
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            color: Colors.black,
                            child: RTCVideoView(
                              e.value,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                            ),
                          ),
                          Positioned(
                            left: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                pName,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),

              // Floating local preview
              if (c.callWithVideo || c.webrtc.isScreenSharing)
                Positioned(
                  right: 14,
                  bottom: 14,
                  width: 110,
                  height: 155,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        border: Border.all(color: Colors.white30),
                      ),
                      child: RTCVideoView(
                        _localRenderer,
                        mirror: !c.webrtc.isScreenSharing,
                        objectFit:
                            RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Call Controls Bar
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                IconButton.filledTonal(
                  onPressed: c.toggleMic,
                  icon: Icon(c.webrtc.micMuted ? Icons.mic_off : Icons.mic),
                ),
                IconButton.filledTonal(
                  onPressed: c.toggleCam,
                  icon: Icon(
                      c.webrtc.camMuted ? Icons.videocam_off : Icons.videocam),
                ),
                IconButton.filledTonal(
                  onPressed: c.webrtc.switchCamera,
                  icon: const Icon(Icons.cameraswitch),
                ),
                IconButton.filledTonal(
                  onPressed: () async {
                    _speakerOn = !_speakerOn;
                    await Helper.setSpeakerphoneOn(_speakerOn);
                    setState(() {});
                  },
                  icon: Icon(_speakerOn ? Icons.volume_up : Icons.hearing),
                ),
                IconButton.filledTonal(
                  onPressed: () => c.toggleScreenShare().then((_) => _syncStreams()),
                  icon: Icon(
                    c.webrtc.isScreenSharing
                        ? Icons.stop_screen_share
                        : Icons.screen_share,
                  ),
                ),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () => c.endCall(notifyPeers: true),
                  icon: const Icon(Icons.call_end, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
