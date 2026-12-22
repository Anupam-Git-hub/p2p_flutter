import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:uuid/uuid.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/p2p_models.dart';
import 'crypto_service.dart';
import 'nearby_transport_service.dart';

class _BrokerConfig {
  final String name;
  final String wsUrl;
  final int port;
  const _BrokerConfig(this.name, this.wsUrl, this.port);
}

/// Wire-compatible signaling across all 5 modes:
/// 1) cf       - Cloudflare Encrypted WebSocket (`p2p-signal.anupampanigrahisupernova.workers.dev`)
/// 2) nearby   - Offline Bluetooth / Wi-Fi Direct / Hotspot / Same-Wi-Fi LAN
/// 3) manual   - QR / Copy-Paste SDP
/// 4) mqtt-enc - 3 encrypted public WSS MQTT brokers
/// 5) mqtt     - 3 legacy open WSS MQTT brokers
class SignalingService {
  static const String _cfHost = 'p2p-signal.anupampanigrahisupernova.workers.dev';
  static const String _cfAppKey = String.fromEnvironment('CF_APP_KEY');
  static const List<_BrokerConfig> _brokers = [
    _BrokerConfig('EMQX', 'wss://broker.emqx.io/mqtt', 8084),
    _BrokerConfig('HiveMQ', 'wss://broker.hivemq.com/mqtt', 8884),
    _BrokerConfig('Mosquitto', 'wss://test.mosquitto.org', 8081),
  ];

  final NearbyTransportService nearby = NearbyTransportService();
  final _uuid = const Uuid();

  SignalingMode _mode = SignalingMode.cf;
  String _myPeerId = '';
  String _myName = '';
  String _room = '';
  RoomCryptoKeys? _crypto;
  String _mqttPrefix = '';

  static String get _cleanAppKey => _cfAppKey.trim();
  static bool get hasBundledAppKey => _cleanAppKey.isNotEmpty;
  String get cfHost => _cfHost;
  int get totalBrokerCount => _brokers.length;
  int get connectedBrokerCount => _connectedMqttBrokers.length;
  List<({String name, String host, String status})> get brokerStatuses =>
      _brokers.map((cfg) {
        final host = Uri.tryParse(cfg.wsUrl)?.host ?? cfg.wsUrl;
        final state = _connectedMqttBrokers.contains(cfg.name)
            ? 'connected'
            : (_failedMqttBrokers.contains(cfg.name) ? 'error' : 'connecting');
        return (name: cfg.name, host: host, status: state);
      }).toList();
  String? get roomHashPrefix =>
      (_crypto != null && _crypto!.roomHash.length >= 8)
          ? _crypto!.roomHash.substring(0, 8)
          : null;

  WebSocketChannel? _cfSocket;
  StreamSubscription? _cfSub;
  Timer? _cfPingTimer;
  Timer? _cfReconnectTimer;
  int _cfAttempts = 0;
  bool _cfHadConnection = false;
  String? _lastCfError;

  final List<({String name, MqttServerClient client})> _mqttClients = [];
  final Set<String> _connectedMqttBrokers = {};
  final Set<String> _failedMqttBrokers = {};
  Timer? _mqttPresenceTimer;
  final Set<String> _seenMids = {};
  bool _disconnecting = false;

  String status = 'idle'; // idle, connecting, connected, error
  String? statusDetail;

  void Function(String newSelfId)? onSelfIdAssigned;
  void Function(String peerId, String name, String via, PeerTransportType transport)?
      onPeerSeen;
  void Function(String peerId)? onPeerLeft;
  void Function(Map<String, dynamic> msg, String via)? onSignalMessage;
  void Function()? onStatusChanged;
  void Function(String text)? onToast;

  Future<void> connect({
    required SignalingMode mode,
    required String myPeerId,
    required String myName,
    required String room,
    required String passphrase,
  }) async {
    await disconnect();
    _mode = mode;
    _myPeerId = myPeerId;
    _myName = myName;
    _room = CryptoService.sanitizeRoomName(room);
    _seenMids.clear();
    _cfAttempts = 0;
    _cfHadConnection = false;
    _lastCfError = null;

    if (mode.requiresCrypto) {
      status = 'connecting';
      statusDetail = 'Deriving room encryption key...';
      onStatusChanged?.call();
      _crypto = await CryptoService.deriveRoomKeys(_room, passphrase);
    } else {
      _crypto = null;
    }

    if (mode == SignalingMode.cf) {
      _connectCloudflare();
    } else if (mode == SignalingMode.mqttEnc || mode == SignalingMode.mqtt) {
      _mqttPrefix = mode == SignalingMode.mqttEnc
          ? 'webrtc-mesh-e1/${_crypto!.roomHash}'
          : 'webrtc-mesh/$_room';
      await _connectMqttBrokers();
    } else if (mode == SignalingMode.nearby) {
      status = 'connecting';
      statusDetail = 'Starting Bluetooth, Wi-Fi Direct & Hotspot radar...';
      onStatusChanged?.call();
      nearby.onStatusLog = (msg) {
        statusDetail = msg;
        onStatusChanged?.call();
      };
      await nearby.start(
        myPeerId: _myPeerId,
        myName: _myName,
        roomName: _room,
      );
      status = 'connected';
      if (nearby.radioError != null) {
        statusDetail = nearby.radioError;
      } else if (!nearby.isAdvertising && !nearby.isDiscovering) {
        statusDetail = 'Wi-Fi / Hotspot LAN active (Bluetooth radar inactive)';
      } else {
        statusDetail = 'Searching Bluetooth · Wi-Fi Direct · Hotspot LAN';
      }
      onStatusChanged?.call();
    } else {
      status = 'connected';
      statusDetail = 'Manual QR / Copy-Paste ready (no server)';
      onStatusChanged?.call();
    }
  }

  Future<void> disconnect() async {
    _disconnecting = true;
    _cfPingTimer?.cancel();
    _cfReconnectTimer?.cancel();
    _mqttPresenceTimer?.cancel();
    await _cfSub?.cancel();
    _cfSub = null;
    try {
      await _cfSocket?.sink.close();
    } catch (_) {}
    _cfSocket = null;
    _cfAttempts = 0;
    _cfHadConnection = false;
    _lastCfError = null;

    if ((_mode == SignalingMode.mqttEnc || _mode == SignalingMode.mqtt) &&
        _myPeerId.isNotEmpty &&
        _mqttPrefix.isNotEmpty &&
        _connectedMqttBrokers.isNotEmpty) {
      try {
        _publishMqtt('$_mqttPrefix/presence', {
          'type': 'leave',
          'id': _myPeerId,
          'bye': true,
        });
        await Future.delayed(const Duration(milliseconds: 120));
      } catch (_) {}
    }

    for (final entry in _mqttClients) {
      try {
        entry.client.autoReconnect = false;
        entry.client.disconnect();
      } catch (_) {}
    }
    _mqttClients.clear();
    _connectedMqttBrokers.clear();
    _failedMqttBrokers.clear();
    _crypto = null;
    await nearby.stop();

    status = 'idle';
    statusDetail = null;
    _disconnecting = false;
    onStatusChanged?.call();
  }

  String _formatCfError(Object err) {
    final s = err.toString();
    if (s.contains('403')) {
      return _cleanAppKey.isEmpty
          ? 'HTTP 403 rejected (CF_APP_KEY not bundled in APK or Origin blocked on server)'
          : 'HTTP 403 rejected (Worker APP_KEY mismatch or Origin check blocking Android)';
    }
    if (s.contains('401')) {
      return 'HTTP 401 unauthorized from Cloudflare relay';
    }
    if (s.contains('429')) {
      return 'HTTP 429 rate/quota limit reached on Cloudflare relay';
    }
    return s.length > 140 ? '${s.substring(0, 140)}…' : s;
  }

  void _connectCloudflare() {
    if (_crypto == null) return;
    _cfAttempts += 1;
    status = _lastCfError != null && _cfAttempts > 1 ? 'error' : 'connecting';
    statusDetail = _lastCfError != null && _cfAttempts > 1
        ? 'Cloudflare retry #$_cfAttempts (${_lastCfError!})'
        : 'Connecting to Cloudflare Relay...';
    onStatusChanged?.call();

    final uri = Uri.parse('wss://$_cfHost/ws/${_crypto!.roomHash}');
    try {
      final appKey = _cleanAppKey;
      final headers = <String, dynamic>{
        'User-Agent': 'P2PRoom-Android/1.0',
        if (appKey.isNotEmpty) 'X-App-Key': appKey,
      };
      final channel = IOWebSocketChannel.connect(
        uri,
        headers: headers,
      );
      _cfSocket = channel;
      _cfSub = channel.stream.listen(
        (raw) => _handleCfMessage(raw),
        onDone: () {
          if (_disconnecting || _cfSocket != channel) return;
          _cfPingTimer?.cancel();
          if (_mode == SignalingMode.cf && _crypto != null) {
            if (_lastCfError != null && _cfAttempts >= 2) {
              status = 'error';
              statusDetail = _lastCfError;
              if (_cfAttempts == 2) {
                onToast?.call(
                  'Cloudflare WebSocket failed ($_lastCfError). Try switching to Encrypted MQTT.',
                );
              }
            } else {
              status = 'connecting';
              statusDetail = _lastCfError ?? 'Reconnecting to Cloudflare Relay...';
            }
            onStatusChanged?.call();
            final delaySec = (_cfAttempts >= 3 ? 6 : 3);
            _cfReconnectTimer?.cancel();
            _cfReconnectTimer =
                Timer(Duration(seconds: delaySec), _connectCloudflare);
          }
        },
        onError: (err) {
          if (_disconnecting || _cfSocket != channel) return;
          _cfPingTimer?.cancel();
          _lastCfError = _formatCfError(err);
          status = 'error';
          statusDetail = _lastCfError;
          onStatusChanged?.call();
        },
      );

      unawaited(channel.ready.then((_) {
        if (_disconnecting || _cfSocket != channel) return;
        _cfHadConnection = true;
        _cfAttempts = 0;
        _lastCfError = null;
        // HTML sends plain string "ping" every 25s once socket is open
        _cfPingTimer?.cancel();
        _cfPingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
          if (_disconnecting || _cfSocket != channel) return;
          try {
            channel.sink.add('ping');
          } catch (_) {}
        });
      }).catchError((err) {
        if (_disconnecting || _cfSocket != channel) return;
        _lastCfError = _formatCfError(err);
        status = 'error';
        statusDetail = _lastCfError;
        if (_cfAttempts == 2 && !_cfHadConnection) {
          onToast?.call(
            'Cloudflare blocked or unreachable ($_lastCfError). Try Encrypted MQTT.',
          );
        }
        onStatusChanged?.call();
      }));
    } catch (e) {
      _lastCfError = _formatCfError(e);
      status = 'error';
      statusDetail = _lastCfError;
      onStatusChanged?.call();
    }
  }

  void _sendCfHello({String? toPeerId}) {
    if (_cfSocket == null || _crypto == null) return;
    final enc = CryptoService.encryptJson(_crypto!.aesKey, {
      'type': 'hello',
      'name': _myName.isEmpty ? 'Guest' : _myName,
    });
    try {
      if (toPeerId != null) {
        _cfSocket!.sink.add(jsonEncode({
          'type': 'signal',
          'to': toPeerId,
          'payload': enc,
        }));
      } else {
        _cfSocket!.sink.add(jsonEncode({
          'type': 'broadcast',
          'payload': enc,
        }));
      }
    } catch (_) {}
  }

  void _handleCfMessage(dynamic raw) {
    if (_disconnecting || _mode != SignalingMode.cf || _cfSocket == null) return;
    if (raw is! String || _crypto == null) return;
    if (raw == 'pong') return;

    try {
      final msg = jsonDecode(raw);
      if (msg is! Map<String, dynamic>) return;
      final type = msg['type'];

      // Cloudflare Worker assigns our peer ID inside welcome:
      // { type: 'welcome', id: '<id>', peers: ['id1', 'id2', ...] }
      if (type == 'welcome' && msg['id'] is String) {
        final assignedId = (msg['id'] as String).trim();
        if (assignedId.isNotEmpty && assignedId != _myPeerId) {
          _myPeerId = assignedId;
          onSelfIdAssigned?.call(assignedId);
        }
        final peers = msg['peers'];
        final peerListLen = peers is List ? peers.length : 0;
        status = 'connected';
        statusDetail =
            'Encrypted Cloudflare Relay connected ($peerListLen peer(s) in room)';
        onStatusChanged?.call();

        // Broadcast our encrypted display name hello to everyone in the room
        _sendCfHello();

        if (peers is List) {
          for (final p in peers) {
            if (p is String && p.isNotEmpty && p != _myPeerId) {
              onPeerSeen?.call(
                p,
                'Connecting…',
                'Cloudflare WS',
                PeerTransportType.webrtcInternet,
              );
            } else if (p is Map<String, dynamic> && p['id'] is String) {
              final pid = p['id'] as String;
              if (pid != _myPeerId) {
                onPeerSeen?.call(
                  pid,
                  'Connecting…',
                  'Cloudflare WS',
                  PeerTransportType.webrtcInternet,
                );
              }
            }
          }
        }
      } else if (type == 'peer-joined' && msg['id'] is String) {
        final pid = msg['id'] as String;
        if (pid.isEmpty || pid == _myPeerId) return;
        statusDetail = 'Encrypted Cloudflare Relay connected (peer joined)';
        onPeerSeen?.call(
          pid,
          'Connecting…',
          'Cloudflare WS',
          PeerTransportType.webrtcInternet,
        );
        _sendCfHello(toPeerId: pid);
      } else if (type == 'peer-left' && msg['id'] is String) {
        onPeerLeft?.call(msg['id'] as String);
      } else if ((type == 'signal' || type == 'broadcast') &&
          msg['from'] is String &&
          msg['payload'] is String) {
        final from = msg['from'] as String;
        if (from.isEmpty || from == _myPeerId) return;
        final dec = CryptoService.decryptJson(_crypto!.aesKey, msg['payload'] as String);
        if (dec == null) return;
        if (dec['type'] == 'hello') {
          onPeerSeen?.call(
            from,
            (dec['name'] as String?)?.trim().isNotEmpty == true
                ? (dec['name'] as String).trim()
                : 'Guest',
            'Cloudflare WS',
            PeerTransportType.webrtcInternet,
          );
        } else if (type == 'signal') {
          onSignalMessage?.call({...dec, 'from': from}, 'Cloudflare WS');
        }
      }
    } catch (_) {}
  }

  Future<void> _connectMqttBrokers() async {
    status = 'connecting';
    statusDetail = 'Connecting to 3 MQTT brokers...';
    _connectedMqttBrokers.clear();
    _failedMqttBrokers.clear();
    onStatusChanged?.call();

    for (final cfg in _brokers) {
      final cid = '${_myPeerId}_${_uuid.v4().substring(0, 4)}';
      final client = MqttServerClient(cfg.wsUrl, cid)
        ..port = cfg.port
        ..useWebSocket = true
        ..websocketProtocols = MqttClientConstants.protocolsSingleDefault
        ..keepAlivePeriod = 30
        ..connectTimeoutPeriod = 8000
        ..autoReconnect = true
        ..logging(on: false);

      final willPayload = _mode == SignalingMode.mqttEnc && _crypto != null
          ? jsonEncode({
              'v': 1,
              'p': CryptoService.encryptJson(
                _crypto!.aesKey,
                {'type': 'leave', 'id': _myPeerId, 'bye': true},
              ),
            })
          : jsonEncode({'type': 'leave', 'id': _myPeerId});

      client.connectionMessage = MqttConnectMessage()
          .withClientIdentifier(cid)
          .withWillTopic('$_mqttPrefix/presence')
          .withWillMessage(willPayload)
          .startClean();

      client.onConnected = () {
        if (_disconnecting) return;
        _failedMqttBrokers.remove(cfg.name);
        _connectedMqttBrokers.add(cfg.name);
        // Subscribe strictly to room presence and our own peer signaling topic
        // so we never intercept signaling meant for other peers in the room.
        client.subscribe('$_mqttPrefix/presence', MqttQos.atMostOnce);
        client.subscribe('$_mqttPrefix/signal/$_myPeerId', MqttQos.atMostOnce);
        status = 'connected';
        statusDetail =
            'MQTT connected (${_connectedMqttBrokers.join(', ')})';
        onStatusChanged?.call();
        _publishMqttPresence();
      };

      client.onDisconnected = () {
        if (_disconnecting) return;
        _connectedMqttBrokers.remove(cfg.name);
        if (_connectedMqttBrokers.isEmpty &&
            (_mode == SignalingMode.mqttEnc || _mode == SignalingMode.mqtt)) {
          status = _failedMqttBrokers.length >= _brokers.length
              ? 'error'
              : 'connecting';
          statusDetail = _failedMqttBrokers.length >= _brokers.length
              ? 'All MQTT brokers unreachable. Check internet or try Cloudflare/QR.'
              : 'Reconnecting to MQTT brokers...';
          onStatusChanged?.call();
        } else if (_connectedMqttBrokers.isNotEmpty) {
          statusDetail =
              'MQTT connected (${_connectedMqttBrokers.join(', ')})';
          onStatusChanged?.call();
        }
      };

      _mqttClients.add((name: cfg.name, client: client));

      unawaited(() async {
        try {
          client.updates?.listen((messages) {
            if (_disconnecting) return;
            for (final m in messages) {
              final pub = m.payload as MqttPublishMessage;
              final str = MqttPublishPayload.bytesToStringAsString(
                  pub.payload.message);
              _handleMqttPayload(m.topic, str, cfg.name);
            }
          });
          await client.connect();
        } catch (_) {
          if (_disconnecting) return;
          _failedMqttBrokers.add(cfg.name);
          if (_connectedMqttBrokers.isEmpty &&
              _failedMqttBrokers.length >= _brokers.length) {
            status = 'error';
            statusDetail =
                'Could not reach EMQX, HiveMQ, or Mosquitto. Try Cloudflare or QR.';
            onToast?.call(
              'All 3 MQTT brokers failed to connect. Try Cloudflare Relay.',
            );
            onStatusChanged?.call();
          }
        }
      }());
    }

    _mqttPresenceTimer =
        Timer.periodic(const Duration(seconds: 5), (_) => _publishMqttPresence());
  }

  void _publishMqttPresence() {
    // HTML ro() sends type: 'alive'
    final msg = {'type': 'alive', 'id': _myPeerId, 'name': _myName};
    _publishMqtt('$_mqttPrefix/presence', msg);
  }

  void _publishMqtt(String topic, Map<String, dynamic> body) {
    final String wire;
    if (_mode == SignalingMode.mqttEnc && _crypto != null) {
      wire = jsonEncode({
        'v': 1,
        'p': CryptoService.encryptJson(_crypto!.aesKey, body),
      });
    } else {
      wire = jsonEncode(body);
    }

    final builder = MqttClientPayloadBuilder()..addUTF8String(wire);
    for (final entry in _mqttClients) {
      if (entry.client.connectionStatus?.state == MqttConnectionState.connected) {
        try {
          entry.client.publishMessage(topic, MqttQos.atMostOnce, builder.payload!);
        } catch (_) {}
      }
    }
  }

  void _handleMqttPayload(String topic, String raw, String brokerName) {
    if (_disconnecting ||
        (_mode != SignalingMode.mqttEnc && _mode != SignalingMode.mqtt)) {
      return;
    }
    try {
      final isPresenceTopic = topic == '$_mqttPrefix/presence';
      final isMySignalTopic = topic == '$_mqttPrefix/signal/$_myPeerId';
      if (!isPresenceTopic && !isMySignalTopic) return;

      final outer = jsonDecode(raw);
      if (outer is! Map<String, dynamic>) return;
      Map<String, dynamic>? inner;
      if (_mode == SignalingMode.mqttEnc && _crypto != null) {
        if (outer['v'] != 1 || outer['p'] is! String) return;
        inner = CryptoService.decryptJson(_crypto!.aesKey, outer['p'] as String);
      } else {
        inner = outer;
      }
      if (inner == null) return;

      if (isPresenceTopic) {
        final pid = inner['id'];
        if (pid is! String || pid == _myPeerId) return;
        if (inner['type'] == 'leave') {
          onPeerLeft?.call(pid);
        } else if (inner['type'] == 'alive' || inner['type'] == 'hello') {
          onPeerSeen?.call(
            pid,
            (inner['name'] as String?) ?? 'Guest',
            brokerName,
            PeerTransportType.webrtcInternet,
          );
        }
        return;
      }

      final from = inner['from'];
      if (from is String && from == _myPeerId) return;

      final mid = inner['mid'];
      if (mid is String && mid.isNotEmpty) {
        if (_seenMids.contains(mid)) return;
        _seenMids.add(mid);
        if (_seenMids.length > 3500) {
          _seenMids.remove(_seenMids.first);
        }
      }
      onSignalMessage?.call(inner, brokerName);
    } catch (_) {}
  }

  Future<void> sendSignal(String targetPeerId, Map<String, dynamic> body) async {
    if (_mode == SignalingMode.cf && _cfSocket != null && _crypto != null) {
      // HTML sends signal payload directly encrypted without extra 'mid' needed on CF
      final enc = CryptoService.encryptJson(_crypto!.aesKey, body);
      try {
        _cfSocket!.sink.add(jsonEncode({
          'type': 'signal',
          'to': targetPeerId,
          'payload': enc,
        }));
      } catch (_) {}
      return;
    }

    final full = {
      ...body,
      'from': _myPeerId,
      'name': _myName,
      'mid': _uuid.v4(),
    };

    if (_mode == SignalingMode.mqttEnc || _mode == SignalingMode.mqtt) {
      _publishMqtt('$_mqttPrefix/signal/$targetPeerId', full);
    } else if (_mode == SignalingMode.nearby) {
      await nearby.sendJsonToPeer(targetPeerId, full);
    }
  }
}
