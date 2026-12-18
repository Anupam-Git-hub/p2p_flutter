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
        return '#4 · Legacy';
      case SignalingMode.nearby:
        return '#5 · Offline';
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

  String get label {
    switch (this) {
      case VideoQualityPreset.auto:
        return 'Auto';
      case VideoQualityPreset.q240p:
        return '240p · Low Data';
      case VideoQualityPreset.q480p:
        return '480p · Balanced';
      case VideoQualityPreset.q720p:
        return '720p · HD';
    }
  }

  int get width {
    switch (this) {
      case VideoQualityPreset.q240p:
        return 426;
      case VideoQualityPreset.q480p:
        return 854;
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
  int latencyMs;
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
    this.latencyMs = 0,
    DateTime? lastSeen,
    this.nearbyEndpointId,
    this.lanAddress,
  })  : via = via ?? <String>{},
        lastSeen = lastSeen ?? DateTime.now();

  bool get isConnected =>
      dataChannelOpen ||
      connectionState == 'connected' ||
      nearbyEndpointId != null;
}

class DiscoveredNearbyDevice {
  final String endpointId;
  final String peerId;
  final String displayName;
  final String mediumLabel; // "Bluetooth / Wi-Fi Direct" or "Same Wi-Fi / Hotspot"
  final bool isLanPeer;
  final String? host;
  final int? port;
  bool connecting;
  bool connected;

  DiscoveredNearbyDevice({
    required this.endpointId,
    required this.peerId,
    required this.displayName,
    required this.mediumLabel,
    this.isLanPeer = false,
    this.host,
    this.port,
    this.connecting = false,
    this.connected = false,
  });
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

enum MapTileStyle {
  esriImagery,
  esriStreet,
  openStreetMap,
  openTopoMap,
}

extension MapTileStyleX on MapTileStyle {
  String get label {
    switch (this) {
      case MapTileStyle.esriImagery:
        return 'Satellite (Esri)';
      case MapTileStyle.esriStreet:
        return 'Street (Esri)';
      case MapTileStyle.openStreetMap:
        return 'OpenStreetMap';
      case MapTileStyle.openTopoMap:
        return 'Topo Map';
    }
  }

  String get urlTemplate {
    switch (this) {
      case MapTileStyle.esriImagery:
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
      case MapTileStyle.esriStreet:
        return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}';
      case MapTileStyle.openStreetMap:
        return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
      case MapTileStyle.openTopoMap:
        return 'https://a.tile.opentopomap.org/{z}/{x}/{y}.png';
    }
  }
}

enum TttMode { peer, bot, local }

enum TttVariant { classic, infinity }

enum TttDifficulty { easy, medium, hard }

class TttGameState {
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

  const TttGameState({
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
  });

  int? get fadingIndex {
    if (variant != TttVariant.infinity || winner != null) return null;
    if (turn == 'X' && xMoves.length >= 3) return xMoves.first;
    if (turn == 'O' && oMoves.length >= 3) return oMoves.first;
    return null;
  }

  TttGameState copyWith({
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
  }) {
    return TttGameState(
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
  });
}
