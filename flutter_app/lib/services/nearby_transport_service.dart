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
);

/// Dual Offline Nearby Transport (5th Mode):
/// 1) Google Nearby Connections (Bluetooth BLE + Bluetooth Classic + Wi-Fi Direct + Hotspot)
///    -> Works with zero internet and zero shared router. Supports multi-GB file payloads!
/// 2) Local Wi-Fi / Hotspot LAN Auto-Discovery (UDP Broadcast + Embedded WebSocket Server)
///    -> Enables full WebRTC Video/Audio calls & fast LAN file streaming when on same Wi-Fi or Hotspot.
class NearbyTransportService {
  static const String _serviceId = 'com.p2proom.app.nearby';
  static const int _lanUdpPort = 45821;

  final Nearby _nearby = Nearby();
  String _myPeerId = '';
  String _myName = 'Android User';
  String _roomTag = '';

  bool _running = false;
  bool get isRunning => _running;

  // EndpointId <-> Peer metadata
  final Map<String, DiscoveredNearbyDevice> discovered = {};
  final Map<String, String> _endpointToPeerId = {};
  final Map<String, String> _peerIdToEndpoint = {};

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
  final Map<String, WebSocket> _lanSockets = {}; // peerId -> ws

  void Function()? onDevicesChanged;
  void Function(String peerId, String peerName, String endpointId, String medium)?
      onPeerConnected;
  void Function(String peerId)? onPeerDisconnected;
  NearbyJsonCallback? onJsonMessage;
  NearbyFileProgressCallback? onFileProgress;
  void Function(String message)? onStatusLog;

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

    // 1. Start Local Wi-Fi / Hotspot LAN Server + UDP Broadcast Beacon
    await _startLanDiscovery();

    // 2. Start Bluetooth + Wi-Fi Direct Nearby Advertising & Discovery asynchronously
    final advertiseName = '$_myName|$_myPeerId|$_roomTag';
    unawaited(_startNearbyRadio(advertiseName));
  }

  Future<void> _startNearbyRadio(String advertiseName) async {
    try {
      await _nearby.startAdvertising(
        advertiseName,
        Strategy.P2P_CLUSTER,
        serviceId: _serviceId,
        onConnectionInitiated: _handleNearbyConnectionInit,
        onConnectionResult: _handleNearbyConnectionResult,
        onDisconnected: _handleNearbyDisconnected,
      );
    } catch (e) {
      onStatusLog?.call('Nearby Bluetooth/Wi-Fi Direct advertise note: $e');
    }

    if (!_running) return;
    try {
      await _nearby.startDiscovery(
        advertiseName,
        Strategy.P2P_CLUSTER,
        serviceId: _serviceId,
        onEndpointFound: (endpointId, endpointName, serviceId) {
          final parsed = _parseAdvertiseName(endpointName);
          if (parsed.peerId == _myPeerId) return;
          if (parsed.room.isNotEmpty && parsed.room != _roomTag) return;
          discovered[endpointId] = DiscoveredNearbyDevice(
            endpointId: endpointId,
            peerId: parsed.peerId.isEmpty ? endpointId : parsed.peerId,
            displayName: parsed.name,
            mediumLabel: 'Bluetooth · Wi-Fi Direct · Hotspot',
            isLanPeer: false,
          );
          onDevicesChanged?.call();
        },
        onEndpointLost: (endpointId) {
          if (endpointId != null) {
            discovered.remove(endpointId);
            onDevicesChanged?.call();
          }
        },
      );
    } catch (e) {
      onStatusLog?.call('Nearby discovery note: $e');
    }
  }

  Future<void> stop() async {
    _running = false;
    _udpBroadcastTimer?.cancel();
    _udpBroadcastTimer = null;
    try {
      _udpSocket?.close();
    } catch (_) {}
    _udpSocket = null;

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
      await _nearby.stopDiscovery();
      await _nearby.stopAllEndpoints();
    } catch (_) {}

    discovered.clear();
    _endpointToPeerId.clear();
    _peerIdToEndpoint.clear();
    _pendingIncomingPayloads.clear();
    _activeIncomingTempUris.clear();
    _completedWithoutMeta.clear();
    _activeOutgoingPayloads.clear();
    onDevicesChanged?.call();
  }

  Future<void> connectToDiscovered(DiscoveredNearbyDevice device) async {
    if (device.connected || device.connecting) return;
    device.connecting = true;
    onDevicesChanged?.call();

    if (device.isLanPeer && device.host != null && device.port != null) {
      try {
        final formattedHost = device.host!.contains(':')
            ? '[${device.host}]'
            : device.host!;
        final ws = await WebSocket.connect('ws://$formattedHost:${device.port}')
            .timeout(const Duration(seconds: 6));
        _attachLanSocket(ws, remotePeerIdHint: device.peerId, remoteNameHint: device.displayName);
      } catch (e) {
        device.connecting = false;
        onDevicesChanged?.call();
        onStatusLog?.call('LAN connect failed: $e');
      }
      return;
    }

    try {
      await _nearby.requestConnection(
        '$_myName|$_myPeerId|$_roomTag',
        device.endpointId,
        onConnectionInitiated: _handleNearbyConnectionInit,
        onConnectionResult: _handleNearbyConnectionResult,
        onDisconnected: _handleNearbyDisconnected,
      );
    } catch (e) {
      device.connecting = false;
      onDevicesChanged?.call();
      onStatusLog?.call('Nearby connect failed: $e');
    }
  }

  void _handleNearbyConnectionInit(String endpointId, ConnectionInfo info) async {
    final parsed = _parseAdvertiseName(info.endpointName);
    if (parsed.room.isNotEmpty && parsed.room != _roomTag) {
      try {
        await _nearby.rejectConnection(endpointId);
      } catch (_) {}
      return;
    }
    final peerId = parsed.peerId.isEmpty ? endpointId : parsed.peerId;
    _endpointToPeerId[endpointId] = peerId;
    _peerIdToEndpoint[peerId] = endpointId;

    discovered[endpointId] = DiscoveredNearbyDevice(
      endpointId: endpointId,
      peerId: peerId,
      displayName: parsed.name,
      mediumLabel: 'Bluetooth · Wi-Fi Direct · Hotspot',
      connecting: true,
    );
    onDevicesChanged?.call();

    try {
      await _nearby.acceptConnection(
        endpointId,
        onPayLoadRecieved: (endId, payload) => _onPayloadReceived(endId, payload),
        onPayloadTransferUpdate: _onPayloadTransferUpdate,
      );
    } catch (e) {
      onStatusLog?.call('Accept nearby failed: $e');
    }
  }

  void _handleNearbyConnectionResult(String endpointId, Status status) {
    final dev = discovered[endpointId];
    final peerId = _endpointToPeerId[endpointId] ?? dev?.peerId ?? endpointId;
    final name = dev?.displayName ?? 'Nearby Peer';

    if (status == Status.CONNECTED) {
      if (dev != null) {
        dev.connecting = false;
        dev.connected = true;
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
      onDevicesChanged?.call();
    }
  }

  void _handleNearbyDisconnected(String endpointId) {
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

  /// Sends a large file natively over Google Nearby Connections (Bluetooth/Wi-Fi Direct/Hotspot)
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
      _lanWsServer!.transform(WebSocketTransformer()).listen(
        (WebSocket ws) {
          _attachLanSocket(ws);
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
          if (room != _roomTag) return;

          final key = 'lan:$pid';
          final existing = discovered[key];
          if (existing == null) {
            discovered[key] = DiscoveredNearbyDevice(
              endpointId: key,
              peerId: pid,
              displayName: name,
              mediumLabel: 'Same Wi-Fi / Hotspot (${dg.address.address})',
              isLanPeer: true,
              host: dg.address.address,
              port: port,
            );
            onDevicesChanged?.call();
            // Auto-connect deterministically if myPeerId < pid so WebRTC upgrades cleanly
            if (_myPeerId.compareTo(pid) < 0) {
              connectToDiscovered(discovered[key]!);
            }
          } else if (existing.host != dg.address.address ||
              existing.port != port ||
              existing.displayName != name) {
            discovered[key] = DiscoveredNearbyDevice(
              endpointId: key,
              peerId: pid,
              displayName: name,
              mediumLabel: 'Same Wi-Fi / Hotspot (${dg.address.address})',
              isLanPeer: true,
              host: dg.address.address,
              port: port,
              connected: existing.connected,
              connecting: existing.connecting,
            );
            onDevicesChanged?.call();
          }
        } catch (_) {}
      });

      _broadcastLanBeacon();
      _udpBroadcastTimer =
          Timer.periodic(const Duration(seconds: 3), (_) => _broadcastLanBeacon());
    } catch (e) {
      onStatusLog?.call('LAN hotspot beacon note: $e');
    }
  }

  void _broadcastLanBeacon() {
    if (!_running || _udpSocket == null || _lanWsPort == null) return;
    final beacon = utf8.encode(jsonEncode({
      'app': 'p2p-room',
      'id': _myPeerId,
      'name': _myName,
      'room': _roomTag,
      'port': _lanWsPort,
    }));
    try {
      _udpSocket!.send(beacon, InternetAddress('255.255.255.255'), _lanUdpPort);
    } catch (_) {}
  }

  void _attachLanSocket(
    WebSocket ws, {
    String? remotePeerIdHint,
    String? remoteNameHint,
  }) {
    String? remotePeerId = remotePeerIdHint;
    bool notifiedConnected = false;
    try {
      ws.add(jsonEncode({
        'type': 'nearby-hello',
        'id': _myPeerId,
        'name': _myName,
      }));
    } catch (_) {}

    void registerPeer(String pid, String name) {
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
        onDevicesChanged?.call();
      }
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

    if (remotePeerId != null) {
      registerPeer(remotePeerId!, remoteNameHint ?? 'Wi-Fi Peer');
    }

    ws.listen(
      (raw) {
        try {
          final msg = jsonDecode(raw as String);
          if (msg is! Map<String, dynamic>) return;
          if (msg['type'] == 'nearby-hello' && msg['id'] is String) {
            final newPid = msg['id'] as String;
            final name = (msg['name'] as String?) ?? 'Wi-Fi Peer';
            remotePeerId = newPid;
            registerPeer(newPid, name);
          } else if (remotePeerId != null) {
            onJsonMessage?.call(remotePeerId!, 'lan:$remotePeerId', msg);
          }
        } catch (_) {}
      },
      onDone: () {
        if (remotePeerId != null &&
            identical(_lanSockets[remotePeerId], ws)) {
          _lanSockets.remove(remotePeerId);
          final dev = discovered['lan:$remotePeerId'];
          if (dev != null) {
            dev.connected = false;
            dev.connecting = false;
            onDevicesChanged?.call();
          }
          onPeerDisconnected?.call(remotePeerId!);
        }
      },
      onError: (_) {
        if (remotePeerId != null &&
            identical(_lanSockets[remotePeerId], ws)) {
          _lanSockets.remove(remotePeerId);
          final dev = discovered['lan:$remotePeerId'];
          if (dev != null) {
            dev.connected = false;
            dev.connecting = false;
            onDevicesChanged?.call();
          }
          onPeerDisconnected?.call(remotePeerId!);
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
