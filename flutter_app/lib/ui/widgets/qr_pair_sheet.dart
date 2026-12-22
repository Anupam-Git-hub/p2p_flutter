import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../services/app_controller.dart';
import '../../services/crypto_service.dart';
import '../theme/app_theme.dart';

class QrPairSheet extends StatefulWidget {
  final AppController controller;
  const QrPairSheet({super.key, required this.controller});

  @override
  State<QrPairSheet> createState() => _QrPairSheetState();
}

class _QrPairSheetState extends State<QrPairSheet> {
  final _pasteCtrl = TextEditingController();
  String? _generatedCode;
  String? _pendingPeerId;
  bool _scanning = false;
  bool _busy = false;
  bool _cameraPermDeniedPermanent = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    final incoming = widget.controller.pendingManualSignalFromLink;
    if (incoming != null && incoming.isNotEmpty) {
      _pasteCtrl.text = incoming;
      widget.controller.pendingManualSignalFromLink = null;
    }
  }

  @override
  void dispose() {
    _pasteCtrl.dispose();
    super.dispose();
  }

  Future<void> _createOfferQr() async {
    setState(() {
      _busy = true;
      _status = 'Gathering ICE candidates...';
    });
    try {
      final targetId = 'manual_${const Uuid().v4().substring(0, 6)}';
      _pendingPeerId = targetId;
      final sdp = await widget.controller.webrtc.createManualOffer(targetId);
      final packed = CryptoService.encodeManualSignal({
        't': 'o',
        'i': widget.controller.myPeerId,
        'n': widget.controller.displayName,
        's': sdp['sdp'],
      });
      if (!mounted) return;
      setState(() {
        _generatedCode = packed;
        _busy = false;
        _status = 'Share this QR or code with your peer, then scan/paste their Answer.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Could not create offer QR: $e';
      });
    }
  }

  Future<void> _processPastedOrScanned(String raw) async {
    final parsed = CryptoService.decodeManualSignal(raw);
    if (parsed == null) {
      setState(() => _status = 'Invalid invite/answer code.');
      return;
    }

    final type = parsed['t'];
    final peerId = (parsed['i'] as String?) ?? 'manual_peer';
    final name = (parsed['n'] as String?) ?? 'Manual Peer';
    final sdpText = parsed['s'] as String?;
    if (sdpText == null) {
      setState(() => _status = 'Code is missing SDP data.');
      return;
    }

    setState(() {
      _busy = true;
      _scanning = false;
    });

    try {
      if (type == 'o') {
        widget.controller.registerManualPeer(peerId: peerId, name: name);
        final answerSdp = await widget.controller.webrtc
            .acceptManualOfferAndCreateAnswer(peerId, {'sdp': sdpText, 'type': 'offer'});
        final packedAnswer = CryptoService.encodeManualSignal({
          't': 'a',
          'i': widget.controller.myPeerId,
          'n': widget.controller.displayName,
          's': answerSdp['sdp'],
        });
        if (!mounted) return;
        setState(() {
          _generatedCode = packedAnswer;
          _busy = false;
          _status = 'Answer generated! Have the initiator scan or paste this Answer.';
        });
      } else if (type == 'a') {
        final targetId = _pendingPeerId ?? peerId;
        widget.controller.registerManualPeer(
          peerId: targetId,
          name: name,
          replaceTempId: _pendingPeerId != null && _pendingPeerId != targetId
              ? _pendingPeerId
              : null,
        );
        await widget.controller.webrtc.applyManualAnswer(
          targetId,
          {'sdp': sdpText, 'type': 'answer'},
        );
        if (!mounted) return;
        setState(() {
          _busy = false;
          _status = 'Answer applied! P2P connection opening...';
        });
      } else {
        if (mounted) {
          setState(() {
            _busy = false;
            _status = 'Unrecognized QR signal format.';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = 'Could not apply code: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      expand: false,
      builder: (ctx, scroll) => Padding(
        padding: const EdgeInsets.all(20),
        child: ListView(
          controller: scroll,
          children: [
            Row(
              children: [
                const Icon(Icons.qr_code_2, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Manual QR / Code Pairing (No Server)',
                    style: AppTheme.headingStyle(context, fontSize: 17),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '100% compatible with the P2P Room web HTML z./r. QR codes.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _createOfferQr,
                    icon: const Icon(Icons.qr_code),
                    label: const Text('Create Offer QR'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (_scanning) {
                        setState(() => _scanning = false);
                        return;
                      }
                      final perm = await Permission.camera.request();
                      if (!perm.isGranted) {
                        if (perm.isPermanentlyDenied) {
                          widget.controller.showPermissionSettingsPrompt(
                            'Camera permission is permanently denied. Enable it in Settings to scan QR codes.',
                          );
                        }
                        if (mounted) {
                          setState(() {
                            _cameraPermDeniedPermanent =
                                perm.isPermanentlyDenied;
                            _status = perm.isPermanentlyDenied
                                ? 'Camera permission is permanently denied. Enable Camera access in App Settings.'
                                : 'Camera permission is required to scan QR codes.';
                          });
                        }
                        return;
                      }
                      if (mounted) {
                        setState(() {
                          _cameraPermDeniedPermanent = false;
                          _scanning = true;
                        });
                      }
                    },
                    icon: Icon(_scanning ? Icons.stop : Icons.qr_code_scanner),
                    label: Text(_scanning ? 'Close Scanner' : 'Scan Peer QR'),
                  ),
                ),
              ],
            ),
            if (_scanning) ...[
              const SizedBox(height: 14),
              SizedBox(
                height: 240,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                  child: MobileScanner(
                    errorBuilder: (_, error, __) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Camera unavailable: ${error.errorCode.name}',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    onDetect: (capture) {
                      if (_busy || !_scanning) return;
                      final code = capture.barcodes.firstOrNull?.rawValue;
                      if (code != null && code.isNotEmpty) {
                        _processPastedOrScanned(code);
                      }
                    },
                  ),
                ),
              ),
            ],
            if (_generatedCode != null) ...[
              const SizedBox(height: 16),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppTheme.radiusCard),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: QrImageView(
                    data: _generatedCode!,
                    size: 210,
                    backgroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _generatedCode!));
                  widget.controller.showToast('Copied compressed signal code.');
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy Invite / Answer Code'),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _pasteCtrl,
              maxLines: 3,
              style: AppTheme.monoStyle(context, fontSize: 12.5),
              decoration: const InputDecoration(
                labelText: 'Paste Offer or Answer code / URL',
                hintText: 'z.eJw... or #offer=z...',
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () => _processPastedOrScanned(_pasteCtrl.text),
              child: const Text('Apply Pasted Code'),
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(_status, style: const TextStyle(fontWeight: FontWeight.w500)),
              if (_cameraPermDeniedPermanent) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.controller.openDeviceAppSettings();
                  },
                  icon: const Icon(Icons.settings_outlined, size: 17),
                  label: const Text('Open App Settings'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
