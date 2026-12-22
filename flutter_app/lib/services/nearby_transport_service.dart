import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/p2p_models.dart';

typedef NearbyJsonCallback = void Function(
    String peerId, String endpointId, Map<String, dynamic> message);
typedef NearbyFileProgressCallback = void Function(
  String transferId,
  String peerId,
  String fileName,
  int bytesTransferred,
  int totalBytes,
  bool isIncoming,
  bool completed,
  String? savedPath,
  String? error,
  String? thread,
);

/// Dual Offline Nearby Transport (5th Mode):
/// 1) Google Nearby Connections (Bluetooth BLE + Bluetooth Classic + Wi-Fi Direct)
///    -> Works with zero internet and zero shared router/hotspot. Supports multi-GB file payloads!
/// 2) Local Wi-Fi / Hotspot LAN Auto-Discovery (UDP Broadcast + Embedded WebSocket Server)
///    -> Enables full WebRTC Video/Audio calls & fast LAN file streaming when on same Wi-Fi or Hotspot.
///
/// Pairing is explicit: devices search & list available nearby phones -> user taps Pair ->
/// remote phone displays an Accept / Decline prompt before connecting.
class NearbyTransportService {
  static const String _serviceId = 'com.p2proom.app.nearby';
  static const int _lanUdpPort = 45821;

  final Nearby _nearby = Nearby();
  String _myPeerId = '';
  String _myName = 'Android User';
  String _roomTag = '';

  bool _running = false;
  bool get isRunning => _running;
  bool hasLanSocket(String peerId) =>
      _lanSockets[peerId]?.readyState == WebSocket.open;
  bool hasNearbyEndpoint(String peerId) =>
      _peerIdToEndpoint.containsKey(peerId);
  bool isPeerConnectedAny(String peerId) =>
      hasLanSocket(peerId) || hasNearbyEndpoint(peerId);

  // Live radar state for UI feedback
  bool isSearching = false;
  bool isAdvertising = false;
  bool isDiscovering = false;
  bool isLanListening = false;
  String? radioError;

  // EndpointId <-> Peer metadata
  final Map<String, DiscoveredNearbyDevice> discovered = {};
  final Map<String, String> _endpointToPeerId = {};
  final Map<String, String> _peerIdToEndpoint = {};
  final Set<String> _outgoingNearbyEndpoints = {};

  // Incoming pair requests awaiting explicit user Accept / Decline
  final Map<String, IncomingNearbyPairRequest> incomingPairRequests = {};
  final Map<
          String,
          ({
            Future<void> Function() accept,
            Future<void> Function() decline,
            void Function() forceClose,
          })> _pendingIncomingLanActions = {};
  final Map<String, ({WebSocket ws, void Function() cancel})>
      _pendingOutgoingLan = {};

  static const MethodChannel _nativeChannel =
      MethodChannel('com.p2proom.app/native');

  // Nearby incoming file metadata awaiting payload arrival
  // payloadId -> {transferId, fileName, totalBytes, thread, mimeType, peerId}
  final Map<int, Map<String, dynamic>> _pendingIncomingPayloads = {};
  final Map<int, String> _activeIncomingTempUris = {};
  final Map<int, ({String peerId, String uri, int totalBytes})>
      _completedWithoutMeta = {};
  // outgoing payloadId -> {transferId, peerId, fileName, totalBytes}
  final Map<int, Map<String, dynamic>> _activeOutgoingPayloads = {};

  // LAN / Hotspot discovery + embedded WebSocket server
  HttpServer? _lanWsServer;
  int? _lanWsPort;
  RawDatagramSocket? _udpSocket;
  Timer? _udpBroadcastTimer;
  final Map<String, WebSocket> _lanSockets = {}; // accepted peerId -> ws

  void Function()? onDevicesChanged;
  void Function(String peerId, String peerName, String endpointId, String medium)?
      onPeerConnected;
  void Function(String peerId)? onPeerDisconnected;
  NearbyJsonCallback? onJsonMessage;
  NearbyFileProgressCallback? onFileProgress;
  void Function(String message)? onStatusLog;
  void Function(String message)? onPairNotification;

  List<DiscoveredNearbyDevice> get sortedDiscovered {
    final list = discovered.values.toList();
    list.sort((a, b) {
      if (a.connected != b.connected) return a.connected ? -1 : 1;
      if (a.connecting != b.connecting) return a.connecting ? -1 : 1;
      final aSameRoom = a.roomTag == _roomTag;
      final bSameRoom = b.roomTag == _roomTag;
      if (aSameRoom != bSameRoom) return aSameRoom ? -1 : 1;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return list;
  }

  Future<void> start({
    required String myPeerId,
    required String myName,
    required String roomName,
  }) async {
    await stop();
    _myPeerId = myPeerId;
    _myName = myName;
    _roomTag = roomName.trim().isEmpty ? 'nearby-open' : roomName.trim();
    _running = true;
    isSearching = true;
    radioError = null;
    onDevicesChanged?.call();

    await _setMulticastLock(true);

    // 1. Start Local Wi-Fi / Hotspot LAN Server + UDP Broadcast Beacon
    await _startLanDiscovery();

    // 2. Start Bluetooth + Wi-Fi Direct Nearby Advertising & Discovery
    await _startNearbyRadio(_buildAdvertiseName());
  }

  Future<void> rescan() async {
    if (!_running) return;
    isSearching = true;
    radioError = null;

    // Prune stale unconnected LAN peers right away
    final cutoff = DateTime.now().subtract(const Duration(seconds: 8));
    discovered.removeWhere((_, d) =>
        d.isLanPeer &&
        !d.connected &&
        !d.connecting &&
        d.lastSeenAt.isBefore(cutoff));
    onDevicesChanged?.call();

    unawaited(_broadcastLanBeacon());

    try {
      await _nearby.stopDiscovery();
    } catch (_) {}
    try {
      await _nearby.stopAdvertising();
    } catch (_) {}
    isAdvertising = false;
    isDiscovering = false;
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!_running) return;
    await _startNearbyRadio(_buildAdvertiseName());
  }

  String _buildAdvertiseName() {
    var safeName = _myName.replaceAll('|', ' ').trim();
    if (safeName.isEmpty) safeName = 'Android';
    if (safeName.length > 22) safeName = safeName.substring(0, 22).trim();
    var safeRoom = _roomTag.replaceAll('|', '-').trim();
    if (safeRoom.length > 28) safeRoom = safeRoom.substring(0, 28);
    return '$safeName|$_myPeerId|$safeRoom';
  }

  String _friendlyNearbyError(Object e) {
    final s = e.toString();
    if (s.contains('8031') || s.toLowerCase().contains('location')) {
      return 'Turn on Location (GPS) so Bluetooth & Wi-Fi Direct can scan nearby phones.';
    }
    if (s.contains('8034') || s.toLowerCase().contains('permission')) {
      return 'Nearby Bluetooth / Wi-Fi / Location permission denied.';
    }
    if (s.contains('8007') ||
        s.contains('8030') ||
        s.toLowerCase().contains('bluetooth') ||
        s.toLowerCase().contains('radio')) {
      return 'Bluetooth or Wi-Fi radio unavailable. Turn on Bluetooth and try Rescan.';
    }
    return s.length > 140 ? '${s.substring(0, 140)}…' : s;
  }

  Future<void> _startNearbyRadio(String advertiseName) async {
    if (!_running) return;
    isAdvertising = false;
    isDiscovering = false;
    String? firstError;

    try {
      final ok = await _nearby.startAdvertising(
        advertiseName,
        Strategy.P2P_CLUSTER,
        serviceId: _serviceId,
        onConnectionInitiated: _handleNearbyConnectionInit,
        onConnectionResult: _handleNearbyConnectionResult,
        onDisconnected: _handleNearbyDisconnected,
      );
      isAdvertising = ok;
    } catch (e) {
      firstError = _friendlyNearbyError(e);
      onStatusLog?.call(firstError);
    }

    if (!_running) return;
    try {
      final ok = await _nearby.startDiscovery(
        advertiseName,
        Strategy.P2P_CLUSTER,
        serviceId: _serviceId,
        onEndpointFound: (endpointId, endpointName, serviceId) {
          final parsed = _parseAdvertiseName(endpointName);
          if (parsed.peerId == _myPeerId) return;
          final existing = discovered[endpointId];
          discovered[endpointId] = DiscoveredNearbyDevice(
            endpointId: endpointId,
            peerId: parsed.peerId.isEmpty ? endpointId : parsed.peerId,
            displayName: parsed.name,
            roomTag: parsed.room,
            mediumLabel: 'Bluetooth · Wi-Fi Direct',
            isLanPeer: false,
            lastSeenAt: DateTime.now(),
            connecting: existing?.connecting ?? false,
            connected: existing?.connected ?? false,
            lastError: existing?.lastError,
          );
          onDevicesChanged?.call();
        },
        onEndpointLost: (endpointId) {
          if (endpointId != null) {
            final dev = discovered[endpointId];
            final hasPendingReq = incomingPairRequests.containsKey(endpointId);
            if (!hasPendingReq &&
                (dev == null || (!dev.connected && !dev.connecting))) {
              discovered.remove(endpointId);
              onDevicesChanged?.call();
            }
          }
        },
      );
      isDiscovering = ok;
    } catch (e) {
      firstError ??= _friendlyNearbyError(e);
      onStatusLog?.call(firstError);
    }

    radioError = firstError;
    isSearching = isDiscovering || isAdvertising || isLanListening;
    onDevicesChanged?.call();
  }

  Future<void> stop() async {
    _running = false;
    isSearching = false;
    isAdvertising = false;
    isDiscovering = false;
    isLanListening = false;
    radioError = null;

    _udpBroadcastTimer?.cancel();
    _udpBroadcastTimer = null;
    try {
      _udpSocket?.close();
    } catch (_) {}
    _udpSocket = null;

    for (final pending in _pendingIncomingLanActions.values) {
      try {
        pending.forceClose();
      } catch (_) {}
    }
    _pendingIncomingLanActions.clear();

    for (final outPending in _pendingOutgoingLan.values) {
      try {
        outPending.cancel();
      } catch (_) {}
    }
    _pendingOutgoingLan.clear();

    for (final ws in _lanSockets.values) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _lanSockets.clear();

    try {
      await _lanWsServer?.close(force: true);
    } catch (_) {}
    _lanWsServer = null;

    try {
      await _nearby.stopAdvertising();
    } catch (_) {}
    try {
      await _nearby.stopDiscovery();
    } catch (_) {}
    try {
      await _nearby.stopAllEndpoints();
    } catch (_) {}

    await _setMulticastLock(false);

    discovered.clear();
    incomingPairRequests.clear();
    _outgoingNearbyEndpoints.clear();
    _endpointToPeerId.clear();
    _peerIdToEndpoint.clear();
    _pendingIncomingPayloads.clear();
    _activeIncomingTempUris.clear();
    _completedWithoutMeta.clear();
    _activeOutgoingPayloads.clear();
    onDevicesChanged?.call();
  }

  /// User taps "Pair" on an available nearby device.
  /// Waits for the other device's user to tap "Accept".
  Future<void> connectToDiscovered(DiscoveredNearbyDevice device) async {
    if (device.connected || device.connecting) return;

    // If the remote device ALREADY requested to pair with us, accept directly!
    if (device.isLanPeer) {
      final incomingKey = 'lan:${device.peerId}';
      if (incomingPairRequests.containsKey(incomingKey)) {
        await acceptPairRequest(incomingKey);
        return;
      }
    } else if (incomingPairRequests.containsKey(device.endpointId)) {
      await acceptPairRequest(device.endpointId);
      return;
    }

    device.connecting = true;
    device.lastError = null;
    onDevicesChanged?.call();

    if (device.isLanPeer && device.host != null && device.port != null) {
      try {
        final formattedHost =
            device.host!.contains(':') ? '[${device.host}]' : device.host!;
        final ws = await WebSocket.connect('ws://$formattedHost:${device.port}')
            .timeout(const Duration(seconds: 6));
        if (!_running || !device.connecting) {
          await ws.close();
          return;
        }
        _bindLanSocket(
          ws,
          isOutgoingInitiator: true,
          remotePeerIdHint: device.peerId,
          remoteNameHint: device.displayName,
          remoteRoomHint: device.roomTag,
        );
      } catch (e) {
        device.connecting = false;
        device.lastError = 'Could not reach device over Wi-Fi / Hotspot.';
        onDevicesChanged?.call();
        onPairNotification?.call('Could not pair with ${device.displayName}.');
        onStatusLog?.call('LAN connect failed: $e');
      }
      return;
    }

    _outgoingNearbyEndpoints.add(device.endpointId);
    try {
      await _nearby.requestConnection(
        _buildAdvertiseName(),
        device.endpointId,
        onConnectionInitiated: _handleNearbyConnectionInit,
        onConnectionResult: _handleNearbyConnectionResult,
        onDisconnected: _handleNearbyDisconnected,
      );
    } catch (e) {
      _outgoingNearbyEndpoints.remove(device.endpointId);
      device.connecting = false;
      device.lastError = _friendlyNearbyError(e);
      onDevicesChanged?.call();
      onPairNotification?.call('Could not send pair request to ${device.displayName}.');
      onStatusLog?.call('Nearby connect failed: $e');
    }
  }

  /// Initiator cancels a pending pair request before the remote user accepts.
  Future<void> cancelPendingPair(DiscoveredNearbyDevice device) async {
    if (!device.connecting) return;
    device.connecting = false;

    if (device.isLanPeer) {
      final pending = _pendingOutgoingLan.remove(device.peerId);
      if (pending != null) {
        pending.cancel();
      }
    } else {
      _outgoingNearbyEndpoints.remove(device.endpointId);
      try {
        await _nearby.disconnectFromEndpoint(device.endpointId);
      } catch (_) {}
    }
    onDevicesChanged?.call();
  }

  /// Disconnects an already paired device cleanly.
  Future<void> disconnectDevice(DiscoveredNearbyDevice device) async {
    device.connecting = false;
    device.connected = false;

    if (device.isLanPeer) {
      final ws = _lanSockets.remove(device.peerId);
      if (ws != null) {
        try {
          await ws.close();
        } catch (_) {}
      }
      onPeerDisconnected?.call(device.peerId);
      onDevicesChanged?.call();
      return;
    }

    _outgoingNearbyEndpoints.remove(device.endpointId);
    try {
      await _nearby.disconnectFromEndpoint(device.endpointId);
    } catch (_) {}
    _handleNearbyDisconnected(device.endpointId);
  }

  /// Remote device user taps "Accept" on an incoming pair prompt.
  Future<void> acceptPairRequest(String requestId) async {
    final req = incomingPairRequests.remove(requestId);
    if (req == null) return;

    if (req.isLan) {
      final lanAct = _pendingIncomingLanActions.remove(requestId);
      if (lanAct != null) {
        await lanAct.accept();
      }
      onDevicesChanged?.call();
      return;
    }

    final dev = discovered[requestId];
    if (dev != null) {
      dev.connecting = true;
      dev.lastError = null;
    }
    onDevicesChanged?.call();

    try {
      await _nearby.acceptConnection(
        requestId,
        onPayLoadRecieved: (endId, payload) => _onPayloadReceived(endId, payload),
        onPayloadTransferUpdate: _onPayloadTransferUpdate,
      );
    } catch (e) {
      if (dev != null) {
        dev.connecting = false;
        dev.lastError = _friendlyNearbyError(e);
      }
      onStatusLog?.call('Accept nearby failed: $e');
      onDevicesChanged?.call();
    }
  }

  /// Remote device user taps "Decline" on an incoming pair prompt.
  Future<void> declinePairRequest(String requestId) async {
    final req = incomingPairRequests.remove(requestId);
    if (req == null) return;

    if (req.isLan) {
      final lanAct = _pendingIncomingLanActions.remove(requestId);
      if (lanAct != null) {
        await lanAct.decline();
      }
      onDevicesChanged?.call();
      return;
    }

    final dev = discovered[requestId];
    if (dev != null) {
      dev.connecting = false;
    }
    try {
      await _nearby.rejectConnection(requestId);
    } catch (_) {}
    onDevicesChanged?.call();
  }

  void _handleNearbyConnectionInit(String endpointId, ConnectionInfo info) async {
    final parsed = _parseAdvertiseName(info.endpointName);
    final existing = discovered[endpointId];
    final peerId = existing?.peerId ??
        (parsed.peerId.isEmpty ? endpointId : parsed.peerId);
    _endpointToPeerId[endpointId] = peerId;
    _peerIdToEndpoint[peerId] = endpointId;

    final weInitiated = _outgoingNearbyEndpoints.contains(endpointId) ||
        !info.isIncomingConnection ||
        (existing?.connecting == true);

    discovered[endpointId] = DiscoveredNearbyDevice(
      endpointId: endpointId,
      peerId: peerId,
      displayName: parsed.name,
      roomTag: parsed.room.isNotEmpty ? parsed.room : (existing?.roomTag ?? ''),
      mediumLabel: 'Bluetooth · Wi-Fi Direct',
      lastSeenAt: DateTime.now(),
      connecting: weInitiated,
      connected: existing?.connected ?? false,
    );

    if (weInitiated) {
      // Our side initiated by tapping "Pair": auto-confirm local side while waiting for remote Accept.
      onDevicesChanged?.call();
      try {
        await _nearby.acceptConnection(
          endpointId,
          onPayLoadRecieved: (endId, payload) =>
              _onPayloadReceived(endId, payload),
          onPayloadTransferUpdate: _onPayloadTransferUpdate,
        );
      } catch (e) {
        _outgoingNearbyEndpoints.remove(endpointId);
        discovered[endpointId]?.connecting = false;
        onStatusLog?.call('Accept nearby failed: $e');
        onDevicesChanged?.call();
      }
      return;
    }

    // Remote device initiated: hold until local user taps Accept / Decline!
    incomingPairRequests[endpointId] = IncomingNearbyPairRequest(
      requestId: endpointId,
      peerId: peerId,
      peerName: parsed.name,
      roomTag: parsed.room,
      mediumLabel: 'Bluetooth · Wi-Fi Direct',
      isLan: false,
      authToken: info.authenticationToken,
    );
    onPairNotification?.call('${parsed.name} wants to pair via Nearby.');
    onDevicesChanged?.call();
  }

  void _handleNearbyConnectionResult(String endpointId, Status status) {
    _outgoingNearbyEndpoints.remove(endpointId);
    incomingPairRequests.remove(endpointId);

    final dev = discovered[endpointId];
    final peerId = _endpointToPeerId[endpointId] ?? dev?.peerId ?? endpointId;
    final name = dev?.displayName ?? 'Nearby Peer';

    if (status == Status.CONNECTED) {
      if (dev != null) {
        dev.connecting = false;
        dev.connected = true;
        dev.lastError = null;
      }
      _endpointToPeerId[endpointId] = peerId;
      _peerIdToEndpoint[peerId] = endpointId;
      onDevicesChanged?.call();
      onPeerConnected?.call(peerId, name, endpointId, 'Bluetooth/Wi-Fi Direct');
      // Send hello over Nearby bytes
      sendJsonToPeer(peerId, {
        'type': 'nearby-hello',
        'id': _myPeerId,
        'name': _myName,
      });
    } else {
      if (dev != null) {
        dev.connecting = false;
        dev.connected = false;
      }
      if (status == Status.REJECTED) {
        onPairNotification?.call('Pair request declined by $name.');
      } else {
        onPairNotification?.call('Pairing failed with $name.');
      }
      onDevicesChanged?.call();
    }
  }

  void _handleNearbyDisconnected(String endpointId) {
    _outgoingNearbyEndpoints.remove(endpointId);
    incomingPairRequests.remove(endpointId);

    final peerId = _endpointToPeerId.remove(endpointId);
    if (peerId != null) {
      _peerIdToEndpoint.remove(peerId);
      onPeerDisconnected?.call(peerId);
    }
    final dev = discovered[endpointId];
    if (dev != null) {
      dev.connected = false;
      dev.connecting = false;
    }
    onDevicesChanged?.call();
  }

  Future<void> sendJsonToPeer(String peerId, Map<String, dynamic> payload) async {
    final raw = jsonEncode(payload);
    final lanWs = _lanSockets[peerId];
    if (lanWs != null && lanWs.readyState == WebSocket.open) {
      try {
        lanWs.add(raw);
      } catch (_) {}
      return;
    }
    final endpointId = _peerIdToEndpoint[peerId];
    if (endpointId != null) {
      try {
        await _nearby.sendBytesPayload(
          endpointId,
          Uint8List.fromList(utf8.encode(raw)),
        );
      } catch (_) {}
    }
  }

  Future<void> broadcastJson(Map<String, dynamic> payload) async {
    final targets = <String>{
      ..._lanSockets.keys,
      ..._peerIdToEndpoint.keys,
    };
    for (final pid in targets) {
      await sendJsonToPeer(pid, payload);
    }
  }

  /// Sends a large file natively over Google Nearby Connections (Bluetooth/Wi-Fi Direct)
  /// without touching the internet or loading the file into RAM.
  Future<bool> sendNearbyFile({
    required String peerId,
    required String transferId,
    required String filePath,
    required String fileName,
    required String mimeType,
    required int totalBytes,
    required String thread,
  }) async {
    final endpointId = _peerIdToEndpoint[peerId];
    if (endpointId == null) return false;

    try {
      final payloadId = await _nearby.sendFilePayload(endpointId, filePath);
      _activeOutgoingPayloads[payloadId] = {
        'transferId': transferId,
        'peerId': peerId,
        'fileName': fileName,
        'totalBytes': totalBytes,
        'thread': thread,
      };
      // Send metadata header binding payloadId -> fileName/size/transferId
      await sendJsonToPeer(peerId, {
        'type': 'nearby-file-meta',
        'payloadId': payloadId,
        'transferId': transferId,
        'fileName': fileName,
        'mimeType': mimeType,
        'size': totalBytes,
        'thread': thread,
      });
      return true;
    } catch (e) {
      onFileProgress?.call(
        transferId,
        peerId,
        fileName,
        0,
        totalBytes,
        false,
        false,
        null,
        e.toString(),
        thread,
      );
      return false;
    }
  }

  Future<void> cancelFileTransfer(
    String peerId,
    String transferId, {
    required bool isIncoming,
  }) async {
    final map = isIncoming ? _pendingIncomingPayloads : _activeOutgoingPayloads;
    final matchingIds = map.entries
        .where((e) =>
            e.value['transferId'] == transferId &&
            (e.value['peerId'] == peerId || peerId.isEmpty))
        .map((e) => e.key)
        .toList();
    for (final payloadId in matchingIds) {
      final meta = map.remove(payloadId);
      final tempUri =
          isIncoming ? _activeIncomingTempUris.remove(payloadId) : null;
      _completedWithoutMeta.remove(payloadId);
      try {
        await _nearby.cancelPayload(payloadId);
      } catch (_) {}
      if (tempUri != null && !tempUri.startsWith('content://')) {
        try {
          final f = File(tempUri.startsWith('file://')
              ? Uri.parse(tempUri).toFilePath()
              : tempUri);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (meta != null) {
        onFileProgress?.call(
          (meta['transferId'] as String?) ?? transferId,
          peerId,
          (meta['fileName'] as String?) ?? 'File',
          0,
          (meta['totalBytes'] as int?) ?? (meta['size'] as int?) ?? 0,
          isIncoming,
          false,
          null,
          isIncoming ? 'Cancelled by receiver' : 'Cancelled by sender',
          meta['thread'] as String?,
        );
      }
    }
  }

  Future<String?> _materializeIncomingUri(
    String tempUri,
    int payloadId,
    Map<String, dynamic> inMeta,
  ) async {
    final rawName =
        (inMeta['fileName'] as String?) ?? 'received_$payloadId';
    final safeName = rawName
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll('..', '_')
        .trim();
    final fileName = safeName.isEmpty ? 'received_$payloadId' : safeName;
    final dir = await getApplicationDocumentsDirectory();
    final saveDir = Directory(p.join(dir.path, 'P2PRoom_Received'));
    if (!await saveDir.exists()) await saveDir.create(recursive: true);
    final targetPath = p.join(
      saveDir.path,
      '${DateTime.now().millisecondsSinceEpoch}_$fileName',
    );

    if (tempUri.startsWith('content://')) {
      try {
        final ok = await _nativeChannel.invokeMethod<bool>(
          'copyContentUriToFile',
          <String, dynamic>{'uri': tempUri, 'destPath': targetPath},
        );
        if (ok == true) return targetPath;
      } catch (_) {}
      return null;
    }

    final srcPath = tempUri.startsWith('file://')
        ? Uri.parse(tempUri).toFilePath()
        : tempUri;
    final srcFile = File(srcPath);
    if (!await srcFile.exists()) return null;
    try {
      await srcFile.rename(targetPath);
      return targetPath;
    } catch (_) {
      await srcFile.copy(targetPath);
      try {
        if (await srcFile.exists()) await srcFile.delete();
      } catch (_) {}
      return targetPath;
    }
  }

  void _onPayloadReceived(String endpointId, Payload payload) {
    final peerId = _endpointToPeerId[endpointId] ?? endpointId;
    if (payload.type == PayloadType.BYTES && payload.bytes != null) {
      try {
        final decoded = jsonDecode(utf8.decode(payload.bytes!));
        if (decoded is Map<String, dynamic>) {
          if (decoded['type'] == 'nearby-file-meta') {
            final pid = decoded['payloadId'];
            if (pid is int) {
              final meta = <String, dynamic>{
                ...decoded,
                'peerId': peerId,
              };
              final earlyDone = _completedWithoutMeta.remove(pid);
              if (earlyDone != null) {
                unawaited(() async {
                  final savedPath = await _materializeIncomingUri(
                    earlyDone.uri,
                    pid,
                    meta,
                  );
                  onFileProgress?.call(
                    (meta['transferId'] as String?) ?? 'nb_$pid',
                    peerId,
                    (meta['fileName'] as String?) ?? 'Incoming file',
                    earlyDone.totalBytes,
                    (meta['size'] as int?) ?? earlyDone.totalBytes,
                    true,
                    savedPath != null,
                    savedPath,
                    savedPath == null ? 'Could not save Nearby file' : null,
                    meta['thread'] as String?,
                  );
                }());
              } else {
                _pendingIncomingPayloads[pid] = meta;
              }
            }
          } else {
            onJsonMessage?.call(peerId, endpointId, decoded);
          }
        }
      } catch (_) {}
    } else if (payload.type == PayloadType.FILE && payload.uri != null) {
      _activeIncomingTempUris[payload.id] = payload.uri!;
    }
  }

  Future<void> _onPayloadTransferUpdate(
    String endpointId,
    PayloadTransferUpdate update,
  ) async {
    final peerId = _endpointToPeerId[endpointId] ?? endpointId;
    final outMeta = _activeOutgoingPayloads[update.id];
    if (outMeta != null) {
      final done = update.status == PayloadStatus.SUCCESS;
      final failed = update.status == PayloadStatus.FAILURE ||
          update.status == PayloadStatus.CANCELED;
      onFileProgress?.call(
        outMeta['transferId'] as String,
        peerId,
        outMeta['fileName'] as String,
        update.bytesTransferred,
        outMeta['totalBytes'] as int,
        false,
        done,
        null,
        failed ? 'Nearby transfer interrupted' : null,
        outMeta['thread'] as String?,
      );
      if (done || failed) _activeOutgoingPayloads.remove(update.id);
      return;
    }

    final inMeta = _pendingIncomingPayloads[update.id];
    if (inMeta != null) {
      final done = update.status == PayloadStatus.SUCCESS;
      final failed = update.status == PayloadStatus.FAILURE ||
          update.status == PayloadStatus.CANCELED;
      String? finalPath;

      if (done) {
        final tempUri = _activeIncomingTempUris.remove(update.id);
        if (tempUri != null) {
          finalPath = await _materializeIncomingUri(tempUri, update.id, inMeta);
        }
        _pendingIncomingPayloads.remove(update.id);
      } else if (failed) {
        _pendingIncomingPayloads.remove(update.id);
        final tempUri = _activeIncomingTempUris.remove(update.id);
        if (tempUri != null && !tempUri.startsWith('content://')) {
          try {
            final f = File(tempUri.startsWith('file://')
                ? Uri.parse(tempUri).toFilePath()
                : tempUri);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      }

      final saveFailed = done && finalPath == null;
      onFileProgress?.call(
        (inMeta['transferId'] as String?) ?? 'nb_${update.id}',
        peerId,
        (inMeta['fileName'] as String?) ?? 'Incoming file',
        update.bytesTransferred,
        (inMeta['size'] as int?) ?? update.totalBytes,
        true,
        done && !saveFailed,
        finalPath,
        failed
            ? 'Nearby receive failed'
            : (saveFailed ? 'Could not save Nearby file' : null),
        inMeta['thread'] as String?,
      );
    } else if (update.status == PayloadStatus.SUCCESS) {
      final tempUri = _activeIncomingTempUris.remove(update.id);
      if (tempUri != null) {
        _completedWithoutMeta[update.id] = (
          peerId: peerId,
          uri: tempUri,
          totalBytes: update.totalBytes,
        );
      }
    } else if (update.status == PayloadStatus.FAILURE ||
        update.status == PayloadStatus.CANCELED) {
      _activeIncomingTempUris.remove(update.id);
      _completedWithoutMeta.remove(update.id);
    }
  }

  // =========================================================================
  // Same Wi-Fi / Hotspot LAN Discovery (Zero Internet WebRTC Signaling & File)
  // =========================================================================

  Future<void> _setMulticastLock(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _nativeChannel.invokeMethod('setWifiMulticastLock', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  Future<void> _startLanDiscovery() async {
    try {
      // Dual-stack IPv6 + IPv4 listener with graceful IPv4-only fallback
      try {
        _lanWsServer = await HttpServer.bind(
          InternetAddress.anyIPv6,
          0,
          v6Only: false,
        );
      } catch (_) {
        _lanWsServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      }
      _lanWsPort = _lanWsServer!.port;
      isLanListening = true;
      _lanWsServer!.transform(WebSocketTransformer()).listen(
        (WebSocket ws) {
          _bindLanSocket(ws, isOutgoingInitiator: false);
        },
        onError: (_) {},
      );

      try {
        _udpSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          _lanUdpPort,
          reuseAddress: true,
          reusePort: true,
        );
      } catch (_) {
        _udpSocket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          _lanUdpPort,
          reuseAddress: true,
        );
      }
      _udpSocket!.broadcastEnabled = true;

      _udpSocket!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = _udpSocket?.receive();
        if (dg == null) return;
        try {
          final data = jsonDecode(utf8.decode(dg.data));
          if (data is! Map<String, dynamic>) return;
          if (data['app'] != 'p2p-room') return;
          final pid = data['id'] as String?;
          if (pid == null || pid == _myPeerId) return;
          final name = (data['name'] as String?) ?? 'Wi-Fi Peer';
          final port = data['port'] as int?;
          final room = (data['room'] as String?) ?? '';
          if (port == null) return;

          final key = 'lan:$pid';
          final existing = discovered[key];
          if (existing == null) {
            discovered[key] = DiscoveredNearbyDevice(
              endpointId: key,
              peerId: pid,
              displayName: name,
              roomTag: room,
              mediumLabel: 'Wi-Fi / Hotspot (${dg.address.address})',
              isLanPeer: true,
              host: dg.address.address,
              port: port,
              lastSeenAt: DateTime.now(),
            );
            onDevicesChanged?.call();
          } else {
            final changed = existing.host != dg.address.address ||
                existing.port != port ||
                existing.displayName != name ||
                existing.roomTag != room;
            if (changed) {
              discovered[key] = DiscoveredNearbyDevice(
                endpointId: key,
                peerId: pid,
                displayName: name,
                roomTag: room,
                mediumLabel: 'Wi-Fi / Hotspot (${dg.address.address})',
                isLanPeer: true,
                host: dg.address.address,
                port: port,
                lastSeenAt: DateTime.now(),
                connected: existing.connected,
                connecting: existing.connecting,
                lastError: existing.lastError,
              );
              onDevicesChanged?.call();
            } else {
              existing.lastSeenAt = DateTime.now();
            }
          }
        } catch (_) {}
      });

      unawaited(_broadcastLanBeacon());
      _udpBroadcastTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!_running) return;
        // Prune unconnected & non-pairing LAN devices unseen for >15 seconds
        final cutoff = DateTime.now().subtract(const Duration(seconds: 15));
        final before = discovered.length;
        discovered.removeWhere((_, d) =>
            d.isLanPeer &&
            !d.connected &&
            !d.connecting &&
            d.lastSeenAt.isBefore(cutoff));
        if (discovered.length != before) {
          onDevicesChanged?.call();
        }
        unawaited(_broadcastLanBeacon());
      });
    } catch (e) {
      isLanListening = false;
      onStatusLog?.call('LAN hotspot beacon note: $e');
    }
  }

  Future<void> _broadcastLanBeacon() async {
    if (!_running || _udpSocket == null || _lanWsPort == null) return;
    final beacon = utf8.encode(jsonEncode({
      'app': 'p2p-room',
      'id': _myPeerId,
      'name': _myName,
      'room': _roomTag,
      'port': _lanWsPort,
    }));

    final targets = <String>{'255.255.255.255'};
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final octets = addr.address.split('.');
          if (octets.length == 4) {
            targets.add('${octets[0]}.${octets[1]}.${octets[2]}.255');
          }
        }
      }
    } catch (_) {}

    for (final ip in targets) {
      try {
        _udpSocket?.send(beacon, InternetAddress(ip), _lanUdpPort);
      } catch (_) {}
    }
  }

  void _bindLanSocket(
    WebSocket ws, {
    required bool isOutgoingInitiator,
    String? remotePeerIdHint,
    String? remoteNameHint,
    String remoteRoomHint = '',
  }) {
    String? remotePeerId = remotePeerIdHint;
    String remoteName = remoteNameHint ?? 'Wi-Fi Peer';
    bool accepted = false;
    bool notifiedConnected = false;

    void activateAcceptedPeer(String pid, String name) {
      accepted = true;
      _pendingIncomingLanActions.remove('lan:$pid');
      _pendingOutgoingLan.remove(pid);
      incomingPairRequests.remove('lan:$pid');

      final prev = _lanSockets[pid];
      if (prev != null && !identical(prev, ws)) {
        try {
          prev.close();
        } catch (_) {}
      }
      _lanSockets[pid] = ws;

      final dev = discovered['lan:$pid'];
      if (dev != null) {
        dev.connecting = false;
        dev.connected = true;
        dev.lastError = null;
      }
      onDevicesChanged?.call();

      if (!notifiedConnected) {
        notifiedConnected = true;
        onPeerConnected?.call(
          pid,
          name,
          'lan:$pid',
          'Wi-Fi / Hotspot LAN',
        );
      }
    }

    if (isOutgoingInitiator && remotePeerId != null) {
      _pendingOutgoingLan[remotePeerId!] = (
        ws: ws,
        cancel: () {
          try {
            ws.add(jsonEncode({
              'type': 'lan-pair-cancel',
              'id': _myPeerId,
            }));
          } catch (_) {}
          try {
            ws.close();
          } catch (_) {}
        },
      );
      try {
        ws.add(jsonEncode({
          'type': 'lan-pair-request',
          'id': _myPeerId,
          'name': _myName,
          'room': _roomTag,
        }));
      } catch (_) {}
    }

    ws.listen(
      (raw) {
        try {
          final msg = jsonDecode(raw as String);
          if (msg is! Map<String, dynamic>) return;
          final type = msg['type'] as String?;

          if (type == 'lan-pair-request' && msg['id'] is String) {
            final pid = msg['id'] as String;
            final name = (msg['name'] as String?) ?? 'Wi-Fi Peer';
            final room = (msg['room'] as String?) ?? remoteRoomHint;
            remotePeerId = pid;
            remoteName = name;

            // Simultaneous pair request -> auto-accept!
            if (_pendingOutgoingLan.containsKey(pid)) {
              try {
                ws.add(jsonEncode({
                  'type': 'lan-pair-accept',
                  'id': _myPeerId,
                  'name': _myName,
                }));
              } catch (_) {}
              activateAcceptedPeer(pid, name);
              return;
            }

            final reqKey = 'lan:$pid';
            _pendingIncomingLanActions[reqKey] = (
              accept: () async {
                try {
                  ws.add(jsonEncode({
                    'type': 'lan-pair-accept',
                    'id': _myPeerId,
                    'name': _myName,
                  }));
                } catch (_) {}
                activateAcceptedPeer(pid, name);
              },
              decline: () async {
                try {
                  ws.add(jsonEncode({
                    'type': 'lan-pair-decline',
                    'id': _myPeerId,
                    'name': _myName,
                  }));
                } catch (_) {}
                try {
                  await ws.close();
                } catch (_) {}
              },
              forceClose: () {
                try {
                  ws.close();
                } catch (_) {}
              },
            );
            incomingPairRequests[reqKey] = IncomingNearbyPairRequest(
              requestId: reqKey,
              peerId: pid,
              peerName: name,
              roomTag: room,
              mediumLabel: 'Wi-Fi / Hotspot LAN',
              isLan: true,
            );
            onPairNotification?.call('$name wants to pair via Wi-Fi / Hotspot.');
            onDevicesChanged?.call();
            return;
          }

          if (type == 'lan-pair-accept' && msg['id'] is String) {
            final pid = msg['id'] as String;
            final name = (msg['name'] as String?) ?? remoteName;
            remotePeerId = pid;
            remoteName = name;
            activateAcceptedPeer(pid, name);
            try {
              ws.add(jsonEncode({
                'type': 'nearby-hello',
                'id': _myPeerId,
                'name': _myName,
              }));
            } catch (_) {}
            return;
          }

          if (type == 'lan-pair-decline' && msg['id'] is String) {
            final pid = msg['id'] as String;
            _pendingOutgoingLan.remove(pid);
            final dev = discovered['lan:$pid'];
            if (dev != null) {
              dev.connecting = false;
              dev.connected = false;
            }
            onPairNotification?.call('Pair request declined by $remoteName.');
            onDevicesChanged?.call();
            try {
              ws.close();
            } catch (_) {}
            return;
          }

          if (type == 'lan-pair-cancel' && msg['id'] is String) {
            final pid = msg['id'] as String;
            final reqKey = 'lan:$pid';
            incomingPairRequests.remove(reqKey);
            _pendingIncomingLanActions.remove(reqKey);
            final dev = discovered[reqKey];
            if (dev != null) {
              dev.connecting = false;
            }
            onDevicesChanged?.call();
            try {
              ws.close();
            } catch (_) {}
            return;
          }

          if (type == 'nearby-hello' && msg['id'] is String) {
            final newPid = msg['id'] as String;
            final name = (msg['name'] as String?) ?? remoteName;
            remotePeerId = newPid;
            remoteName = name;
            if (!accepted && !isOutgoingInitiator) {
              // Backward compatibility if an older client only sent nearby-hello
              if (!_pendingIncomingLanActions.containsKey('lan:$newPid')) {
                incomingPairRequests['lan:$newPid'] = IncomingNearbyPairRequest(
                  requestId: 'lan:$newPid',
                  peerId: newPid,
                  peerName: name,
                  roomTag: remoteRoomHint,
                  mediumLabel: 'Wi-Fi / Hotspot LAN',
                  isLan: true,
                );
                _pendingIncomingLanActions['lan:$newPid'] = (
                  accept: () async {
                    activateAcceptedPeer(newPid, name);
                  },
                  decline: () async {
                    try {
                      await ws.close();
                    } catch (_) {}
                  },
                  forceClose: () {
                    try {
                      ws.close();
                    } catch (_) {}
                  },
                );
                onDevicesChanged?.call();
              }
            } else if (accepted) {
              activateAcceptedPeer(newPid, name);
            }
            return;
          }

          if (accepted && remotePeerId != null) {
            onJsonMessage?.call(remotePeerId!, 'lan:$remotePeerId', msg);
          }
        } catch (_) {}
      },
      onDone: () {
        if (remotePeerId == null) return;
        final pid = remotePeerId!;
        _pendingOutgoingLan.remove(pid);
        _pendingIncomingLanActions.remove('lan:$pid');
        final removedReq = incomingPairRequests.remove('lan:$pid');
        final dev = discovered['lan:$pid'];
        if (!accepted && dev != null && dev.connecting) {
          dev.connecting = false;
          onDevicesChanged?.call();
        } else if (removedReq != null) {
          onDevicesChanged?.call();
        }
        if (identical(_lanSockets[pid], ws)) {
          _lanSockets.remove(pid);
          if (dev != null) {
            dev.connected = false;
            dev.connecting = false;
            onDevicesChanged?.call();
          }
          onPeerDisconnected?.call(pid);
        }
      },
      onError: (_) {
        if (remotePeerId == null) return;
        final pid = remotePeerId!;
        _pendingOutgoingLan.remove(pid);
        _pendingIncomingLanActions.remove('lan:$pid');
        final removedReq = incomingPairRequests.remove('lan:$pid');
        final dev = discovered['lan:$pid'];
        if (!accepted && dev != null && dev.connecting) {
          dev.connecting = false;
          onDevicesChanged?.call();
        } else if (removedReq != null) {
          onDevicesChanged?.call();
        }
        if (identical(_lanSockets[pid], ws)) {
          _lanSockets.remove(pid);
          if (dev != null) {
            dev.connected = false;
            dev.connecting = false;
            onDevicesChanged?.call();
          }
          onPeerDisconnected?.call(pid);
        }
      },
    );
  }

  ({String name, String peerId, String room}) _parseAdvertiseName(String raw) {
    final parts = raw.split('|');
    if (parts.length >= 3) {
      final room = parts.last;
      final peerId = parts[parts.length - 2];
      final name = parts.sublist(0, parts.length - 2).join('|');
      return (name: name, peerId: peerId, room: room);
    }
    return (name: raw, peerId: '', room: '');
  }
}
