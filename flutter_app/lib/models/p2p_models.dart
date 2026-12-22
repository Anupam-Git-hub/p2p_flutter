import 'dart:typed_data';

enum SignalingMode {
  cf,
  nearby,
  manual,
  mqttEnc,
  mqtt,
}

extension SignalingModeX on SignalingMode {
  String get id {
    switch (this) {
      case SignalingMode.cf:
        return 'cf';
      case SignalingMode.nearby:
        return 'nearby';
      case SignalingMode.manual:
        return 'manual';
      case SignalingMode.mqttEnc:
        return 'mqtt-enc';
      case SignalingMode.mqtt:
        return 'mqtt';
    }
  }

  static SignalingMode fromId(String? id) {
    switch (id) {
      case 'nearby':
        return SignalingMode.nearby;
      case 'manual':
        return SignalingMode.manual;
      case 'mqtt-enc':
        return SignalingMode.mqttEnc;
      case 'mqtt':
        return SignalingMode.mqtt;
      case 'cf':
      default:
        return SignalingMode.cf;
    }
  }

  String get title {
    switch (this) {
      case SignalingMode.cf:
        return "Anupam's Cloudflare WebSocket Server";
      case SignalingMode.manual:
        return 'Manual Copy-Paste / QR';
      case SignalingMode.mqttEnc:
        return 'Public Brokers (Encrypted)';
      case SignalingMode.mqtt:
        return 'Default Public Brokers (Legacy)';
      case SignalingMode.nearby:
        return 'Nearby Offline (Bluetooth · Wi-Fi · Hotspot)';
    }
  }

  String get subtitle {
    switch (this) {
      case SignalingMode.cf:
        return 'Encrypted WebSocket signaling · Browser & App compatible';
      case SignalingMode.manual:
        return 'Pair via link, code, or QR — no server contacted';
      case SignalingMode.mqttEnc:
        return 'EMQX · HiveMQ · Mosquitto encrypted handshakes';
      case SignalingMode.mqtt:
        return 'Open MQTT for legacy compatibility';
      case SignalingMode.nearby:
        return 'Zero internet needed · Bluetooth, Wi-Fi Direct & Hotspot';
    }
  }

  String get badge {
    switch (this) {
      case SignalingMode.cf:
        return '#1 · Best';
      case SignalingMode.manual:
        return '#2 · High privacy';
      case SignalingMode.mqttEnc:
        return '#3 · Good';
      case SignalingMode.mqtt:
        return '#4 · Least preferred';
      case SignalingMode.nearby:
        return '#5 · Offline (App only)';
    }
  }

  String get summary {
    switch (this) {
      case SignalingMode.cf:
        return 'Private WebSocket relay. Room, name, and passphrase stay encrypted.';
      case SignalingMode.manual:
        return 'Pair via link, code, or QR — no server contacted.';
      case SignalingMode.mqttEnc:
        return 'Shared MQTT backup with encrypted handshakes.';
      case SignalingMode.mqtt:
        return 'Open MQTT for older copies of the web file. Not private.';
      case SignalingMode.nearby:
        return 'Offline Bluetooth, Wi-Fi Direct & Mobile Hotspot transfer (no internet needed).';
    }
  }

  String get worksIn {
    switch (this) {
      case SignalingMode.cf:
        return 'Everyday Wi-Fi & mobile (WSS/HTTPS). Media stays direct P2P.';
      case SignalingMode.manual:
        return 'Same Wi-Fi (even offline) or any chat app; web & Android.';
      case SignalingMode.mqttEnc:
        return 'Backup when Cloudflare is down or full.';
      case SignalingMode.mqtt:
        return 'Older copies or HTTP-only; avoid for private rooms or live map.';
      case SignalingMode.nearby:
        return 'Android-to-Android nearby sharing, plus Same Wi-Fi / Hotspot LAN.';
    }
  }

  String get mayFailIn {
    switch (this) {
      case SignalingMode.cf:
        return 'Offline, full room, missing App Key, or daily quota reached.';
      case SignalingMode.manual:
        return 'Must pair each peer manually; no reusable room link.';
      case SignalingMode.mqttEnc:
        return 'Broker drops, throttling, or blocked MQTT ports.';
      case SignalingMode.mqtt:
        return 'Broker drops or blocked ports; room & names are public.';
      case SignalingMode.nearby:
        return 'Web browser peers (browsers cannot use Bluetooth/Wi-Fi Direct Nearby).';
    }
  }

  String get limitSummary {
    switch (this) {
      case SignalingMode.cf:
        return '100k req/day · 13k GB-s/day (00:00 UTC) · max 16/room';
      case SignalingMode.manual:
        return 'No daily limit';
      case SignalingMode.mqttEnc:
      case SignalingMode.mqtt:
        return 'No personal quota · fair-use';
      case SignalingMode.nearby:
        return 'No server · No internet required';
    }
  }

  bool get requiresCrypto =>
      this == SignalingMode.cf || this == SignalingMode.mqttEnc;

  bool get usesRoom => this != SignalingMode.manual;
}

enum VideoQualityPreset { auto, q240p, q480p, q720p }

extension VideoQualityPresetX on VideoQualityPreset {
  String get id {
    switch (this) {
      case VideoQualityPreset.auto:
        return 'auto';
      case VideoQualityPreset.q240p:
        return '240p';
      case VideoQualityPreset.q480p:
        return '480p';
      case VideoQualityPreset.q720p:
        return '720p';
    }
  }

  String get shortLabel {
    switch (this) {
      case VideoQualityPreset.auto:
        return 'Auto';
      case VideoQualityPreset.q240p:
        return '240p';
      case VideoQualityPreset.q480p:
        return '480p';
      case VideoQualityPreset.q720p:
        return '720p';
    }
  }

  String get bitrateLabel {
    switch (this) {
      case VideoQualityPreset.auto:
        return 'Adaptive';
      case VideoQualityPreset.q240p:
        return '250 kbps';
      case VideoQualityPreset.q480p:
        return '500 kbps';
      case VideoQualityPreset.q720p:
        return '1.2 Mbps';
    }
  }

  String get label => '$shortLabel · $bitrateLabel';

  int get width {
    switch (this) {
      case VideoQualityPreset.q240p:
        return 320;
      case VideoQualityPreset.q480p:
        return 640;
      case VideoQualityPreset.q720p:
      case VideoQualityPreset.auto:
        return 1280;
    }
  }

  int get height {
    switch (this) {
      case VideoQualityPreset.q240p:
        return 240;
      case VideoQualityPreset.q480p:
        return 480;
      case VideoQualityPreset.q720p:
      case VideoQualityPreset.auto:
        return 720;
    }
  }

  int get fps {
    switch (this) {
      case VideoQualityPreset.q240p:
        return 20;
      case VideoQualityPreset.q480p:
        return 24;
      case VideoQualityPreset.q720p:
      case VideoQualityPreset.auto:
        return 30;
    }
  }

  int? get maxBitrateBps {
    switch (this) {
      case VideoQualityPreset.q240p:
        return 250000;
      case VideoQualityPreset.q480p:
        return 500000;
      case VideoQualityPreset.q720p:
        return 1200000;
      case VideoQualityPreset.auto:
        return null;
    }
  }
}

enum AudioOutputRoute { speaker, earpiece, bluetooth }

extension AudioOutputRouteX on AudioOutputRoute {
  String get id => switch (this) {
        AudioOutputRoute.speaker => 'speaker',
        AudioOutputRoute.earpiece => 'earpiece',
        AudioOutputRoute.bluetooth => 'bluetooth',
      };

  String get label => switch (this) {
        AudioOutputRoute.speaker => 'Speaker',
        AudioOutputRoute.earpiece => 'Earpiece',
        AudioOutputRoute.bluetooth => 'Bluetooth',
      };

  static AudioOutputRoute fromId(String? id) => switch (id) {
        'earpiece' => AudioOutputRoute.earpiece,
        'bluetooth' => AudioOutputRoute.bluetooth,
        _ => AudioOutputRoute.speaker,
      };
}

class CallStatsSnapshot {
  final double outKbps;
  final double inKbps;
  final int rttMs;
  final double packetLossPct;
  final String resolution;
  final String routeLabel;
  final DateTime updatedAt;

  const CallStatsSnapshot({
    this.outKbps = 0,
    this.inKbps = 0,
    this.rttMs = 0,
    this.packetLossPct = 0,
    this.resolution = '',
    this.routeLabel = '',
    required this.updatedAt,
  });
}

enum PeerTransportType {
  webrtcInternet,
  webrtcLan,
  nearbyBluetoothWifi,
}

class PeerInfo {
  final String id;
  String name;
  Set<String> via;
  PeerTransportType transport;
  String connectionState; // new, connecting, connected, disconnected, failed
  bool dataChannelOpen;
  bool inCall;
  bool micMuted;
  bool camMuted;
  bool screenSharing;
  bool supportsRtcSignal;
  bool supportsBinFile;
  bool supportsResume;
  int latencyMs;
  String? ipFamily; // 'IPv6' or 'IPv4'
  String? candidateType; // 'host', 'srflx', 'prflx', 'relay'
  DateTime lastSeen;
  String? nearbyEndpointId;
  String? lanAddress;

  PeerInfo({
    required this.id,
    required this.name,
    Set<String>? via,
    this.transport = PeerTransportType.webrtcInternet,
    this.connectionState = 'new',
    this.dataChannelOpen = false,
    this.inCall = false,
    this.micMuted = false,
    this.camMuted = false,
    this.screenSharing = false,
    this.supportsRtcSignal = true,
    this.supportsBinFile = true,
    this.supportsResume = false,
    this.latencyMs = 0,
    this.ipFamily,
    this.candidateType,
    DateTime? lastSeen,
    this.nearbyEndpointId,
    this.lanAddress,
  })  : via = via ?? <String>{},
        lastSeen = lastSeen ?? DateTime.now();

  bool get isConnected =>
      dataChannelOpen ||
      connectionState == 'connected' ||
      nearbyEndpointId != null;

  String get initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
}

class DiscoveredNearbyDevice {
  final String endpointId;
  final String peerId;
  final String displayName;
  final String roomTag;
  final String mediumLabel; // "Bluetooth · Wi-Fi Direct" or "Same Wi-Fi / Hotspot"
  final bool isLanPeer;
  final String? host;
  final int? port;
  DateTime lastSeenAt;
  bool connecting; // waiting for remote accept
  bool connected;
  String? lastError;

  DiscoveredNearbyDevice({
    required this.endpointId,
    required this.peerId,
    required this.displayName,
    this.roomTag = '',
    required this.mediumLabel,
    this.isLanPeer = false,
    this.host,
    this.port,
    DateTime? lastSeenAt,
    this.connecting = false,
    this.connected = false,
    this.lastError,
  }) : lastSeenAt = lastSeenAt ?? DateTime.now();
}

class IncomingNearbyPairRequest {
  final String requestId; // Nearby endpointId or 'lan:$peerId'
  final String peerId;
  final String peerName;
  final String roomTag;
  final String mediumLabel;
  final bool isLan;
  final String? authToken;
  final DateTime requestedAt;

  IncomingNearbyPairRequest({
    required this.requestId,
    required this.peerId,
    required this.peerName,
    this.roomTag = '',
    required this.mediumLabel,
    required this.isLan,
    this.authToken,
    DateTime? requestedAt,
  }) : requestedAt = requestedAt ?? DateTime.now();
}

enum ChatMessageKind { text, file, voiceNote, system }

class ChatMessage {
  final String id;
  final String thread; // 'room' or peerId
  final String senderId;
  final String senderName;
  final bool isSelf;
  final ChatMessageKind kind;
  final String text;
  final DateTime timestamp;
  final String? fileName;
  final String? mimeType;
  final int? fileSize;
  final String? localFilePath;
  final String? textPreview;
  final String? transferId;
  final String? replyToId;
  final String? replyToSender;
  final String? replyToPreview;
  final Map<String, Set<String>> reactions; // emoji -> Set<peerId>

  ChatMessage({
    required this.id,
    required this.thread,
    required this.senderId,
    required this.senderName,
    required this.isSelf,
    this.kind = ChatMessageKind.text,
    this.text = '',
    DateTime? timestamp,
    this.fileName,
    this.mimeType,
    this.fileSize,
    this.localFilePath,
    this.textPreview,
    this.transferId,
    this.replyToId,
    this.replyToSender,
    this.replyToPreview,
    Map<String, Set<String>>? reactions,
  })  : timestamp = timestamp ?? DateTime.now(),
        reactions = reactions ?? <String, Set<String>>{};
}

class ClipboardSnippet {
  final String id;
  final String text;
  final String senderId;
  final String senderName;
  final bool isSelf;
  final DateTime timestamp;

  ClipboardSnippet({
    required this.id,
    required this.text,
    required this.senderId,
    required this.senderName,
    required this.isSelf,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

enum TransferDirection { sending, receiving }

enum TransferStatus {
  pendingOffer,
  transferring,
  completed,
  declined,
  cancelled,
  failed,
}

enum TransferChannelKind { webrtcInternet, nearbyOffline, lanWifi }

class FileTransferItem {
  final String id;
  final String transferId;
  final String peerId;
  final String peerName;
  final String thread;
  final String fileName;
  final String mimeType;
  final int totalBytes;
  final TransferDirection direction;
  final TransferChannelKind channelKind;
  TransferStatus status;
  int transferredBytes;
  double speedBps;
  String? localPath;
  String? partialPath;
  String? sourcePath;
  bool canResume;
  bool peerSupportsResume;
  String? errorMessage;
  final DateTime createdAt;

  FileTransferItem({
    required this.id,
    required this.transferId,
    required this.peerId,
    required this.peerName,
    required this.thread,
    required this.fileName,
    required this.mimeType,
    required this.totalBytes,
    required this.direction,
    required this.channelKind,
    this.status = TransferStatus.transferring,
    this.transferredBytes = 0,
    this.speedBps = 0,
    this.localPath,
    this.partialPath,
    this.sourcePath,
    this.canResume = false,
    this.peerSupportsResume = false,
    this.errorMessage,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  double get progress =>
      totalBytes <= 0 ? 1.0 : (transferredBytes / totalBytes).clamp(0.0, 1.0);

  Duration? get eta {
    if (speedBps <= 1 || transferredBytes >= totalBytes) return null;
    final rem = totalBytes - transferredBytes;
    return Duration(seconds: (rem / speedBps).ceil());
  }
}

class LocationPin {
  final String peerId;
  final String name;
  final double lat;
  final double lng;
  final double accuracy;
  final DateTime updatedAt;
  final bool isSelf;

  LocationPin({
    required this.peerId,
    required this.name,
    required this.lat,
    required this.lng,
    required this.accuracy,
    required this.updatedAt,
    required this.isSelf,
  });
}

class MeetupPin {
  final double lat;
  final double lng;
  final String label;
  final String setById;
  final String setByName;
  final DateTime updatedAt;
  final bool isSelf;

  const MeetupPin({
    required this.lat,
    required this.lng,
    required this.label,
    required this.setById,
    required this.setByName,
    required this.updatedAt,
    required this.isSelf,
  });
}

enum MapTileStyle {
  esriImagery,
  esriHybrid,
  esriStreet,
  openStreetMap,
  openTopoMap,
}

extension MapTileStyleX on MapTileStyle {
  String get label {
    switch (this) {
      case MapTileStyle.esriImagery:
        return 'Satellite';
      case MapTileStyle.esriHybrid:
        return 'Hybrid';
      case MapTileStyle.esriStreet:
        return 'Street';
      case MapTileStyle.openStreetMap:
        return 'OpenStreetMap';
      case MapTileStyle.openTopoMap:
        return 'Topo';
    }
  }

  String get urlTemplate {
    switch (this) {
      case MapTileStyle.esriImagery:
      case MapTileStyle.esriHybrid:
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
      case MapTileStyle.esriStreet:
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';
      case MapTileStyle.openStreetMap:
        return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
      case MapTileStyle.openTopoMap:
        return 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png';
    }
  }

  String? get overlayUrlTemplate {
    if (this == MapTileStyle.esriHybrid) {
      return 'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}';
    }
    return null;
  }
}

enum TttMode { peer, bot, local }

enum TttVariant { classic, infinity }

enum TttDifficulty { easy, medium, hard }

class TttInvite {
  final String gameId;
  final String peerId;
  final String peerName;
  final TttVariant variant;

  const TttInvite({
    required this.gameId,
    required this.peerId,
    required this.peerName,
    required this.variant,
  });
}

class TttGameState {
  final String gameId;
  final TttMode mode;
  final TttVariant variant;
  final TttDifficulty difficulty;
  final List<String?> board; // 9 cells: 'X', 'O', or null
  final List<int> xMoves; // order of X positions for Infinity mode
  final List<int> oMoves;
  final String turn; // 'X' or 'O'
  final String? winner; // 'X', 'O', 'draw', or null
  final List<int> winningLine;
  final String? opponentId;
  final String? opponentName;
  final String myMark; // 'X' or 'O'
  final int xScore;
  final int oScore;
  final int draws;
  final int round;
  final int seq;
  final bool rematchMe;
  final bool rematchPeer;

  const TttGameState({
    this.gameId = '',
    this.mode = TttMode.bot,
    this.variant = TttVariant.classic,
    this.difficulty = TttDifficulty.medium,
    this.board = const [null, null, null, null, null, null, null, null, null],
    this.xMoves = const [],
    this.oMoves = const [],
    this.turn = 'X',
    this.winner,
    this.winningLine = const [],
    this.opponentId,
    this.opponentName,
    this.myMark = 'X',
    this.xScore = 0,
    this.oScore = 0,
    this.draws = 0,
    this.round = 1,
    this.seq = 0,
    this.rematchMe = false,
    this.rematchPeer = false,
  });

  int? get fadingIndex {
    if (variant != TttVariant.infinity || winner != null) return null;
    if (turn == 'X' && xMoves.length >= 3) return xMoves.first;
    if (turn == 'O' && oMoves.length >= 3) return oMoves.first;
    return null;
  }

  TttGameState copyWith({
    String? gameId,
    TttMode? mode,
    TttVariant? variant,
    TttDifficulty? difficulty,
    List<String?>? board,
    List<int>? xMoves,
    List<int>? oMoves,
    String? turn,
    String? winner,
    bool clearWinner = false,
    List<int>? winningLine,
    String? opponentId,
    bool clearOpponent = false,
    String? opponentName,
    String? myMark,
    int? xScore,
    int? oScore,
    int? draws,
    int? round,
    int? seq,
    bool? rematchMe,
    bool? rematchPeer,
  }) {
    return TttGameState(
      gameId: gameId ?? this.gameId,
      mode: mode ?? this.mode,
      variant: variant ?? this.variant,
      difficulty: difficulty ?? this.difficulty,
      board: board ?? this.board,
      xMoves: xMoves ?? this.xMoves,
      oMoves: oMoves ?? this.oMoves,
      turn: turn ?? this.turn,
      winner: clearWinner ? null : (winner ?? this.winner),
      winningLine: winningLine ?? this.winningLine,
      opponentId: clearOpponent ? null : (opponentId ?? this.opponentId),
      opponentName: clearOpponent ? null : (opponentName ?? this.opponentName),
      myMark: myMark ?? this.myMark,
      xScore: xScore ?? this.xScore,
      oScore: oScore ?? this.oScore,
      draws: draws ?? this.draws,
      round: round ?? this.round,
      seq: seq ?? this.seq,
      rematchMe: rematchMe ?? this.rematchMe,
      rematchPeer: rematchPeer ?? this.rematchPeer,
    );
  }
}

class IncomingCallInvite {
  final String peerId;
  final String peerName;
  final bool video;
  final DateTime receivedAt;

  IncomingCallInvite({
    required this.peerId,
    required this.peerName,
    required this.video,
    DateTime? receivedAt,
  }) : receivedAt = receivedAt ?? DateTime.now();
}

class PendingFileOffer {
  final String transferId;
  final String peerId;
  final String peerName;
  final String thread;
  final String fileName;
  final String mimeType;
  final int size;
  final TransferChannelKind channelKind;
  final Uint8List? inlineSmallBytes;
  final bool peerSupportsResume;
  final int existingPartialBytes;
  final String? existingPartialPath;

  PendingFileOffer({
    required this.transferId,
    required this.peerId,
    required this.peerName,
    required this.thread,
    required this.fileName,
    required this.mimeType,
    required this.size,
    required this.channelKind,
    this.inlineSmallBytes,
    this.peerSupportsResume = false,
    this.existingPartialBytes = 0,
    this.existingPartialPath,
  });
}
