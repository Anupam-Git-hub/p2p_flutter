import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/p2p_models.dart';

class _RtcPeerSession {
  final String peerId;
  final RTCPeerConnection pc;
  RTCDataChannel? chatDc;
  RTCDataChannel? fileDc;
  bool makingOffer = false;
  bool needsNegotiation = false;
  bool ignoreOffer = false;
  bool isSettingRemoteAnswerPending = false;
  int iceRestartAttempts = 0;
  DateTime? lastIceRestartAt;
  String? videoSenderId;
  final List<RTCIceCandidate> pendingIce = [];

  _RtcPeerSession(this.peerId, this.pc);
}

class _OutgoingStreamState {
  final String transferId;
  final String peerId;
  final String filePath;
  final String fileName;
  final int totalBytes;
  int sentBytes = 0;
  int ackedBytes = 0;
  bool aborted = false;
  String? cancelReason;
  Completer<void>? ackCompleter;
  Completer<bool>? doneCompleter;

  _OutgoingStreamState({
    required this.transferId,
    required this.peerId,
    required this.filePath,
    required this.fileName,
    required this.totalBytes,
  });
}

class _IncomingStreamState {
  final String transferId;
  final String peerId;
  final int streamId;
  final String fileName;
  final String mimeType;
  final String thread;
  final int totalBytes;
  final bool inline;
  final File partialFile;
  final File manifestFile;
  final File targetFile;
  final IOSink sink;
  int receivedBytes = 0;
  int unackedBytes = 0;
  int lastSpeedBytes = 0;
  DateTime lastSpeedAt = DateTime.now();
  bool aborted = false;

  _IncomingStreamState({
    required this.transferId,
    required this.peerId,
    required this.streamId,
    required this.fileName,
    required this.mimeType,
    required this.thread,
    required this.totalBytes,
    required this.inline,
    required this.partialFile,
    required this.manifestFile,
    required this.targetFile,
    required this.sink,
  });
}

/// Manages WebRTC PeerConnections, media streams, screen sharing,
/// and disk-streamed dual ('chat' JSON + 'file' binary) DataChannels.
class WebRtcService {
  static const int inlineMaxBytes = 10 * 1024 * 1024; // 10 MB matching HTML
  static const int binChunkBytes = 60 * 1024; // 60 KB chunks (safe for SCTP 64 KB cap)
  static const int diskReadBufferBytes = 512 * 1024; // 512 KB reusable disk read buffer
  static const int ackStepBytes = 1024 * 1024; // 1 MB ack
  static const int maxUnackedWindow = 4 * 1024 * 1024; // 4 MB default/receive window
  static const int _minSafeWindowBytes = 1024 * 1024; // 1 MB floor
  static const int _maxSafeWindowBytes = 8 * 1024 * 1024; // 8 MB RAM-safe cap
  static const int _dcHighWaterBytes = 2 * 1024 * 1024; // 2 MB native queue cap
  static const int _dcLowWaterBytes = 512 * 1024; // 512 KB resume target

  static const Map<String, dynamic> _iceConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
      {'urls': 'stun:stun2.l.google.com:19302'},
      {'urls': 'stun:stun.cloudflare.com:3478'},
    ],
    'iceCandidatePoolSize': 4,
    'iceTransportPolicy': 'all', // Dual-stack IPv4 + IPv6 direct candidates
    'sdpSemantics': 'unified-plan',
  };

  String myPeerId = '';
  final Map<String, _RtcPeerSession> _sessions = {};
  final Map<String, MediaStream> remoteStreams = {};

  MediaStream? localStream;
  MediaStream? screenStream;
  bool micMuted = false;
  bool camMuted = false;
  bool isScreenSharing = false;
  bool _screenShareInFlight = false;
  String? lastScreenShareError;

  int _nextStreamId = 1;
  final Map<String, Completer<int?>> _pendingBinReady = {};
  final Map<String, int> _pendingBinWindow = {};
  final Map<String, _OutgoingStreamState> _outgoingTransfers = {};
  final Map<String, _IncomingStreamState> _incomingByStreamKey = {}; // peerId:streamId
  final Map<String, _IncomingStreamState> _incomingByTransferKey = {}; // peerId:transferId

  Timer? _dcPingTimer;
  final Map<String, _JsonChunkState> _incomingJsonChunks = {};
  final Map<String, Future<void>> _ensureInFlight = {};
  final Map<String, Future<void>> _signalQueues = {};

  VideoQualityPreset _activeQuality = VideoQualityPreset.auto;
  final Map<String, ({int outBytes, int inBytes, DateTime at})> _peerByteSamples = {};
  Future<void> Function()? onResetAudioMode;

  Future<void> Function(String peerId, Map<String, dynamic> signal)? onSendSignal;
  void Function(String peerId, String state)? onPeerConnectionState;
  void Function(String peerId, bool open)? onDataChannelState;
  void Function(String peerId, int rttMs)? onPeerLatency;
  void Function(String peerId, String? ipFamily, String? candidateType)? onPeerRouteInfo;
  void Function(String peerId, Map<String, dynamic> json)? onChatChannelJson;
  void Function(String peerId, MediaStream? stream)? onRemoteStreamChanged;
  void Function()? onLocalMediaChanged;
  void Function()? onScreenShareEnded;
  void Function(
    String transferId,
    String peerId,
    String fileName,
    String mimeType,
    String thread,
    int received,
    int total,
    double speedBps,
    bool isIncoming,
    bool completed,
    String? savedPath,
    String? error,
  )? onTransferProgress;

  bool isPeerDataOpen(String peerId) =>
      _sessions[peerId]?.chatDc?.state == RTCDataChannelState.RTCDataChannelOpen;

  bool isPeerFileDataOpen(String peerId) =>
      _sessions[peerId]?.fileDc?.state == RTCDataChannelState.RTCDataChannelOpen;

  Future<void> ensurePeerConnection(
    String peerId, {
    required bool initiator,
  }) async {
    if (_sessions.containsKey(peerId)) return;
    final pending = _ensureInFlight[peerId];
    if (pending != null) {
      await pending;
      return;
    }

    final future = _createPeerSession(peerId, initiator: initiator);
    _ensureInFlight[peerId] = future;
    try {
      await future;
    } finally {
      _ensureInFlight.remove(peerId);
    }
  }

  Future<void> _createPeerSession(
    String peerId, {
    required bool initiator,
  }) async {
    if (_sessions.containsKey(peerId)) return;

    final pc = await createPeerConnection(_iceConfig);
    final session = _RtcPeerSession(peerId, pc);
    _sessions[peerId] = session;

    // Attach active call tracks if a call is already in progress.
    // During screen sharing, preserve local mic audio alongside the screen video track.
    if (isScreenSharing && screenStream != null) {
      for (final track in screenStream!.getVideoTracks()) {
        await pc.addTrack(track, screenStream!);
      }
      if (localStream != null) {
        for (final track in localStream!.getAudioTracks()) {
          await pc.addTrack(track, localStream!);
        }
      }
    } else if (localStream != null) {
      for (final track in localStream!.getTracks()) {
        await pc.addTrack(track, localStream!);
      }
    }

    pc.onIceCandidate = (cand) {
      final raw = cand.candidate;
      if (raw == null || raw.isEmpty) return;
      onSendSignal?.call(peerId, {
        'type': 'candidate',
        'candidate': cand.toMap(),
      });
    };

    void maybeAutoIceRestart() {
      final isInitiator = myPeerId.compareTo(peerId) > 0;
      if (!isInitiator || session.iceRestartAttempts >= 2) return;
      final now = DateTime.now();
      if (session.lastIceRestartAt != null &&
          now.difference(session.lastIceRestartAt!).inSeconds < 4) {
        return;
      }
      session.lastIceRestartAt = now;
      session.iceRestartAttempts += 1;
      unawaited(_negotiateWithPeer(session, iceRestart: true));
    }

    pc.onIceConnectionState = (state) {
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        session.iceRestartAttempts = 0;
        session.lastIceRestartAt = null;
        unawaited(inspectPeerRoute(peerId));
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        maybeAutoIceRestart();
      }
    };

    pc.onConnectionState = (state) {
      final label =
          state.name.replaceFirst('RTCPeerConnectionState', '').toLowerCase();
      onPeerConnectionState?.call(peerId, label);
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        session.iceRestartAttempts = 0;
        session.lastIceRestartAt = null;
        unawaited(inspectPeerRoute(peerId));
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        maybeAutoIceRestart();
      }
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        remoteStreams[peerId] = event.streams.first;
        onRemoteStreamChanged?.call(peerId, event.streams.first);
      } else {
        onRemoteStreamChanged?.call(peerId, remoteStreams[peerId]);
      }
    };

    pc.onRemoveStream = (_) {
      remoteStreams.remove(peerId);
      onRemoteStreamChanged?.call(peerId, null);
    };

    pc.onDataChannel = (dc) {
      _wireDataChannel(session, dc);
    };

    if (initiator) {
      final chatDc = await pc.createDataChannel(
        'chat',
        RTCDataChannelInit()..ordered = true,
      );
      _wireDataChannel(session, chatDc);

      final fileDc = await pc.createDataChannel(
        'file',
        RTCDataChannelInit()..ordered = true,
      );
      _wireDataChannel(session, fileDc);
    }

    pc.onRenegotiationNeeded = () async {
      await _negotiateWithPeer(session);
    };

    if (initiator) {
      await _negotiateWithPeer(session);
    }
  }

  void _ensurePingTimer() {
    if (_dcPingTimer != null) return;
    _dcPingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final s in _sessions.values.toList()) {
        if (s.chatDc?.state == RTCDataChannelState.RTCDataChannelOpen) {
          sendChatJson(s.peerId, {'type': 'ping', 't': now});
          unawaited(inspectPeerRoute(s.peerId));
        }
      }
    });
  }

  /// Reads WebRTC stats to detect whether the active direct path uses IPv6 or IPv4.
  Future<void> inspectPeerRoute(String peerId) async {
    final session = _sessions[peerId];
    if (session == null) return;
    try {
      final reports = await session.pc.getStats();
      String? remoteCandId;
      String? localCandId;
      for (final r in reports) {
        if (r.type == 'candidate-pair') {
          final v = r.values;
          final state = v['state'];
          final nominated = v['nominated'] == true;
          if (state == 'succeeded' || nominated) {
            remoteCandId = v['remoteCandidateId'] as String?;
            localCandId = v['localCandidateId'] as String?;
            if (nominated) break;
          }
        }
      }
      if (remoteCandId == null && localCandId == null) return;

      String? addr;
      String? candType;
      for (final r in reports) {
        if (r.id == localCandId && r.type == 'local-candidate') {
          candType ??= r.values['candidateType'] as String?;
          addr ??= (r.values['address'] ?? r.values['ip']) as String?;
        }
        if (r.id == remoteCandId && r.type == 'remote-candidate') {
          addr ??= (r.values['address'] ?? r.values['ip']) as String?;
          candType ??= r.values['candidateType'] as String?;
        }
      }
      if (addr != null || candType != null) {
        final family = addr == null
            ? null
            : (addr.contains(':') ? 'IPv6' : 'IPv4');
        onPeerRouteInfo?.call(peerId, family, candType);
      }
    } catch (_) {}
  }

  Future<CallStatsSnapshot?> collectCallStats() async {
    if (_sessions.isEmpty) {
      _peerByteSamples.clear();
      return null;
    }
    final activeIds = _sessions.keys.toSet();
    _peerByteSamples.removeWhere((k, _) => !activeIds.contains(k));

    double totalOutKbps = 0;
    double totalInKbps = 0;
    double? bestRttMs;
    int totalLost = 0;
    int totalRecvPackets = 0;
    String resolution = '';
    String routeLabel = '';
    final now = DateTime.now();

    for (final session in _sessions.values.toList()) {
      try {
        int peerOutBytes = 0;
        int peerInBytes = 0;
        final reports = await session.pc.getStats();
        String? nominatedLocalId;
        for (final r in reports) {
          final v = r.values;
          if (r.type == 'outbound-rtp') {
            final b = (v['bytesSent'] as num?)?.toInt();
            if (b != null) peerOutBytes += b;
            if (v['kind'] == 'video' && resolution.isEmpty) {
              final w = (v['frameWidth'] as num?)?.toInt();
              final h = (v['frameHeight'] as num?)?.toInt();
              if (w != null && h != null && w > 0 && h > 0) {
                resolution = '${w}x$h';
              }
            }
          } else if (r.type == 'inbound-rtp') {
            final b = (v['bytesReceived'] as num?)?.toInt();
            if (b != null) peerInBytes += b;
            final lost = (v['packetsLost'] as num?)?.toInt() ?? 0;
            final recv = (v['packetsReceived'] as num?)?.toInt() ?? 0;
            if (lost > 0) totalLost += lost;
            if (recv > 0) totalRecvPackets += recv;
            if (v['kind'] == 'video' && resolution.isEmpty) {
              final w = (v['frameWidth'] as num?)?.toInt();
              final h = (v['frameHeight'] as num?)?.toInt();
              if (w != null && h != null && w > 0 && h > 0) {
                resolution = '${w}x$h';
              }
            }
          } else if (r.type == 'candidate-pair') {
            if (v['nominated'] == true || v['state'] == 'succeeded') {
              final rttSec = (v['currentRoundTripTime'] as num?)?.toDouble();
              if (rttSec != null && rttSec >= 0) {
                final ms = rttSec * 1000.0;
                if (bestRttMs == null || ms < bestRttMs) bestRttMs = ms;
              }
              nominatedLocalId ??= v['localCandidateId'] as String?;
            }
          } else if (r.type == 'remote-inbound-rtp') {
            final rttSec = (v['roundTripTime'] as num?)?.toDouble();
            if (rttSec != null && rttSec >= 0 && bestRttMs == null) {
              bestRttMs = rttSec * 1000.0;
            }
          }
        }
        final prev = _peerByteSamples[session.peerId];
        if (prev != null) {
          final dt = now.difference(prev.at).inMilliseconds / 1000.0;
          if (dt > 0.2) {
            if (peerOutBytes >= prev.outBytes) {
              totalOutKbps += ((peerOutBytes - prev.outBytes) * 8.0) / (dt * 1000.0);
            }
            if (peerInBytes >= prev.inBytes) {
              totalInKbps += ((peerInBytes - prev.inBytes) * 8.0) / (dt * 1000.0);
            }
          }
        }
        _peerByteSamples[session.peerId] = (
          outBytes: peerOutBytes,
          inBytes: peerInBytes,
          at: now,
        );
        if (nominatedLocalId != null && routeLabel.isEmpty) {
          for (final r in reports) {
            if (r.id == nominatedLocalId && r.type == 'local-candidate') {
              final cType = r.values['candidateType'] as String? ?? 'direct';
              final addr =
                  (r.values['address'] ?? r.values['ip']) as String? ?? '';
              final fam = addr.contains(':') ? 'IPv6' : 'IPv4';
              routeLabel = '$cType · $fam';
              break;
            }
          }
        }
      } catch (_) {}
    }

    final totalPkts = totalRecvPackets + totalLost;
    final lossPct = totalPkts > 0 ? (totalLost * 100.0) / totalPkts : 0.0;

    return CallStatsSnapshot(
      outKbps: totalOutKbps,
      inKbps: totalInKbps,
      rttMs: bestRttMs?.round() ?? 0,
      packetLossPct: lossPct.clamp(0.0, 100.0),
      resolution: resolution,
      routeLabel: routeLabel,
      updatedAt: now,
    );
  }

  void _sendDcCaps(String peerId) {
    sendChatJson(peerId, {
      'type': 'dc-caps',
      'rtcSignal': true,
      'binFile': true,
      'binV': 2,
      'gzip': false,
      'resume': true,
    });
  }

  void _wireDataChannel(_RtcPeerSession session, RTCDataChannel dc) {
    if (dc.label == 'file') {
      session.fileDc = dc;
      dc.onDataChannelState = (state) {
        if (state == RTCDataChannelState.RTCDataChannelOpen &&
            session.chatDc?.state == RTCDataChannelState.RTCDataChannelOpen) {
          _sendDcCaps(session.peerId);
        }
      };
      if (dc.state == RTCDataChannelState.RTCDataChannelOpen &&
          session.chatDc?.state == RTCDataChannelState.RTCDataChannelOpen) {
        _sendDcCaps(session.peerId);
      }
      dc.onMessage = (msg) {
        if (msg.isBinary) {
          _handleBinaryFileChunk(session.peerId, msg.binary);
        }
      };
      return;
    }

    session.chatDc = dc;
    dc.onDataChannelState = (state) {
      final isOpen = state == RTCDataChannelState.RTCDataChannelOpen;
      onDataChannelState?.call(session.peerId, isOpen);
      if (isOpen) {
        _ensurePingTimer();
        _sendDcCaps(session.peerId);
        sendChatJson(session.peerId, {
          'type': 'ping',
          't': DateTime.now().millisecondsSinceEpoch,
        });
      }
    };

    if (dc.state == RTCDataChannelState.RTCDataChannelOpen) {
      onDataChannelState?.call(session.peerId, true);
      _ensurePingTimer();
      _sendDcCaps(session.peerId);
    }

    dc.onMessage = (msg) {
      if (msg.isBinary) return;
      try {
        final decoded = jsonDecode(msg.text);
        if (decoded is Map<String, dynamic>) {
          _handleControlOrChatMessage(session.peerId, decoded);
        }
      } catch (_) {}
    };
  }

  void _handleControlOrChatMessage(String peerId, Map<String, dynamic> msg) {
    final type = msg['type'];
    if (type == 'ping') {
      if (msg['t'] != null) {
        sendChatJson(peerId, {'type': 'pong', 't': msg['t']});
      }
      return;
    }
    if (type == 'pong') {
      final t = (msg['t'] as num?)?.toInt();
      if (t != null) {
        final rtt = (DateTime.now().millisecondsSinceEpoch - t).clamp(0, 60000);
        onPeerLatency?.call(peerId, rtt);
      }
      return;
    }
    if (type == 'rtc-signal') {
      final inner = msg['payload'];
      if (inner is Map<String, dynamic>) {
        handleRemoteSignal(peerId, inner);
      }
      return;
    }
    if (type == 'file-start') {
      _handleJsonFileStart(peerId, msg);
      return;
    }
    if (type == 'file-chunk') {
      unawaited(_handleJsonFileChunk(peerId, msg));
      return;
    }
    if (type == 'file-bin-ready') {
      final tid = msg['transferId'] as String? ?? '';
      final sid = (msg['streamId'] as num?)?.toInt();
      final win = (msg['window'] as num?)?.toInt();
      final key = '$peerId:$tid';
      final c = _pendingBinReady.remove(key);
      if (c != null) {
        if (win != null && win > 0) {
          _pendingBinWindow[key] = win;
        }
        if (!c.isCompleted) {
          c.complete((sid != null && sid > 0) ? sid : null);
        }
      }
      return;
    }
    if (type == 'file-ack') {
      final tid = msg['transferId'] as String? ?? '';
      final bytes = (msg['bytes'] as num?)?.toInt() ?? 0;
      final out = _outgoingTransfers['$peerId:$tid'];
      if (out != null && !out.aborted && bytes > 0) {
        out.ackedBytes = (out.ackedBytes + bytes).clamp(0, out.sentBytes);
        final c = out.ackCompleter;
        out.ackCompleter = null;
        if (c != null && !c.isCompleted) c.complete();
      }
      return;
    }
    if (type == 'file-done') {
      final tid = msg['transferId'] as String? ?? '';
      final out = _outgoingTransfers['$peerId:$tid'];
      if (out != null && !out.aborted) {
        final c = out.doneCompleter;
        if (c != null && !c.isCompleted) c.complete(true);
      }
      return;
    }
    if (type == 'file-cancel') {
      final tid = msg['transferId'] as String? ?? '';
      final out = _outgoingTransfers['$peerId:$tid'];
      if (out != null) {
        out.aborted = true;
        out.cancelReason = msg['reason'] as String? ?? 'Cancelled';
        final ackC = out.ackCompleter;
        out.ackCompleter = null;
        if (ackC != null && !ackC.isCompleted) ackC.complete();
        final doneC = out.doneCompleter;
        if (doneC != null && !doneC.isCompleted) doneC.complete(false);
      }
      final inc = _incomingByTransferKey.remove('$peerId:$tid');
      if (inc != null) {
        final reason = msg['reason'] as String? ?? 'Cancelled';
        final preserve = !reason.toLowerCase().contains('cancel');
        _abortIncoming(inc, reason, preservePartial: preserve);
      }
      return;
    }
    onChatChannelJson?.call(peerId, msg);
  }

  void _handleJsonFileStart(String peerId, Map<String, dynamic> msg) {
    final tid = (msg['transferId'] as String? ?? '').trim();
    final totalChunks = (msg['totalChunks'] as num?)?.toInt() ?? 0;
    final size = (msg['size'] as num?)?.toInt() ?? 0;
    if (tid.isEmpty || totalChunks <= 0 || totalChunks > 2000 || size < 0) return;

    final fileName = (msg['fileName'] as String?) ?? 'file';
    final mimeType =
        (msg['mimeType'] as String?) ?? 'application/octet-stream';
    final thread = msg['scope'] == 'dm' ? peerId : 'room';
    _incomingJsonChunks['$peerId:$tid'] = _JsonChunkState(
      transferId: tid,
      peerId: peerId,
      fileName: fileName,
      mimeType: mimeType,
      thread: thread,
      totalBytes: size,
      totalChunks: totalChunks,
    );
  }

  Future<void> _handleJsonFileChunk(
      String peerId, Map<String, dynamic> msg) async {
    final tid = (msg['transferId'] as String? ?? '').trim();
    final index = (msg['index'] as num?)?.toInt() ?? -1;
    final data = msg['data'] as String? ?? '';
    final key = '$peerId:$tid';
    final state = _incomingJsonChunks[key];
    if (state == null || index < 0 || index >= state.totalChunks) return;

    if (state.chunks[index] == null) {
      state.chunks[index] = data;
      state.got += 1;
    }

    if (state.got < state.totalChunks) {
      final approxReceived =
          ((state.totalBytes * state.got) / state.totalChunks).round();
      onTransferProgress?.call(
        tid,
        peerId,
        state.fileName,
        state.mimeType,
        state.thread,
        approxReceived,
        state.totalBytes,
        0,
        true,
        false,
        null,
        null,
      );
      return;
    }

    _incomingJsonChunks.remove(key);
    try {
      final hasInnerPadding = state.chunks.length > 1 &&
          state.chunks
              .take(state.chunks.length - 1)
              .any((c) => c != null && c.contains('='));
      final Uint8List bytes;
      if (hasInnerPadding) {
        final builder = BytesBuilder(copy: false);
        for (final chunk in state.chunks) {
          if (chunk != null && chunk.isNotEmpty) {
            builder.add(base64Decode(chunk));
          }
        }
        bytes = builder.takeBytes();
      } else {
        bytes = base64Decode(state.chunks.join());
      }
      final dir = await getApplicationDocumentsDirectory();
      final saveDir = Directory(p.join(dir.path, 'P2PRoom_Received'));
      if (!await saveDir.exists()) await saveDir.create(recursive: true);
      final safeName = state.fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final outFile = File(
        p.join(saveDir.path, '${DateTime.now().millisecondsSinceEpoch}_$safeName'),
      );
      await outFile.writeAsBytes(bytes, flush: true);
      onTransferProgress?.call(
        tid,
        peerId,
        state.fileName,
        state.mimeType,
        state.thread,
        bytes.length,
        bytes.length,
        0,
        true,
        true,
        outFile.path,
        null,
      );
    } catch (e) {
      onTransferProgress?.call(
        tid,
        peerId,
        state.fileName,
        state.mimeType,
        state.thread,
        0,
        state.totalBytes,
        0,
        true,
        false,
        null,
        'Failed to decode incoming file: $e',
      );
    }
  }

  /// Manual retry for a peer whose WebRTC connection failed or stayed stuck.
  Future<void> retryPeerConnection(String peerId) async {
    final existing = _sessions[peerId];
    if (existing == null) {
      await ensurePeerConnection(peerId, initiator: true);
      return;
    }
    existing.ignoreOffer = false;
    existing.isSettingRemoteAnswerPending = false;
    existing.iceRestartAttempts = 0;
    await _negotiateWithPeer(existing, iceRestart: true);
  }

  Future<void> _negotiateWithPeer(
    _RtcPeerSession session, {
    bool iceRestart = false,
  }) async {
    if (session.makingOffer) {
      session.needsNegotiation = true;
      return;
    }
    final state = session.pc.signalingState;
    if (!iceRestart &&
        state != null &&
        state != RTCSignalingState.RTCSignalingStateStable) {
      session.needsNegotiation = true;
      return;
    }
    session.needsNegotiation = false;
    try {
      session.makingOffer = true;
      final offer = await session.pc.createOffer(
        iceRestart ? {'iceRestart': true} : <String, dynamic>{},
      );
      await session.pc.setLocalDescription(offer);
      final desc = await session.pc.getLocalDescription();
      final sdpText = desc?.sdp ?? offer.sdp;
      if (sdpText != null && sdpText.isNotEmpty) {
        // HTML wire format: { type: 'offer', sdp: '<sdp string>' }
        final payload = {'type': 'offer', 'sdp': sdpText};
        if (isPeerDataOpen(session.peerId)) {
          sendChatJson(session.peerId, {'type': 'rtc-signal', 'payload': payload});
        } else {
          await onSendSignal?.call(session.peerId, payload);
        }
      }
    } catch (_) {
    } finally {
      session.makingOffer = false;
      if (session.needsNegotiation &&
          _sessions.containsKey(session.peerId) &&
          session.pc.signalingState ==
              RTCSignalingState.RTCSignalingStateStable) {
        unawaited(_negotiateWithPeer(session));
      }
    }
  }

  Future<void> handleRemoteSignal(String peerId, Map<String, dynamic> msg) {
    final prev = _signalQueues[peerId] ?? Future<void>.value();
    final next = prev
        .catchError((_) {})
        .then((_) => _processRemoteSignal(peerId, msg));
    _signalQueues[peerId] = next;
    return next;
  }

  Future<void> _processRemoteSignal(String peerId, Map<String, dynamic> msg) async {
    await ensurePeerConnection(peerId, initiator: false);
    final session = _sessions[peerId];
    if (session == null) return;

    final type = msg['type'] as String?;
    final polite = myPeerId.compareTo(peerId) < 0;

    if (type == 'offer' || type == 'answer') {
      final rawSdp = msg['sdp'];
      String? sdpText;
      if (rawSdp is String) {
        sdpText = rawSdp;
      } else if (rawSdp is Map<String, dynamic>) {
        sdpText = rawSdp['sdp'] as String?;
      }
      if (sdpText == null || sdpText.isEmpty) return;

      final desc = RTCSessionDescription(sdpText, type);
      final sigState = session.pc.signalingState;
      final readyForOffer = !session.makingOffer &&
          (sigState == null ||
              sigState == RTCSignalingState.RTCSignalingStateStable ||
              session.isSettingRemoteAnswerPending);
      final offerCollision = type == 'offer' && !readyForOffer;
      session.ignoreOffer = !polite && offerCollision;
      if (session.ignoreOffer) return;
      if (type == 'answer' &&
          sigState != RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
        return;
      }

      session.isSettingRemoteAnswerPending = type == 'answer';
      try {
        try {
          if (offerCollision &&
              sigState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
            await session.pc
                .setLocalDescription(RTCSessionDescription('', 'rollback'));
          }
        } catch (_) {}

        await session.pc.setRemoteDescription(desc);
      } catch (_) {
        return;
      } finally {
        session.isSettingRemoteAnswerPending = false;
      }

      if (type == 'offer') {
        try {
          final answer = await session.pc.createAnswer();
          await session.pc.setLocalDescription(answer);
          final local = await session.pc.getLocalDescription();
          final ansSdp = local?.sdp ?? answer.sdp;
          if (ansSdp != null && ansSdp.isNotEmpty) {
            final payload = {'type': 'answer', 'sdp': ansSdp};
            if (isPeerDataOpen(peerId)) {
              sendChatJson(peerId, {'type': 'rtc-signal', 'payload': payload});
            } else {
              await onSendSignal?.call(peerId, payload);
            }
          }
        } catch (_) {}
      }

      for (final c in session.pendingIce) {
        try {
          await session.pc.addCandidate(c);
        } catch (_) {}
      }
      session.pendingIce.clear();
      if (session.needsNegotiation &&
          session.pc.signalingState == RTCSignalingState.RTCSignalingStateStable) {
        unawaited(_negotiateWithPeer(session));
      }
    } else if (type == 'candidate') {
      if (session.ignoreOffer) return;
      final cmap = msg['candidate'];
      if (cmap is! Map<String, dynamic>) return;
      final candStr = cmap['candidate'] as String?;
      if (candStr == null || candStr.isEmpty) return;
      final cand = RTCIceCandidate(
        candStr,
        cmap['sdpMid'] as String?,
        (cmap['sdpMLineIndex'] as num?)?.toInt(),
      );
      final remoteDesc = await session.pc.getRemoteDescription();
      if (remoteDesc == null) {
        session.pendingIce.add(cand);
      } else {
        try {
          await session.pc.addCandidate(cand);
        } catch (_) {}
      }
    }
  }

  /// Manual SDP offer/answer helpers for QR / Copy-Paste pairing
  Future<Map<String, dynamic>> createManualOffer(String targetPeerId) async {
    await ensurePeerConnection(targetPeerId, initiator: true);
    final session = _sessions[targetPeerId]!;
    final offer = await session.pc.createOffer();
    await session.pc.setLocalDescription(offer);
    await _waitIceGathering(session.pc);
    final full = await session.pc.getLocalDescription();
    return full?.toMap() ?? offer.toMap();
  }

  Future<Map<String, dynamic>> acceptManualOfferAndCreateAnswer(
    String remotePeerId,
    Map<String, dynamic> remoteSdp,
  ) async {
    await ensurePeerConnection(remotePeerId, initiator: false);
    final session = _sessions[remotePeerId]!;
    await session.pc.setRemoteDescription(
      RTCSessionDescription(remoteSdp['sdp'] as String?, 'offer'),
    );
    final answer = await session.pc.createAnswer();
    await session.pc.setLocalDescription(answer);
    await _waitIceGathering(session.pc);
    final full = await session.pc.getLocalDescription();
    return full?.toMap() ?? answer.toMap();
  }

  Future<void> applyManualAnswer(
    String remotePeerId,
    Map<String, dynamic> remoteSdp,
  ) async {
    final session = _sessions[remotePeerId];
    if (session == null) return;
    await session.pc.setRemoteDescription(
      RTCSessionDescription(remoteSdp['sdp'] as String?, 'answer'),
    );
  }

  Future<void> _waitIceGathering(RTCPeerConnection pc) async {
    if (pc.iceGatheringState == RTCIceGatheringState.RTCIceGatheringStateComplete) {
      return;
    }
    final completer = Completer<void>();
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !completer.isCompleted) {
        completer.complete();
      }
    };
    await completer.future.timeout(const Duration(seconds: 3), onTimeout: () {});
  }

  bool sendChatJson(String peerId, Map<String, dynamic> payload) {
    final dc = _sessions[peerId]?.chatDc;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) {
      return false;
    }
    dc.send(RTCDataChannelMessage(jsonEncode(payload)));
    return true;
  }

  void broadcastChatJson(Map<String, dynamic> payload) {
    for (final pid in _sessions.keys) {
      sendChatJson(pid, payload);
    }
  }

  // =========================================================================
  // Audio / Video / Screen Share Media Controls
  // =========================================================================

  Future<MediaStream> startLocalMedia({
    required bool video,
    VideoQualityPreset quality = VideoQualityPreset.auto,
    bool forceSpeaker = false,
  }) async {
    _activeQuality = quality;
    await stopLocalMedia();
    final constraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': quality.width},
              'height': {'ideal': quality.height},
              'frameRate': {'ideal': quality.fps},
            }
          : false,
    };
    localStream = await navigator.mediaDevices.getUserMedia(constraints);
    micMuted = false;
    camMuted = !video;
    if (forceSpeaker) {
      try {
        await Helper.setSpeakerphoneOn(true);
      } catch (_) {}
    }

    for (final session in _sessions.values) {
      await _replaceTracksOnPeer(session, localStream!);
    }
    if (video) {
      await applyVideoQuality(_activeQuality);
    }
    return localStream!;
  }

  /// Toggles camera during a call, or upgrades an audio-only call to video cleanly.
  Future<bool> toggleCamOrEnableVideo({
    VideoQualityPreset quality = VideoQualityPreset.auto,
  }) async {
    final existingVideo = localStream?.getVideoTracks() ?? const [];
    if (isScreenSharing) {
      // Keep camera hardware paused while sharing screen; apply preference on stop.
      camMuted = !camMuted;
      return !camMuted && existingVideo.isNotEmpty;
    }
    if (existingVideo.isNotEmpty) {
      camMuted = !camMuted;
      for (final t in existingVideo) {
        t.enabled = !camMuted;
      }
      return !camMuted;
    }

    // Audio-only call -> add a video track mid-call and renegotiate
    try {
      final camStream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': 'user',
          'width': {'ideal': quality.width},
          'height': {'ideal': quality.height},
          'frameRate': {'ideal': quality.fps},
        },
      });
      final newVideoTracks = camStream.getVideoTracks();
      if (newVideoTracks.isEmpty) {
        try {
          await camStream.dispose();
        } catch (_) {}
        return false;
      }
      final track = newVideoTracks.first;
      if (localStream != null) {
        await localStream!.addTrack(track);
      } else {
        localStream = camStream;
      }
      camMuted = false;
      for (final s in _sessions.values.toList()) {
        final existing = await _findVideoSender(s);
        if (existing != null) {
          await existing.replaceTrack(track);
        } else {
          final added = await s.pc.addTrack(track, localStream!);
          s.videoSenderId = added.senderId;
        }
        await _negotiateWithPeer(s);
      }
      await applyVideoQuality(_activeQuality);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> toggleMic() async {
    micMuted = !micMuted;
    for (final t in localStream?.getAudioTracks() ?? const []) {
      t.enabled = !micMuted;
    }
  }

  Future<void> toggleCam() async {
    camMuted = !camMuted;
    for (final t in localStream?.getVideoTracks() ?? const []) {
      t.enabled = !camMuted;
    }
  }

  Future<void> switchCamera() async {
    if (isScreenSharing) return;
    final tracks = localStream?.getVideoTracks() ?? const [];
    if (tracks.isNotEmpty) {
      try {
        await Helper.switchCamera(tracks.first);
      } catch (_) {}
    }
  }

  Future<bool> toggleScreenShare({
    Future<bool> Function()? onPermissionGrantedBeforeCapture,
    Future<void> Function()? onCaptureStopped,
  }) async {
    if (_screenShareInFlight) return isScreenSharing;
    _screenShareInFlight = true;
    lastScreenShareError = null;
    try {
      if (isScreenSharing) {
        await _stopScreenShareInternal(
          onCaptureStopped: onCaptureStopped,
          notifyEnded: false,
        );
        return false;
      }

      // 1. Request MediaProjection consent BEFORE starting/promoting a mediaProjection FGS.
      //    Required on Android 14+ and safe on Android 12+.
      if (Platform.isAndroid) {
        final granted = await Helper.requestCapturePermission();
        if (!granted) {
          lastScreenShareError = 'Screen capture permission was denied.';
          return false;
        }
        // 2. Start the dedicated isolated ScreenShareService and WAIT until Android
        //    confirms startForeground(..., MEDIA_PROJECTION) succeeded before calling
        //    getDisplayMedia(). Never proceed if the FGS failed to start.
        if (onPermissionGrantedBeforeCapture != null) {
          final fgsOk = await onPermissionGrantedBeforeCapture();
          if (!fgsOk) {
            lastScreenShareError ??=
                'Could not start the Android screen-sharing service.';
            return false;
          }
          await Future.delayed(const Duration(milliseconds: 80));
        }
      }

      // 3. Pause active camera tracks while sharing screen to prevent dual hardware
      //    video encoder contention on MediaTek/budget Android 12 devices (e.g. Moto G31).
      final camTracks = localStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
      for (final t in camTracks) {
        t.enabled = false;
      }

      final stream = await navigator.mediaDevices.getDisplayMedia({
        'video': true,
        'audio': false,
      });
      final videoTracks = stream.getVideoTracks();
      if (videoTracks.isEmpty) {
        for (final t in camTracks) {
          t.enabled = !camMuted;
        }
        try {
          await stream.dispose();
        } catch (_) {}
        if (onCaptureStopped != null) await onCaptureStopped();
        lastScreenShareError = 'No screen video track was returned by the device.';
        return false;
      }

      screenStream = stream;
      isScreenSharing = true;

      // Sync app state if the user taps "Stop sharing" in Android's system notification bar
      videoTracks.first.onEnded = () {
        if (!isScreenSharing) return;
        unawaited(_stopScreenShareInternal(
          onCaptureStopped: onCaptureStopped,
          notifyEnded: true,
        ));
      };

      for (final s in _sessions.values.toList()) {
        try {
          await _replaceVideoTrackOnPeer(s, videoTracks.first, stream);
        } catch (_) {}
      }
      return true;
    } catch (e) {
      isScreenSharing = false;
      lastScreenShareError ??= e.toString();
      final camTracks = localStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
      for (final t in camTracks) {
        t.enabled = !camMuted;
      }
      final oldScreen = screenStream;
      screenStream = null;
      if (oldScreen != null) {
        for (final t in oldScreen.getTracks()) {
          try {
            await t.stop();
          } catch (_) {}
        }
        try {
          await oldScreen.dispose();
        } catch (_) {}
      }
      if (onCaptureStopped != null) {
        try {
          await onCaptureStopped();
        } catch (_) {}
      }
      return false;
    } finally {
      _screenShareInFlight = false;
    }
  }

  Future<void> _stopScreenShareInternal({
    Future<void> Function()? onCaptureStopped,
    required bool notifyEnded,
  }) async {
    isScreenSharing = false;
    final oldScreen = screenStream;
    screenStream = null;

    // Detach listeners before disposal so onEnded cannot re-enter cleanup.
    if (oldScreen != null) {
      for (final t in oldScreen.getVideoTracks()) {
        t.onEnded = null;
      }
    }

    // Restore camera video track if present (preserving camMuted), or clear video sender
    // for voice-only calls so remote peers never freeze on a disposed screen frame.
    final camTracks = localStream?.getVideoTracks() ?? const <MediaStreamTrack>[];
    final restoreTrack = camTracks.isNotEmpty ? camTracks.first : null;
    if (restoreTrack != null) {
      restoreTrack.enabled = !camMuted;
    }

    for (final s in _sessions.values.toList()) {
      try {
        final sender = await _findVideoSender(s);
        if (sender != null) {
          await sender.replaceTrack(camMuted ? null : restoreTrack);
        } else if (restoreTrack != null && localStream != null && !camMuted) {
          final added = await s.pc.addTrack(restoreTrack, localStream!);
          s.videoSenderId = added.senderId;
        }
        await _negotiateWithPeer(s);
      } catch (_) {}
    }
    if (restoreTrack != null && !camMuted) {
      await applyVideoQuality(_activeQuality);
    }

    if (onCaptureStopped != null) {
      try {
        await onCaptureStopped();
      } catch (_) {}
    }

    // Notify UI first so RTCVideoView detaches oldScreen before native surface disposal.
    if (notifyEnded) {
      onScreenShareEnded?.call();
    } else {
      onLocalMediaChanged?.call();
    }
    if (oldScreen != null) {
      await Future.delayed(const Duration(milliseconds: 60));
      for (final t in oldScreen.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await oldScreen.dispose();
      } catch (_) {}
    }
  }

  Future<RTCRtpSender?> _findVideoSender(_RtcPeerSession session) async {
    final senders = await session.pc.getSenders();
    for (final s in senders) {
      if (s.track?.kind == 'video') {
        session.videoSenderId = s.senderId;
        return s;
      }
    }
    if (session.videoSenderId != null) {
      for (final s in senders) {
        if (s.senderId == session.videoSenderId) return s;
      }
    }
    try {
      final transceivers = await session.pc.getTransceivers();
      for (final t in transceivers) {
        if (t.sender.track?.kind == 'video' ||
            t.receiver.track?.kind == 'video') {
          session.videoSenderId = t.sender.senderId;
          return t.sender;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _replaceVideoTrackOnPeer(
    _RtcPeerSession session,
    MediaStreamTrack videoTrack,
    MediaStream stream,
  ) async {
    final existingVideo = await _findVideoSender(session);
    if (existingVideo != null) {
      await existingVideo.replaceTrack(videoTrack);
    } else {
      final added = await session.pc.addTrack(videoTrack, stream);
      session.videoSenderId = added.senderId;
    }
    await _negotiateWithPeer(session);
  }

  Future<void> applyVideoQuality(VideoQualityPreset preset) async {
    _activeQuality = preset;
    final maxBitrate = preset.maxBitrateBps;
    for (final session in _sessions.values) {
      try {
        final senders = await session.pc.getSenders();
        for (final sender in senders) {
          if (sender.track?.kind == 'video') {
            final params = sender.parameters;
            final encodings = params.encodings;
            if (encodings != null && encodings.isNotEmpty) {
              encodings.first.maxBitrate = maxBitrate;
              encodings.first.maxFramerate = preset.fps;
              await sender.setParameters(params);
            }
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _replaceTracksOnPeer(
    _RtcPeerSession session,
    MediaStream stream,
  ) async {
    final senders = await session.pc.getSenders();
    for (final track in stream.getTracks()) {
      final existing = senders.where((s) => s.track?.kind == track.kind).toList();
      if (existing.isNotEmpty) {
        await existing.first.replaceTrack(track);
      } else {
        await session.pc.addTrack(track, stream);
      }
    }
    await _negotiateWithPeer(session);
  }

  Future<void> stopLocalMedia() async {
    isScreenSharing = false;
    // Clear sender tracks so remote web/app peers don't stay stuck on a frozen frame
    for (final session in _sessions.values.toList()) {
      try {
        final senders = await session.pc.getSenders();
        for (final sender in senders) {
          if (sender.track != null) {
            await sender.replaceTrack(null);
          }
        }
      } catch (_) {}
    }
    final oldScreen = screenStream;
    screenStream = null;
    final oldLocal = localStream;
    localStream = null;
    if (oldScreen != null || oldLocal != null) {
      onLocalMediaChanged?.call();
      await Future.delayed(const Duration(milliseconds: 40));
    }
    if (oldScreen != null) {
      for (final t in oldScreen.getVideoTracks()) {
        t.onEnded = null;
      }
      for (final t in oldScreen.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await oldScreen.dispose();
      } catch (_) {}
    }
    if (oldLocal != null) {
      for (final t in oldLocal.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await oldLocal.dispose();
      } catch (_) {}
    }
    micMuted = false;
    camMuted = false;
    final resetCb = onResetAudioMode;
    if (resetCb != null) {
      try {
        await resetCb();
      } catch (_) {}
    }
  }

  // =========================================================================
  // High-Speed Disk-to-Disk Binary 'file' DataChannel Streaming
  // =========================================================================

  String _partialKeyFor(String peerId, String fileName, int totalBytes) {
    final input = '$peerId|$fileName|$totalBytes';
    int hash = 0x811c9dc5;
    for (int i = 0; i < input.length; i++) {
      hash ^= input.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final hex = hash.toRadixString(16).padLeft(8, '0');
    final safeBase = fileName
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'^\.+'), '');
    final trimmed = safeBase.length > 48
        ? safeBase.substring(safeBase.length - 48)
        : (safeBase.isEmpty ? 'file' : safeBase);
    return '${hex}_${totalBytes}_$trimmed';
  }

  Future<Directory> _partialCacheDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'p2p_partial_cache'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<({int bytes, String partialPath})?> getPartialResumeCandidate(
    String peerId,
    String fileName,
    int totalBytes,
  ) async {
    if (totalBytes <= 0) return null;
    try {
      final dir = await _partialCacheDir();
      final key = _partialKeyFor(peerId, fileName, totalBytes);
      final partFile = File(p.join(dir.path, '$key.part'));
      final metaFile = File(p.join(dir.path, '$key.json'));
      if (!await partFile.exists() || !await metaFile.exists()) return null;
      final meta = jsonDecode(await metaFile.readAsString());
      if (meta is! Map<String, dynamic>) return null;
      if ((meta['totalBytes'] as num?)?.toInt() != totalBytes ||
          meta['fileName'] != fileName) {
        return null;
      }
      final len = await partFile.length();
      if (len > 0 && len < totalBytes) {
        return (bytes: len, partialPath: partFile.path);
      }
    } catch (_) {}
    return null;
  }

  Future<void> deletePartialFor(
    String peerId,
    String fileName,
    int totalBytes,
  ) async {
    try {
      final dir = await _partialCacheDir();
      final key = _partialKeyFor(peerId, fileName, totalBytes);
      final partFile = File(p.join(dir.path, '$key.part'));
      final metaFile = File(p.join(dir.path, '$key.json'));
      if (await partFile.exists()) await partFile.delete();
      if (await metaFile.exists()) await metaFile.delete();
    } catch (_) {}
  }

  Future<void> clearPartialCache() async {
    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory(p.join(tmp.path, 'p2p_partial_cache'));
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Prepares receiver stream slot & returns allocated `streamId`.
  Future<int> prepareIncomingFileStream({
    required String peerId,
    required String transferId,
    required String fileName,
    required String mimeType,
    required String thread,
    required int totalBytes,
    required bool inline,
    int resumeFromOffset = 0,
  }) async {
    final existingInc = _incomingByTransferKey.remove('$peerId:$transferId');
    if (existingInc != null) {
      await _abortIncoming(existingInc, 'Replaced by new stream', preservePartial: true);
    }
    final streamId = _nextStreamId++;
    final docsDir = await getApplicationDocumentsDirectory();
    final saveDir = Directory(p.join(docsDir.path, 'P2PRoom_Received'));
    if (!await saveDir.exists()) await saveDir.create(recursive: true);

    final rawSafe = fileName
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'^\.+'), '');
    final safeBase = rawSafe.isEmpty ? 'file' : rawSafe;
    final safeName = safeBase.length > 120
        ? safeBase.substring(safeBase.length - 120)
        : safeBase;
    final targetFile = File(
      p.join(saveDir.path, '${DateTime.now().millisecondsSinceEpoch}_$safeName'),
    );

    final partialDir = await _partialCacheDir();
    final partKey = _partialKeyFor(peerId, fileName, totalBytes);
    final partialFile = File(p.join(partialDir.path, '$partKey.part'));
    final manifestFile = File(p.join(partialDir.path, '$partKey.json'));

    int initialBytes = 0;
    FileMode writeMode = FileMode.write;
    if (resumeFromOffset > 0 &&
        await partialFile.exists() &&
        await partialFile.length() == resumeFromOffset &&
        resumeFromOffset < totalBytes) {
      initialBytes = resumeFromOffset;
      writeMode = FileMode.append;
    } else {
      await manifestFile.writeAsString(jsonEncode({
        'peerId': peerId,
        'fileName': fileName,
        'totalBytes': totalBytes,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      }));
    }

    final sink = partialFile.openWrite(mode: writeMode);

    final state = _IncomingStreamState(
      transferId: transferId,
      peerId: peerId,
      streamId: streamId,
      fileName: fileName,
      mimeType: mimeType,
      thread: thread,
      totalBytes: totalBytes,
      inline: inline,
      partialFile: partialFile,
      manifestFile: manifestFile,
      targetFile: targetFile,
      sink: sink,
    )
      ..receivedBytes = initialBytes
      ..lastSpeedBytes = initialBytes;

    _incomingByStreamKey['$peerId:$streamId'] = state;
    _incomingByTransferKey['$peerId:$transferId'] = state;
    return streamId;
  }

  Future<void> _handleBinaryFileChunk(String peerId, Uint8List data) async {
    if (data.length < 4) return;
    final view = ByteData.sublistView(data);
    final streamId = view.getUint32(0, Endian.big);
    final state = _incomingByStreamKey['$peerId:$streamId'];
    if (state == null || state.aborted) return;

    final payload = data.sublist(4);
    try {
      if (payload.isEmpty) {
        // EOF reached — verify exact byte count before accepting file
        _incomingByStreamKey.remove('$peerId:$streamId');
        _incomingByTransferKey.remove('$peerId:${state.transferId}');
        await state.sink.flush();
        await state.sink.close();
        final isComplete =
            state.totalBytes >= 0 && state.receivedBytes == state.totalBytes;
        if (!isComplete) {
          final preserve = state.receivedBytes > 0 && state.receivedBytes < state.totalBytes;
          if (!preserve) {
            try {
              if (await state.partialFile.exists()) await state.partialFile.delete();
              if (await state.manifestFile.exists()) await state.manifestFile.delete();
            } catch (_) {}
          }
          final errMsg =
              'Incomplete file received (${state.receivedBytes}/${state.totalBytes} bytes)';
          sendChatJson(peerId, {
            'type': 'file-cancel',
            'transferId': state.transferId,
            'role': 'receiver',
            'reason': errMsg,
          });
          onTransferProgress?.call(
            state.transferId,
            peerId,
            state.fileName,
            state.mimeType,
            state.thread,
            state.receivedBytes,
            state.totalBytes,
            0,
            true,
            false,
            preserve ? state.partialFile.path : null,
            errMsg,
          );
          return;
        }

        // Atomically finalize partial cache -> P2PRoom_Received & clean cache files
        try {
          await state.partialFile.rename(state.targetFile.path);
        } catch (_) {
          await state.partialFile.copy(state.targetFile.path);
          try {
            if (await state.partialFile.exists()) await state.partialFile.delete();
          } catch (_) {}
        }
        try {
          if (await state.manifestFile.exists()) await state.manifestFile.delete();
        } catch (_) {}

        sendChatJson(peerId, {
          'type': 'file-done',
          'transferId': state.transferId,
          'mode': 'direct',
        });
        onTransferProgress?.call(
          state.transferId,
          peerId,
          state.fileName,
          state.mimeType,
          state.thread,
          state.receivedBytes,
          state.totalBytes,
          0,
          true,
          true,
          state.targetFile.path,
          null,
        );
        return;
      }

      // Guard against unexpected bytes beyond announced size (protects device storage)
      if (state.totalBytes >= 0 &&
          state.receivedBytes + payload.length > state.totalBytes) {
        const errMsg = 'Received more data than expected; transfer aborted';
        sendChatJson(peerId, {
          'type': 'file-cancel',
          'transferId': state.transferId,
          'role': 'receiver',
          'reason': errMsg,
        });
        await _abortIncoming(state, errMsg, preservePartial: false);
        return;
      }

      state.sink.add(payload);
      state.receivedBytes += payload.length;
      state.unackedBytes += payload.length;
    } catch (e) {
      state.aborted = true;
      _incomingByStreamKey.remove('$peerId:$streamId');
      _incomingByTransferKey.remove('$peerId:${state.transferId}');
      try {
        await state.sink.close();
      } catch (_) {}
      final preserve = state.receivedBytes > 0 && state.receivedBytes < state.totalBytes;
      if (!preserve) {
        try {
          if (await state.partialFile.exists()) await state.partialFile.delete();
          if (await state.manifestFile.exists()) await state.manifestFile.delete();
        } catch (_) {}
      }
      onTransferProgress?.call(
        state.transferId,
        peerId,
        state.fileName,
        state.mimeType,
        state.thread,
        state.receivedBytes,
        state.totalBytes,
        0,
        true,
        false,
        preserve ? state.partialFile.path : null,
        'Storage error: $e',
      );
      return;
    }

    if (state.unackedBytes >= ackStepBytes) {
      final ack = state.unackedBytes;
      state.unackedBytes = 0;
      sendChatJson(peerId, {
        'type': 'file-ack',
        'transferId': state.transferId,
        'bytes': ack,
      });
    }

    final now = DateTime.now();
    final elapsedMs = now.difference(state.lastSpeedAt).inMilliseconds;
    if (elapsedMs >= 350 || state.receivedBytes >= state.totalBytes) {
      final dt = elapsedMs <= 0 ? 0.001 : elapsedMs / 1000.0;
      final bps = (state.receivedBytes - state.lastSpeedBytes) / dt;
      state.lastSpeedAt = now;
      state.lastSpeedBytes = state.receivedBytes;
      onTransferProgress?.call(
        state.transferId,
        peerId,
        state.fileName,
        state.mimeType,
        state.thread,
        state.receivedBytes,
        state.totalBytes,
        bps,
        true,
        false,
        state.partialFile.path,
        null,
      );
    }
  }

  Future<void> _abortIncoming(
    _IncomingStreamState inc,
    String reason, {
    bool preservePartial = false,
  }) async {
    inc.aborted = true;
    _incomingByStreamKey.remove('${inc.peerId}:${inc.streamId}');
    _incomingByTransferKey.remove('${inc.peerId}:${inc.transferId}');
    try {
      await inc.sink.flush();
    } catch (_) {}
    try {
      await inc.sink.close();
    } catch (_) {}

    final keepPartial = preservePartial &&
        inc.receivedBytes > 0 &&
        inc.receivedBytes < inc.totalBytes &&
        await inc.partialFile.exists();
    if (!keepPartial) {
      try {
        if (await inc.partialFile.exists()) await inc.partialFile.delete();
        if (await inc.manifestFile.exists()) await inc.manifestFile.delete();
      } catch (_) {}
    }

    onTransferProgress?.call(
      inc.transferId,
      inc.peerId,
      inc.fileName,
      inc.mimeType,
      inc.thread,
      inc.receivedBytes,
      inc.totalBytes,
      0,
      true,
      false,
      keepPartial ? inc.partialFile.path : null,
      reason,
    );
  }

  /// Waits only when the native SCTP queue exceeds [_dcHighWaterBytes].
  /// Returns immediately on fast links so throughput isn't artificially throttled.
  Future<void> _waitForBufferedAmount(
    RTCDataChannel fileDc,
    _OutgoingStreamState state,
  ) async {
    int buffered;
    try {
      buffered = await fileDc.getBufferedAmount();
    } catch (_) {
      // If unavailable on a platform build, rely on end-to-end file-ack window.
      return;
    }
    if (buffered <= _dcHighWaterBytes) return;

    final started = DateTime.now();
    while (!state.aborted &&
        fileDc.state == RTCDataChannelState.RTCDataChannelOpen) {
      await Future.delayed(const Duration(milliseconds: 4));
      try {
        buffered = await fileDc.getBufferedAmount();
      } catch (_) {
        return;
      }
      if (buffered <= _dcLowWaterBytes) return;
      if (DateTime.now().difference(started).inSeconds >= 15) {
        throw Exception('Connection stalled while draining send buffer');
      }
    }
  }

  /// Streams any file from disk to a peer over the `'file'` DataChannel.
  /// Works identically with the web HTML client for small & multi-GB files!
  Future<bool> sendFileStreamToPeer({
    required String peerId,
    required String transferId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required int totalBytes,
    required String scope,
    int? preAllocatedStreamId,
    int? peerWindowBytes,
    int startOffset = 0,
  }) async {
    final session = _sessions[peerId];
    final fileDc = session?.fileDc;
    if (session == null ||
        fileDc == null ||
        fileDc.state != RTCDataChannelState.RTCDataChannelOpen) {
      onTransferProgress?.call(
        transferId,
        peerId,
        fileName,
        mimeType,
        scope == 'dm' ? peerId : 'room',
        startOffset,
        totalBytes,
        0,
        false,
        false,
        filePath,
        'Peer file data channel is not open yet',
      );
      return false;
    }

    int? streamId = preAllocatedStreamId;
    int? negotiatedWindow = peerWindowBytes;
    if (streamId == null) {
      // <= 10 MB inline stream handshake matching HTML
      final key = '$peerId:$transferId';
      final readyCompleter = Completer<int?>();
      _pendingBinReady[key] = readyCompleter;
      sendChatJson(peerId, {
        'type': 'file-bin-start',
        'transferId': transferId,
        'fileName': fileName,
        'mimeType': mimeType,
        'size': totalBytes,
        'scope': scope,
      });
      streamId = await readyCompleter.future
          .timeout(const Duration(seconds: 12), onTimeout: () => null);
      negotiatedWindow ??= _pendingBinWindow.remove(key);
      _pendingBinReady.remove(key);
      if (streamId == null) {
        onTransferProgress?.call(
          transferId,
          peerId,
          fileName,
          mimeType,
          scope == 'dm' ? peerId : 'room',
          0,
          totalBytes,
          0,
          false,
          false,
          filePath,
          'Timed out waiting for receiver to accept stream',
        );
        return false;
      }
    }

    // Honor peer window safely clamped (1 MB–8 MB) to protect low-RAM devices.
    final effectiveWindow = (negotiatedWindow ?? maxUnackedWindow)
        .clamp(_minSafeWindowBytes, _maxSafeWindowBytes);
    final safeStart = startOffset.clamp(0, totalBytes);

    final state = _OutgoingStreamState(
      transferId: transferId,
      peerId: peerId,
      filePath: filePath,
      fileName: fileName,
      totalBytes: totalBytes,
    )
      ..sentBytes = safeStart
      ..ackedBytes = safeStart
      ..doneCompleter = Completer<bool>();

    RandomAccessFile? raf;
    final header = ByteData(4)..setUint32(0, streamId, Endian.big);
    final headerBytes = header.buffer.asUint8List();

    var lastSpeedAt = DateTime.now();
    var lastSpeedBytes = safeStart;

    try {
      raf = await File(filePath).open(mode: FileMode.read);
      if (safeStart > 0) {
        await raf.setPosition(safeStart);
      }
      _outgoingTransfers['$peerId:$transferId'] = state;

      final readBuffer = Uint8List(diskReadBufferBytes);
      int stallTimeouts = 0;
      int chunksSent = 0;

      while (!state.aborted) {
        final readCount = await raf.readInto(readBuffer);
        if (readCount <= 0) break;

        int offset = 0;
        while (offset < readCount && !state.aborted) {
          // Wait if unacknowledged bytes reach the negotiated flow window
          while (!state.aborted &&
              (state.sentBytes - state.ackedBytes) >= effectiveWindow) {
            final prevAcked = state.ackedBytes;
            final waiter = Completer<void>();
            state.ackCompleter = waiter;
            bool timedOut = false;
            await waiter.future.timeout(
              const Duration(seconds: 8),
              onTimeout: () {
                timedOut = true;
              },
            );
            if (identical(state.ackCompleter, waiter)) {
              state.ackCompleter = null;
            }
            if (timedOut && state.ackedBytes == prevAcked) {
              stallTimeouts += 1;
              if (stallTimeouts >= 3) {
                throw Exception('Peer stopped acknowledging file chunks');
              }
            } else {
              stallTimeouts = 0;
            }
          }
          if (state.aborted) break;

          if (fileDc.state != RTCDataChannelState.RTCDataChannelOpen) {
            throw Exception('Data channel closed');
          }

          final remaining = readCount - offset;
          final chunkLen =
              remaining < binChunkBytes ? remaining : binChunkBytes;

          final frame = Uint8List(4 + chunkLen)
            ..setRange(0, 4, headerBytes)
            ..setRange(4, 4 + chunkLen, readBuffer, offset);

          fileDc.send(RTCDataChannelMessage.fromBinary(frame));
          offset += chunkLen;
          state.sentBytes += chunkLen;
          chunksSent += 1;

          // Check native SCTP queue only every 8 chunks (480 KB); no artificial delay on fast links
          if (chunksSent % 8 == 0) {
            await _waitForBufferedAmount(fileDc, state);
          }

          final now = DateTime.now();
          final ms = now.difference(lastSpeedAt).inMilliseconds;
          if (ms >= 350 || state.sentBytes >= totalBytes) {
            final dt = ms <= 0 ? 0.001 : ms / 1000.0;
            final bps = (state.sentBytes - lastSpeedBytes) / dt;
            lastSpeedAt = now;
            lastSpeedBytes = state.sentBytes;
            onTransferProgress?.call(
              transferId,
              peerId,
              fileName,
              mimeType,
              scope == 'dm' ? peerId : 'room',
              state.sentBytes,
              totalBytes,
              bps,
              false,
              false,
              filePath,
              null,
            );
          }
        }
      }

      if (state.aborted) {
        onTransferProgress?.call(
          transferId,
          peerId,
          fileName,
          mimeType,
          scope == 'dm' ? peerId : 'room',
          state.sentBytes,
          totalBytes,
          0,
          false,
          false,
          filePath,
          state.cancelReason ?? 'Transfer cancelled',
        );
        return false;
      }

      if (fileDc.state != RTCDataChannelState.RTCDataChannelOpen) {
        throw Exception('Data channel closed before finishing');
      }

      // Send 0-byte EOF marker: just the 4-byte streamId
      fileDc.send(RTCDataChannelMessage.fromBinary(headerBytes));

      bool doneTimedOut = false;
      final done = await state.doneCompleter!.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          doneTimedOut = true;
          return false;
        },
      );

      onTransferProgress?.call(
        transferId,
        peerId,
        fileName,
        mimeType,
        scope == 'dm' ? peerId : 'room',
        done ? totalBytes : state.sentBytes,
        totalBytes,
        0,
        false,
        done,
        filePath,
        done
            ? null
            : (doneTimedOut
                ? 'Timed out waiting for receiver confirmation'
                : (state.cancelReason ?? 'Transfer cancelled')),
      );
      return done;
    } catch (e) {
      onTransferProgress?.call(
        transferId,
        peerId,
        fileName,
        mimeType,
        scope == 'dm' ? peerId : 'room',
        state.sentBytes,
        totalBytes,
        0,
        false,
        false,
        filePath,
        'Transfer interrupted: $e',
      );
      return false;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
      _outgoingTransfers.remove('$peerId:$transferId');
    }
  }

  Future<void> cancelOutgoingTransfer(String peerId, String transferId) async {
    final out = _outgoingTransfers['$peerId:$transferId'];
    if (out != null) {
      out.aborted = true;
      out.cancelReason = 'Cancelled by sender';
      final ackC = out.ackCompleter;
      out.ackCompleter = null;
      if (ackC != null && !ackC.isCompleted) ackC.complete();
      final doneC = out.doneCompleter;
      if (doneC != null && !doneC.isCompleted) doneC.complete(false);
    }
    sendChatJson(peerId, {
      'type': 'file-cancel',
      'transferId': transferId,
      'role': 'sender',
      'reason': 'Cancelled by sender',
    });
  }

  Future<void> cancelIncomingTransfer(String peerId, String transferId) async {
    final inc = _incomingByTransferKey.remove('$peerId:$transferId');
    if (inc != null) {
      await _abortIncoming(inc, 'Cancelled by receiver', preservePartial: false);
    }
    sendChatJson(peerId, {
      'type': 'file-cancel',
      'transferId': transferId,
      'role': 'receiver',
      'reason': 'Cancelled by receiver',
    });
  }

  Future<void> closePeer(String peerId) async {
    _signalQueues.remove(peerId);
    _ensureInFlight.remove(peerId);

    // Abort any active incoming/outgoing file transfers for this peer
    for (final key in _outgoingTransfers.keys
        .where((k) => k.startsWith('$peerId:'))
        .toList()) {
      final out = _outgoingTransfers.remove(key);
      if (out != null) {
        out.aborted = true;
        out.cancelReason = 'Peer disconnected';
        final ackC = out.ackCompleter;
        out.ackCompleter = null;
        if (ackC != null && !ackC.isCompleted) ackC.complete();
        final doneC = out.doneCompleter;
        if (doneC != null && !doneC.isCompleted) doneC.complete(false);
      }
    }
    for (final key in _incomingByTransferKey.keys
        .where((k) => k.startsWith('$peerId:'))
        .toList()) {
      final inc = _incomingByTransferKey.remove(key);
      if (inc != null) {
        unawaited(_abortIncoming(inc, 'Peer disconnected', preservePartial: true));
      }
    }
    for (final key in _pendingBinReady.keys
        .where((k) => k.startsWith('$peerId:'))
        .toList()) {
      final c = _pendingBinReady.remove(key);
      _pendingBinWindow.remove(key);
      if (c != null && !c.isCompleted) c.complete(null);
    }
    _pendingBinWindow.removeWhere((k, _) => k.startsWith('$peerId:'));

    final s = _sessions.remove(peerId);
    remoteStreams.remove(peerId);
    try {
      await s?.chatDc?.close();
      await s?.fileDc?.close();
      await s?.pc.close();
    } catch (_) {}
  }

  Future<void> disposeAll() async {
    _dcPingTimer?.cancel();
    _dcPingTimer = null;
    _incomingJsonChunks.clear();
    _signalQueues.clear();
    _ensureInFlight.clear();
    for (final pid in _sessions.keys.toList()) {
      await closePeer(pid);
    }
    await stopLocalMedia();
  }
}

class _JsonChunkState {
  final String transferId;
  final String peerId;
  final String fileName;
  final String mimeType;
  final String thread;
  final int totalBytes;
  final int totalChunks;
  final List<String?> chunks;
  int got = 0;

  _JsonChunkState({
    required this.transferId,
    required this.peerId,
    required this.fileName,
    required this.mimeType,
    required this.thread,
    required this.totalBytes,
    required this.totalChunks,
  }) : chunks = List<String?>.filled(totalChunks, null);
}
