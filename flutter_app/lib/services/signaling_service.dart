import 'dart:async';
import 'dart:convert';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:uuid/uuid.dart';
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

/// Manages all 5 signaling modes:
/// 1) cf       - Cloudflare Encrypted WebSocket (`p2p-signal.anupampanigrahisupernova.workers.dev`)
/// 2) nearby   - Offline Bluetooth / Wi-Fi Direct / Hotspot / Same-Wi-Fi LAN
/// 3) manual   - QR / Copy-Paste SDP
/// 4) mqtt-enc - 3 encrypted public WSS MQTT brokers
/// 5) mqtt     - 3 legacy open WSS MQTT brokers
class SignalingService {
  static const String _cfHost = 'p2p-signal.anupampanigrahisupernova.workers.dev';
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

  WebSocketChannel? _cfSocket;
  StreamSubscription? _cfSub;
  Timer? _cfPingTimer;
  Timer? _cfReconnectTimer;

  final List<({String name, MqttServerClient client})> _mqttClients = [];
  Timer? _mqttPresenceTimer;
  final Set<String> _seenMids = {};

  String status = 'idle'; // idle, connecting, connected, error
  String? statusDetail;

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
    _room = room;
    _seenMids.clear();

    if (mode.requiresCrypto) {
      status = 'connecting';
      statusDetail = 'Deriving room encryption key...';
      onStatusChanged?.call();
      _crypto = await CryptoService.deriveRoomKeys(room, passphrase);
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
      statusDetail = 'Scanning Bluetooth, Wi-Fi Direct & Hotspot...';
      onStatusChanged?.call();
      await nearby.start(
        myPeerId: _myPeerId,
        myName: _myName,
        roomName: _room.isEmpty ? 'nearby-open' : _room,
      );
      status = 'connected';
      statusDetail = 'Nearby Radar active (Bluetooth · Wi-Fi · Hotspot)';
      onStatusChanged?.call();
    } else {
      status = 'connected';
      statusDetail = 'Manual QR / Copy-Paste ready (no server)';
      onStatusChanged?.call();
    }
  }

  Future<void> disconnect() async {
    _cfPingTimer?.cancel();
    _cfReconnectTimer?.cancel();
    _mqttPresenceTimer?.cancel();
    await _cfSub?.cancel();
    try {
      await _cfSocket?.sink.close();
    } catch (_) {}
    _cfSocket = null;

    for (final entry in _mqttClients) {
      try {
        entry.client.disconnect();
      } catch (_) {}
    }
    _mqttClients.clear();
    await nearby.stop();

    status = 'idle';
    statusDetail = null;
    onStatusChanged?.call();
  }

  void _connectCloudflare() {
    if (_crypto == null) return;
    status = 'connecting';
    statusDetail = 'Connecting to Cloudflare Relay...';
    onStatusChanged?.call();

    final uri = Uri.parse('wss://$_cfHost/ws/${_crypto!.roomHash}');
    try {
      _cfSocket = WebSocketChannel.connect(uri);
      _cfSub = _cfSocket!.stream.listen(
        (raw) => _handleCfMessage(raw),
        onDone: () {
          _cfPingTimer?.cancel();
          if (_mode == SignalingMode.cf && _crypto != null) {
            status = 'connecting';
            statusDetail = 'Reconnecting to Cloudflare Relay...';
            onStatusChanged?.call();
            _cfReconnectTimer = Timer(const Duration(seconds: 3), _connectCloudflare);
          }
        },
        onError: (_) {
          status = 'error';
          statusDetail = 'Cloudflare relay unreachable (check internet or try Nearby/MQTT)';
          onStatusChanged?.call();
        },
      );

      final helloEnc = CryptoService.encryptJson(_crypto!.aesKey, {
        'type': 'hello',
        'id': _myPeerId,
        'name': _myName,
      });

      _cfSocket!.sink.add(jsonEncode({
        'type': 'join',
        'id': _myPeerId,
        'hello': helloEnc,
      }));

      _cfPingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _cfSocket?.sink.add(jsonEncode({'type': 'ping'}));
        } catch (_) {}
      });
    } catch (e) {
      status = 'error';
      statusDetail = 'WebSocket error: $e';
      onStatusChanged?.call();
    }
  }

  void _handleCfMessage(dynamic raw) {
    if (raw is! String || _crypto == null) return;
    try {
      final msg = jsonDecode(raw);
      if (msg is! Map<String, dynamic>) return;
      final type = msg['type'];
      if (type == 'pong') return;

      if (type == 'welcome') {
        status = 'connected';
        statusDetail = 'Encrypted Cloudflare Relay connected';
        onStatusChanged?.call();
        final peers = msg['peers'];
        if (peers is List) {
          for (final p in peers) {
            if (p is Map<String, dynamic> &&
                p['id'] is String &&
                p['hello'] is String) {
              final pid = p['id'] as String;
              if (pid == _myPeerId) continue;
              final dec = CryptoService.decryptJson(_crypto!.aesKey, p['hello'] as String);
              if (dec != null && dec['type'] == 'hello') {
                onPeerSeen?.call(
                  pid,
                  (dec['name'] as String?) ?? 'Guest',
                  'Cloudflare WS',
                  PeerTransportType.webrtcInternet,
                );
              }
            }
          }
        }
      } else if (type == 'peer-joined' && msg['id'] is String) {
        final pid = msg['id'] as String;
        if (pid == _myPeerId) return;
        final hello = msg['hello'];
        if (hello is String) {
          final dec = CryptoService.decryptJson(_crypto!.aesKey, hello);
          if (dec != null && dec['type'] == 'hello') {
            onPeerSeen?.call(
              pid,
              (dec['name'] as String?) ?? 'Guest',
              'Cloudflare WS',
              PeerTransportType.webrtcInternet,
            );
          }
        }
      } else if (type == 'peer-left' && msg['id'] is String) {
        onPeerLeft?.call(msg['id'] as String);
      } else if ((type == 'signal' || type == 'broadcast') &&
          msg['from'] is String &&
          msg['payload'] is String) {
        final from = msg['from'] as String;
        if (from == _myPeerId) return;
        final dec = CryptoService.decryptJson(_crypto!.aesKey, msg['payload'] as String);
        if (dec == null) return;
        if (dec['type'] == 'hello') {
          onPeerSeen?.call(
            from,
            (dec['name'] as String?) ?? 'Guest',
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
        client.subscribe('$_mqttPrefix/presence', MqttQos.atMostOnce);
        client.subscribe('$_mqttPrefix/signal/$_myPeerId', MqttQos.atMostOnce);
        status = 'connected';
        statusDetail = 'MQTT connected (${cfg.name})';
        onStatusChanged?.call();
        _publishMqttPresence();
      };

      _mqttClients.add((name: cfg.name, client: client));

      unawaited(() async {
        try {
          await client.connect();
          client.updates?.listen((messages) {
            for (final m in messages) {
              final pub = m.payload as MqttPublishMessage;
              final str = MqttPublishPayload.bytesToStringAsString(pub.payload.message);
              _handleMqttPayload(m.topic, str, cfg.name);
            }
          });
        } catch (_) {}
      }());
    }

    _mqttPresenceTimer =
        Timer.periodic(const Duration(seconds: 5), (_) => _publishMqttPresence());
  }

  void _publishMqttPresence() {
    final msg = {'type': 'hello', 'id': _myPeerId, 'name': _myName};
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
    try {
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

      if (topic.endsWith('/presence')) {
        final pid = inner['id'];
        if (pid is! String || pid == _myPeerId) return;
        if (inner['type'] == 'leave') {
          onPeerLeft?.call(pid);
        } else if (inner['type'] == 'hello') {
          onPeerSeen?.call(
            pid,
            (inner['name'] as String?) ?? 'Guest',
            brokerName,
            PeerTransportType.webrtcInternet,
          );
        }
        return;
      }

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

  /// Sends a WebRTC signaling message (offer, answer, candidate) to a target peer
  /// over whichever signaling channel is active (Cloudflare WS, MQTT, Nearby LAN/BT).
  Future<void> sendSignal(String targetPeerId, Map<String, dynamic> body) async {
    final full = {
      ...body,
      'from': _myPeerId,
      'name': _myName,
      'mid': _uuid.v4(),
    };

    if (_mode == SignalingMode.cf && _cfSocket != null && _crypto != null) {
      final enc = CryptoService.encryptJson(_crypto!.aesKey, full);
      _cfSocket!.sink.add(jsonEncode({
        'type': 'signal',
        'to': targetPeerId,
        'payload': enc,
      }));
    } else if (_mode == SignalingMode.mqttEnc || _mode == SignalingMode.mqtt) {
      _publishMqtt('$_mqttPrefix/signal/$targetPeerId', full);
    } else if (_mode == SignalingMode.nearby) {
      await nearby.sendJsonToPeer(targetPeerId, full);
    }
  }
}
