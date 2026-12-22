import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/p2p_models.dart';
import '../ui/theme/app_theme.dart';
import 'crypto_service.dart';
import 'signaling_service.dart';
import 'webrtc_service.dart';

class AppController extends ChangeNotifier {
  static const _nativeChannel = MethodChannel('com.p2proom.app/native');
  static const int inlineFileLimitBytes = 10 * 1024 * 1024; // 10 MB

  final SignalingService signaling = SignalingService();
  final WebRtcService webrtc = WebRtcService();
  final AudioRecorder _recorder = AudioRecorder();
  final _uuid = const Uuid();

  // Preferences & session identity
  String myPeerId = '';
  String displayName = '';
  String savedDisplayName = '';
  String roomName = 'p2p-mesh-demo-room-94821';
  String passphrase = '';
  SignalingMode signalingMode = SignalingMode.cf;
  bool darkMode = true;
  AccentPreset accentPreset = AccentPreset.emerald;
  VideoQualityPreset videoQuality = VideoQualityPreset.auto;
  int locationIntervalSec = 15;
  bool locationConsentGiven = false;
  bool tttMuted = false;
  static const String defaultWebSiteBaseUrl =
      'https://anupam-git-hub.github.io/p2p_connect';
  String webSiteBaseUrl = defaultWebSiteBaseUrl;
  bool invitePrefilledFromLink = false;
  String? pendingManualSignalFromLink;

  // Active Room state
  bool inRoom = false;
  bool connecting = false;
  int activeTabIndex = 1; // 0: Nearby & Files, 1: Chat, 2: Calls, 3: Map, 4: Game
  String activeChatThread = 'room';
  int unreadChatCount = 0;
  bool ephemeralMode = false;
  bool isInPipMode = false;
  VoidCallback? onEnterPipCloseOverlays;

  final Map<String, PeerInfo> peers = {};
  final List<ChatMessage> messages = [];
  final List<ClipboardSnippet> clipboardSnippets = [];
  final Map<String, FileTransferItem> transfers = {};
  final List<PendingFileOffer> incomingFileOffers = [];
  final List<String> receivedFilePaths = [];
  final Set<String> savedToDevicePaths = {};
  final Set<String> _ephemeralStagingZips = {};
  final Set<String> _ephemeralVoiceNotes = {};
  final Set<String> _inFlightOfferKeys = {};
  final Map<String, String> _nearbyOutgoingThreads = {};
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  // Typing indicators per thread: thread -> { peerId: (name, timer) }
  final Map<String, Map<String, ({String name, Timer timer})>> _typingMap = {};
  DateTime? _lastTypingSentAt;

  // Call state & audio routing
  bool inCall = false;
  bool callWithVideo = false;
  bool screenShareBusy = false;
  int? _androidSdkInt;
  DateTime? callStartedAt;
  IncomingCallInvite? incomingCall;
  Timer? _callRingTimer;
  Timer? _statsTimer;
  CallStatsSnapshot? latestCallStats;
  AudioOutputRoute audioOutputRoute = AudioOutputRoute.speaker;
  bool bluetoothAvailable = false;
  String? bluetoothDeviceName;
  bool wiredHeadsetAvailable = false;

  // Voice Note recording
  bool isRecordingVoice = false;
  String? _recordingPath;
  DateTime? _recordingStartedAt;

  // Location Map state
  bool sharingLocation = false;
  Timer? _locationTimer;
  final Map<String, LocationPin> locationPins = {};
  MeetupPin? meetupPin;
  MapTileStyle mapTileStyle = MapTileStyle.esriStreet;

  // Tic-Tac-Toe state
  TttGameState ttt = const TttGameState();
  TttInvite? incomingTttInvite;
  TttInvite? outgoingTttInvite;
  final List<String> toasts = [];

  // Nearby & Location hardware / permission readiness
  bool nearbyBluetoothOn = true;
  bool nearbyLocationOn = true;
  bool nearbyWifiOn = true;
  bool nearbyPermissionsGranted = true;
  bool nearbyPermissionPermanentlyDenied = false;
  String? nearbyMissingSummary;
  bool locationServiceDisabled = false;
  bool locationPermissionPermanentlyDenied = false;
  String? permissionSettingsPrompt;

  int get pendingFileOfferCount => incomingFileOffers.length;
  List<IncomingNearbyPairRequest> get incomingNearbyPairs =>
      signaling.nearby.incomingPairRequests.values.toList();

  AppController() {
    myPeerId = 'and_${_uuid.v4().substring(0, 8)}';
    _wireServices();
    _initDeepLinks();
    loadPreferences();
  }

  Future<void> _initDeepLinks() async {
    _nativeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink' && call.arguments is String) {
        applyInviteLink(call.arguments as String);
      } else if (call.method == 'onPipModeChanged') {
        final active = call.arguments == true;
        isInPipMode = active;
        if (active) {
          onEnterPipCloseOverlays?.call();
        }
        notifyListeners();
      } else if (call.method == 'onCallNotificationAction') {
        final action = call.arguments as String?;
        if (action == 'toggleMute' && inCall) {
          unawaited(toggleMic());
        } else if (action == 'endCall' && inCall) {
          unawaited(endCall(notifyPeers: true));
        }
      }
      return null;
    });
    try {
      final initial = await _nativeChannel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.trim().isNotEmpty) {
        applyInviteLink(initial, showFeedback: false);
      }
    } catch (_) {}
  }

  Future<void> loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    savedDisplayName = prefs.getString('displayName') ?? '';
    darkMode = prefs.getBool('darkMode') ?? true;
    accentPreset = AccentPreset.fromId(prefs.getString('accentPreset'));
    AppTheme.activeAccent = accentPreset;
    signalingMode = SignalingModeX.fromId(prefs.getString('signalingMode'));
    locationIntervalSec = prefs.getInt('locInterval') ?? 15;
    locationConsentGiven = prefs.getBool('locConsent') ?? false;
    tttMuted = prefs.getBool('tttMuted') ?? false;
    ephemeralMode = prefs.getBool('ephemeralMode') ?? false;
    final savedSite = (prefs.getString('webSiteBaseUrl') ?? '').trim();
    webSiteBaseUrl = savedSite.isNotEmpty ? savedSite : defaultWebSiteBaseUrl;
    await _cleanupAllTransientCaches(clearNonSavedReceived: false);
    await _refreshSavedFilesList();
    notifyListeners();
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (displayName.trim().isNotEmpty) {
      savedDisplayName = displayName.trim();
      await prefs.setString('displayName', savedDisplayName);
    }
    await prefs.setBool('darkMode', darkMode);
    await prefs.setString('accentPreset', accentPreset.id);
    await prefs.setString('signalingMode', signalingMode.id);
    await prefs.setInt('locInterval', locationIntervalSec);
    await prefs.setBool('locConsent', locationConsentGiven);
    await prefs.setBool('tttMuted', tttMuted);
    await prefs.setBool('ephemeralMode', ephemeralMode);
    await prefs.setString('webSiteBaseUrl', webSiteBaseUrl.trim());
  }

  Future<void> setWebSiteBaseUrl(String url) async {
    final cleaned = url
        .trim()
        .replaceAll(RegExp(r'#.*$'), '')
        .replaceAll(RegExp(r'/+$'), '');
    webSiteBaseUrl = cleaned.isNotEmpty ? cleaned : defaultWebSiteBaseUrl;
    await _savePrefs();
    notifyListeners();
  }

  String buildInviteFragment() {
    final m = signalingMode.id;
    final r = Uri.encodeComponent(CryptoService.sanitizeRoomName(roomName));
    final k = passphrase.trim();
    if (k.isNotEmpty && signalingMode.requiresCrypto) {
      return 'm=$m&room=$r&k=${Uri.encodeComponent(k)}';
    }
    return 'm=$m&room=$r';
  }

  String buildAppDeepLink() => 'p2proom://join#${buildInviteFragment()}';

  String buildWebsiteOrHashInvite() {
    final base = webSiteBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final resolved = base.isNotEmpty ? base : defaultWebSiteBaseUrl;
    return '$resolved/#${buildInviteFragment()}';
  }

  bool applyInviteLink(String rawInput, {bool showFeedback = true}) {
    final raw = rawInput.trim();
    if (raw.isEmpty) return false;

    // Extract first URL if text was shared from Chrome ("Check this out https://...")
    final urlMatch = RegExp(r'(https?://\S+|p2proom://\S+)').firstMatch(raw);
    final candidate = (urlMatch != null ? urlMatch.group(0)! : raw)
        .replaceAll(RegExp(r'[.,;:!?)\]}]+$'), '');

    try {
      final uri = Uri.parse(candidate);
      final looksLikeP2pRoomLink = uri.scheme == 'p2proom' ||
          candidate.contains('#m=') ||
          candidate.contains('?room=') ||
          candidate.contains('&room=') ||
          candidate.contains('#offer=') ||
          candidate.contains('#answer=') ||
          candidate.contains('p2p_connect');
      // Only remember website origin if the link actually looks like a P2P Room invite!
      if (looksLikeP2pRoomLink &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty) {
        final cleanBase = uri.replace(fragment: null, query: null).toString();
        webSiteBaseUrl = cleanBase.replaceAll(RegExp(r'/+$'), '');
        unawaited(_savePrefs());
      }

      final fragStr = uri.fragment.isNotEmpty
          ? uri.fragment
          : (candidate.startsWith('#') ? candidate.substring(1) : '');
      final fragParams = fragStr.contains('=')
          ? Uri.splitQueryString(fragStr)
          : <String, String>{};
      final qParams = uri.queryParameters;

      final offerOrAnswer = (fragParams['offer'] ??
              fragParams['answer'] ??
              qParams['offer'] ??
              qParams['answer'] ??
              '')
          .trim();
      if (offerOrAnswer.isNotEmpty) {
        signalingMode = SignalingMode.manual;
        pendingManualSignalFromLink = offerOrAnswer;
        invitePrefilledFromLink = true;
        if (showFeedback) {
          showToast('Manual QR/link pairing code detected! Open QR Pair to apply.');
        }
        notifyListeners();
        return true;
      }

      // Direct compressed offer/answer token
      if (candidate.startsWith('z.') ||
          candidate.startsWith('r.') ||
          raw.contains('#offer=') ||
          raw.contains('#answer=')) {
        signalingMode = SignalingMode.manual;
        pendingManualSignalFromLink = candidate;
        invitePrefilledFromLink = true;
        if (showFeedback) {
          showToast('Manual signal code loaded from link.');
        }
        notifyListeners();
        return true;
      }

      final m = fragParams['m'] ?? qParams['m'];
      final r = fragParams['room'] ?? qParams['room'];
      final k = fragParams['k'] ?? qParams['k'];

      if (m == null && r == null && k == null) {
        if (showFeedback) showToast('No room parameters found in link.');
        return false;
      }

      if (m != null && m.isNotEmpty) {
        signalingMode = SignalingModeX.fromId(m);
      } else if ((k ?? '').isNotEmpty) {
        signalingMode = SignalingMode.cf;
      } else if (r != null && (fragParams['room'] == null)) {
        signalingMode = SignalingMode.mqtt;
      }

      if (r != null && r.isNotEmpty) {
        roomName = CryptoService.sanitizeRoomName(r);
      }
      if (k != null) {
        passphrase = k;
      }
      invitePrefilledFromLink = true;
      if (showFeedback) {
        showToast(
          inRoom
              ? 'Room invite loaded — leave current room to switch.'
              : 'Prefilled from invite link.',
        );
      }
      notifyListeners();
      return true;
    } catch (_) {
      if (showFeedback) showToast('Could not parse room link.');
      return false;
    }
  }

  void toggleTheme() {
    darkMode = !darkMode;
    _savePrefs();
    notifyListeners();
  }

  void setAccentPreset(AccentPreset preset) {
    if (accentPreset == preset) return;
    accentPreset = preset;
    AppTheme.activeAccent = preset;
    _savePrefs();
    notifyListeners();
  }

  void setTab(int idx) {
    activeTabIndex = idx;
    if (idx == 1) {
      unreadChatCount = 0;
    }
    notifyListeners();
  }

  void toggleEphemeralMode() {
    ephemeralMode = !ephemeralMode;
    unawaited(_savePrefs());
    showToast(
      ephemeralMode
          ? 'Ephemeral mode ON — chats & unsaved temp files clear on leave.'
          : 'Ephemeral mode OFF.',
    );
    notifyListeners();
  }

  ({String words, String digits}) roomSafetyCode() =>
      CryptoService.computeRoomSafetyCode(
        room: roomName,
        passphrase: passphrase,
      );

  ({String words, String digits}) safetyCodeForPeer(String peerId) =>
      CryptoService.computeSafetyFingerprint(
        room: roomName,
        passphrase: passphrase,
        localPeerId: myPeerId,
        remotePeerId: peerId,
      );

  void showToast(String text) {
    if (_disposed) return;
    toasts.add(text);
    if (toasts.length > 4) toasts.removeAt(0);
    notifyListeners();
    Timer(const Duration(seconds: 4), () {
      if (_disposed) return;
      toasts.remove(text);
      notifyListeners();
    });
  }

  void showPermissionSettingsPrompt(String reason) {
    permissionSettingsPrompt = reason;
    notifyListeners();
  }

  void dismissPermissionSettingsPrompt() {
    if (permissionSettingsPrompt == null) return;
    permissionSettingsPrompt = null;
    notifyListeners();
  }

  Future<void> openDeviceAppSettings() async {
    permissionSettingsPrompt = null;
    notifyListeners();
    if (Platform.isAndroid) {
      await openNearbyAppSettings();
    } else {
      await openAppSettings();
    }
  }

  void removeTransfer(String id) {
    if (transfers.remove(id) != null) {
      notifyListeners();
    }
  }

  void registerManualPeer({
    required String peerId,
    required String name,
    String? replaceTempId,
  }) {
    if (replaceTempId != null && replaceTempId != peerId) {
      final prev = peers.remove(replaceTempId);
      if (prev != null && !peers.containsKey(peerId)) {
        peers[peerId] = PeerInfo(
          id: peerId,
          name: name.isNotEmpty ? name : prev.name,
          via: {...prev.via, 'Manual QR'},
          transport: PeerTransportType.webrtcInternet,
          connectionState: prev.connectionState,
          dataChannelOpen: prev.dataChannelOpen,
        );
        notifyListeners();
        return;
      }
    }
    final existing = peers[peerId];
    if (existing == null) {
      peers[peerId] = PeerInfo(
        id: peerId,
        name: name.isNotEmpty ? name : 'Manual Peer',
        via: {'Manual QR'},
        transport: PeerTransportType.webrtcInternet,
      );
    } else if (name.isNotEmpty) {
      existing.name = name;
      existing.via.add('Manual QR');
    }
    notifyListeners();
  }

  void _syncRoomStateToPeer(String peerId) {
    final pin = meetupPin;
    if (pin != null) {
      _dispatchAppPayload(peerId, {
        'type': 'meetup-pin',
        'lat': pin.lat,
        'lng': pin.lng,
        'label': pin.label,
        'senderName': pin.setByName,
        'ts': pin.updatedAt.millisecondsSinceEpoch,
      });
    }
    final myLoc = locationPins[myPeerId];
    if (sharingLocation && myLoc != null) {
      _dispatchAppPayload(peerId, {
        'type': 'location',
        'lat': myLoc.lat,
        'lng': myLoc.lng,
        'acc': myLoc.accuracy,
        'ts': myLoc.updatedAt.millisecondsSinceEpoch,
      });
    }
  }

  void _wireServices() {
    webrtc.onSendSignal = (peerId, signal) async {
      await signaling.sendSignal(peerId, signal);
    };

    webrtc.onPeerConnectionState = (peerId, state) {
      final pInfo = peers[peerId];
      if (pInfo != null) {
        pInfo.connectionState = state;
        pInfo.lastSeen = DateTime.now();
        notifyListeners();
      }
    };

    webrtc.onResetAudioMode = () async {
      if (Platform.isAndroid) {
        try {
          await _nativeChannel.invokeMethod('resetAudioMode');
        } catch (_) {}
      }
    };

    webrtc.onDataChannelState = (peerId, open) {
      final pInfo = peers[peerId];
      if (pInfo != null) {
        pInfo.dataChannelOpen = open;
        if (open) {
          pInfo.connectionState = 'connected';
          _syncRoomStateToPeer(peerId);
        }
        notifyListeners();
      }
    };

    webrtc.onPeerLatency = (peerId, rttMs) {
      final pInfo = peers[peerId];
      if (pInfo != null) {
        pInfo.latencyMs = rttMs;
        notifyListeners();
      }
    };

    webrtc.onPeerRouteInfo = (peerId, ipFamily, candidateType) {
      final pInfo = peers[peerId];
      if (pInfo != null &&
          (pInfo.ipFamily != ipFamily ||
              pInfo.candidateType != candidateType)) {
        pInfo.ipFamily = ipFamily;
        pInfo.candidateType = candidateType;
        notifyListeners();
      }
    };

    webrtc.onRemoteStreamChanged = (peerId, stream) {
      notifyListeners();
    };

    webrtc.onLocalMediaChanged = () {
      notifyListeners();
    };

    webrtc.onScreenShareEnded = () {
      unawaited(_setMediaProjectionForeground(false));
      webrtc.broadcastChatJson({
        'type': 'media-state',
        ..._localMediaStatePayload(),
      });
      showToast('Screen sharing stopped.');
      notifyListeners();
    };

    webrtc.onChatChannelJson = (peerId, msg) {
      _handlePeerAppMessage(peerId, msg);
    };

    webrtc.onTransferProgress = (
      transferId,
      peerId,
      fileName,
      mimeType,
      thread,
      received,
      total,
      bps,
      isIncoming,
      completed,
      savedPath,
      error,
    ) {
      final key = '${isIncoming ? 'in' : 'out'}:$peerId:$transferId';
      final pName = peers[peerId]?.name ?? 'Peer';
      final existing = transfers[key];
      final item = existing ??
          FileTransferItem(
            id: key,
            transferId: transferId,
            peerId: peerId,
            peerName: pName,
            thread: thread,
            fileName: fileName,
            mimeType: mimeType,
            totalBytes: total,
            direction: isIncoming
                ? TransferDirection.receiving
                : TransferDirection.sending,
            channelKind: signalingMode == SignalingMode.nearby
                ? TransferChannelKind.lanWifi
                : TransferChannelKind.webrtcInternet,
          );
      item.transferredBytes = received;
      item.speedBps = bps;
      if (completed) {
        item.localPath = savedPath ?? item.localPath;
        item.partialPath = null;
        item.canResume = false;
        item.status = TransferStatus.completed;
        if (isIncoming && savedPath != null) {
          _addSystemOrFileMessage(
            thread: thread,
            senderId: peerId,
            senderName: pName,
            isSelf: false,
            fileName: fileName,
            mimeType: mimeType,
            size: total,
            localPath: savedPath,
            transferId: transferId,
          );
          _refreshSavedFilesList();
          showToast('Received $fileName');
        } else if (!isIncoming) {
          _maybeDeleteCompletedStagingFile(item.sourcePath);
        }
      } else if (error != null) {
        item.status = TransferStatus.failed;
        item.errorMessage = error;
        if (isIncoming &&
            savedPath != null &&
            received > 0 &&
            received < total) {
          item.partialPath = savedPath;
          item.canResume = peers[peerId]?.supportsResume ?? false;
        } else if (!isIncoming) {
          final isUserCancel = error.toLowerCase().contains('cancel');
          if (isUserCancel) {
            _maybeDeleteCompletedStagingFile(item.sourcePath);
          }
        }
      } else {
        if (isIncoming && savedPath != null) {
          item.partialPath = savedPath;
        }
        item.status = TransferStatus.transferring;
      }
      transfers[key] = item;
      notifyListeners();
    };

    signaling.onStatusChanged = () => notifyListeners();
    signaling.onToast = (text) => showToast(text);

    signaling.onSelfIdAssigned = (newId) {
      final oldId = myPeerId;
      myPeerId = newId;
      webrtc.myPeerId = newId;
      if (oldId != newId && peers.containsKey(oldId)) {
        peers.remove(oldId);
      }
      notifyListeners();
    };

    signaling.onPeerSeen = (peerId, name, via, transport) {
      final existing = peers[peerId];
      if (existing == null) {
        peers[peerId] = PeerInfo(
          id: peerId,
          name: name,
          via: {via},
          transport: transport,
        );
        // Polite-peer deterministic WebRTC initiator rule: lexicographically larger initiates
        if (myPeerId.compareTo(peerId) > 0) {
          webrtc.ensurePeerConnection(peerId, initiator: true);
        } else {
          webrtc.ensurePeerConnection(peerId, initiator: false);
        }
      } else {
        existing.name = name;
        existing.via.add(via);
        existing.lastSeen = DateTime.now();
      }
      notifyListeners();
    };

    signaling.onPeerLeft = (peerId) {
      peers.remove(peerId);
      locationPins.remove(peerId);
      if (activeChatThread == peerId) activeChatThread = 'room';
      if (incomingTttInvite?.peerId == peerId) incomingTttInvite = null;
      if (outgoingTttInvite?.peerId == peerId) outgoingTttInvite = null;
      webrtc.closePeer(peerId);
      notifyListeners();
    };

    signaling.onSignalMessage = (msg, via) async {
      final from = msg['from'] as String?;
      if (from == null || from == myPeerId) return;
      final name = (msg['name'] as String?) ?? 'Peer';
      peers.putIfAbsent(
        from,
        () => PeerInfo(id: from, name: name, via: {via}),
      );
      await webrtc.handleRemoteSignal(from, msg);
    };

    // Wire 5th Mode: Google Nearby (Bluetooth/Wi-Fi Direct/Hotspot) + LAN Discovery
    signaling.nearby.onDevicesChanged = () => notifyListeners();
    signaling.nearby.onPairNotification = (msg) => showToast(msg);

    signaling.nearby.onPeerConnected = (peerId, name, endpointId, medium) {
      final isLan = medium.contains('LAN');
      final existing = peers[peerId];
      if (existing == null) {
        peers[peerId] = PeerInfo(
          id: peerId,
          name: name,
          via: {medium},
          transport: isLan
              ? PeerTransportType.webrtcLan
              : PeerTransportType.nearbyBluetoothWifi,
          connectionState: 'connected',
          nearbyEndpointId: isLan ? null : endpointId,
        );
      } else {
        existing.name = name;
        existing.via.add(medium);
        existing.connectionState = 'connected';
        if (!isLan) {
          existing.nearbyEndpointId = endpointId;
        } else if (existing.nearbyEndpointId == null) {
          existing.transport = PeerTransportType.webrtcLan;
        }
      }

      // If connected via Same Wi-Fi / Hotspot LAN, also spin up WebRTC for video calls!
      if (isLan && myPeerId.compareTo(peerId) > 0) {
        webrtc.ensurePeerConnection(peerId, initiator: true);
      }
      _syncRoomStateToPeer(peerId);
      showToast('Paired with $name ($medium)');
      notifyListeners();
    };

    signaling.nearby.onPeerDisconnected = (peerId) {
      final hasLan = signaling.nearby.hasLanSocket(peerId);
      final hasNearby = signaling.nearby.hasNearbyEndpoint(peerId);
      if (hasLan || hasNearby) {
        final existing = peers[peerId];
        if (existing != null) {
          if (!hasLan) {
            existing.via.remove('Wi-Fi / Hotspot LAN');
            existing.transport = PeerTransportType.nearbyBluetoothWifi;
            webrtc.closePeer(peerId);
          }
          if (!hasNearby) {
            existing.via.remove('Bluetooth/Wi-Fi Direct');
            existing.nearbyEndpointId = null;
            existing.transport = PeerTransportType.webrtcLan;
          }
        }
        notifyListeners();
        return;
      }
      peers.remove(peerId);
      locationPins.remove(peerId);
      if (activeChatThread == peerId) activeChatThread = 'room';
      webrtc.closePeer(peerId);
      notifyListeners();
    };

    signaling.nearby.onJsonMessage = (peerId, endpointId, msg) async {
      final type = msg['type'];
      if (type == 'offer' || type == 'answer' || type == 'candidate') {
        await webrtc.handleRemoteSignal(peerId, {...msg, 'from': peerId});
      } else {
        _handlePeerAppMessage(peerId, msg);
      }
    };

    signaling.nearby.onFileProgress = (
      transferId,
      peerId,
      fileName,
      bytes,
      total,
      isIncoming,
      completed,
      savedPath,
      error,
      thread,
    ) {
      final key = 'nb:${isIncoming ? 'in' : 'out'}:$peerId:$transferId';
      final pName = peers[peerId]?.name ?? 'Nearby Peer';
      final resolvedThread = isIncoming
          ? ((thread != null && thread != 'room') ? peerId : 'room')
          : (_nearbyOutgoingThreads[key] ?? thread ?? 'room');
      final item = transfers[key] ??
          FileTransferItem(
            id: key,
            transferId: transferId,
            peerId: peerId,
            peerName: pName,
            thread: resolvedThread,
            fileName: fileName,
            mimeType: inferMimeType(fileName),
            totalBytes: total,
            direction: isIncoming
                ? TransferDirection.receiving
                : TransferDirection.sending,
            channelKind: TransferChannelKind.nearbyOffline,
          );
      item.transferredBytes = bytes;
      item.localPath = savedPath ?? item.localPath;
      if (error != null) {
        item.status = TransferStatus.failed;
        item.errorMessage = error;
        if (!isIncoming) {
          _nearbyOutgoingThreads.remove(key);
          unawaited(_maybeDeleteCompletedStagingFile(item.sourcePath));
        }
      } else if (completed) {
        item.status = TransferStatus.completed;
        if (isIncoming && savedPath != null) {
          _addSystemOrFileMessage(
            thread: item.thread,
            senderId: peerId,
            senderName: pName,
            isSelf: false,
            fileName: fileName,
            mimeType: inferMimeType(fileName),
            size: total,
            localPath: savedPath,
            transferId: transferId,
          );
          _refreshSavedFilesList();
          showToast('Nearby file saved: $fileName');
        } else if (!isIncoming) {
          _nearbyOutgoingThreads.remove(key);
          unawaited(_maybeDeleteCompletedStagingFile(item.sourcePath));
        }
      } else {
        item.status = TransferStatus.transferring;
      }
      transfers[key] = item;
      notifyListeners();
    };
  }

  // =========================================================================
  // Room Join / Leave + Runtime Android Permissions
  // =========================================================================

  Future<void> joinRoom({
    required String name,
    required String room,
    required SignalingMode mode,
    String secret = '',
    int initialTab = 0,
  }) async {
    connecting = true;
    notifyListeners();

    try {
      displayName = name.trim().isEmpty ? 'Guest' : name.trim();
      final sanitized = CryptoService.sanitizeRoomName(room);
      roomName = sanitized;
      signalingMode = mode;
      passphrase = secret.trim();
      activeTabIndex = initialTab;
      webrtc.myPeerId = myPeerId;

      await _savePrefs();

      if (mode == SignalingMode.nearby) {
        await _requestNearbyPermissions();
        await refreshNearbyReadiness();
      }

      peers.clear();
      messages.clear();
      clipboardSnippets.clear();
      locationPins.clear();
      meetupPin = null;
      unreadChatCount = 0;

      await signaling.connect(
        mode: mode,
        myPeerId: myPeerId,
        myName: displayName,
        room: roomName,
        passphrase: passphrase,
      );

      inRoom = true;
      unawaited(_syncCallNotification());
    } finally {
      connecting = false;
      notifyListeners();
    }
  }

  int get activeTransferCount => transfers.values
      .where((t) =>
          t.status == TransferStatus.transferring ||
          t.status == TransferStatus.pendingOffer)
      .length;

  Future<void> leaveRoom() async {
    stopLocationSharing();
    if (isRecordingVoice) {
      isRecordingVoice = false;
      _recordingStartedAt = null;
      try {
        await _recorder.stop();
      } catch (_) {}
    }
    for (final threadMap in _typingMap.values) {
      for (final entry in threadMap.values) {
        entry.timer.cancel();
      }
    }
    _typingMap.clear();
    _lastTypingSentAt = null;
    incomingTttInvite = null;
    outgoingTttInvite = null;
    _pendingOutgoingFileOffers.clear();
    _resumableOutgoingMeta.clear();
    _inFlightOfferKeys.clear();
    _nearbyOutgoingThreads.clear();
    if (ttt.mode == TttMode.peer) {
      ttt = const TttGameState(mode: TttMode.bot);
    }
    await endCall(notifyPeers: true);
    await signaling.disconnect();
    await webrtc.disposeAll();
    await _cleanupAllTransientCaches(clearNonSavedReceived: ephemeralMode);
    if (ephemeralMode) {
      transfers.clear();
    }
    peers.clear();
    messages.clear();
    clipboardSnippets.clear();
    incomingFileOffers.clear();
    locationPins.clear();
    meetupPin = null;
    unreadChatCount = 0;
    activeChatThread = 'room';
    inRoom = false;
    await _stopForegroundService();
    notifyListeners();
  }

  Future<List<Permission>> _nearbyRequiredPermissions() async {
    final sdk = await _getAndroidSdkInt();
    if (sdk <= 0 || sdk >= 33) {
      return [
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.nearbyWifiDevices,
        Permission.locationWhenInUse,
      ];
    }
    if (sdk >= 31) {
      return [
        Permission.bluetoothScan,
        Permission.bluetoothAdvertise,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ];
    }
    return [
      Permission.bluetooth,
      Permission.locationWhenInUse,
    ];
  }

  Future<void> _requestNearbyPermissions() async {
    final requiredPerms = await _nearbyRequiredPermissions();
    await [
      ...requiredPerms,
      Permission.notification,
    ].request();
  }

  Future<void> refreshNearbyReadiness({bool restartIfReadyNow = false}) async {
    if (!Platform.isAndroid) return;
    final requiredPerms = await _nearbyRequiredPermissions();
    bool allPerms = true;
    bool permanentDeny = false;
    for (final perm in requiredPerms) {
      final st = await perm.status;
      if (!st.isGranted) {
        allPerms = false;
        if (st.isPermanentlyDenied) {
          permanentDeny = true;
        }
      }
    }

    bool btOn = true;
    bool locOn = true;
    bool wifiOn = true;
    try {
      final raw = await _nativeChannel
          .invokeMethod<Map<dynamic, dynamic>>('getNearbyReadiness');
      if (raw != null) {
        btOn = raw['bluetoothEnabled'] == true;
        locOn = raw['locationEnabled'] == true;
        wifiOn = raw['wifiEnabled'] == true;
      }
    } catch (_) {}

    final becameReady = (!nearbyBluetoothOn || !nearbyLocationOn || !nearbyPermissionsGranted) &&
        btOn &&
        locOn &&
        allPerms;

    nearbyBluetoothOn = btOn;
    nearbyLocationOn = locOn;
    nearbyWifiOn = wifiOn;
    nearbyPermissionsGranted = allPerms;
    nearbyPermissionPermanentlyDenied = permanentDeny;

    final missing = <String>[];
    if (!allPerms) missing.add('Nearby & Location permissions');
    if (!btOn) missing.add('Bluetooth');
    if (!locOn) missing.add('Location (GPS)');
    if (!wifiOn) missing.add('Wi-Fi');
    nearbyMissingSummary = missing.isEmpty
        ? null
        : 'Enable ${missing.join(' + ')} for full Bluetooth, Wi-Fi Direct & LAN discovery.';

    if (restartIfReadyNow &&
        becameReady &&
        inRoom &&
        signalingMode == SignalingMode.nearby) {
      unawaited(signaling.nearby.rescan());
    }
    notifyListeners();
  }

  Future<void> rescanNearby({bool requestPerms = true}) async {
    if (requestPerms) {
      await _requestNearbyPermissions();
    }
    await refreshNearbyReadiness();
    if (inRoom && signalingMode == SignalingMode.nearby) {
      await signaling.nearby.rescan();
      if (signaling.nearby.radioError != null) {
        signaling.statusDetail = signaling.nearby.radioError;
      } else {
        signaling.statusDetail = 'Searching Bluetooth · Wi-Fi Direct · Hotspot LAN';
      }
      notifyListeners();
    }
  }

  Future<void> requestEnableNearbyBluetooth() async {
    try {
      await _nativeChannel.invokeMethod('requestEnableBluetooth');
    } catch (_) {}
  }

  Future<void> openNearbyLocationSettings() async {
    try {
      await _nativeChannel.invokeMethod('openLocationSettings');
    } catch (_) {}
  }

  Future<void> openNearbyWifiSettings() async {
    try {
      await _nativeChannel.invokeMethod('openWifiSettings');
    } catch (_) {}
  }

  Future<void> openNearbyAppSettings() async {
    try {
      await _nativeChannel.invokeMethod('openAppSettings');
    } catch (_) {}
  }

  Future<void> pairNearbyDevice(DiscoveredNearbyDevice device) =>
      signaling.nearby.connectToDiscovered(device);

  Future<void> cancelNearbyPair(DiscoveredNearbyDevice device) =>
      signaling.nearby.cancelPendingPair(device);

  Future<void> unpairNearbyDevice(DiscoveredNearbyDevice device) =>
      signaling.nearby.disconnectDevice(device);

  Future<void> acceptNearbyPairRequest(String requestId) =>
      signaling.nearby.acceptPairRequest(requestId);

  Future<void> declineNearbyPairRequest(String requestId) =>
      signaling.nearby.declinePairRequest(requestId);

  Future<void> _syncCallNotification() async {
    if (!inRoom) return;
    final body = inCall
        ? (webrtc.micMuted
            ? 'In ${callWithVideo ? "video" : "voice"} call · Mic muted'
            : 'In ${callWithVideo ? "video" : "voice"} call · Live')
        : (signalingMode == SignalingMode.nearby
            ? 'Nearby Bluetooth / Wi-Fi / Hotspot active'
            : 'Encrypted P2P session active');
    try {
      await _nativeChannel.invokeMethod('updateCallNotification', {
        'title': 'P2P Room: $roomName',
        'body': body,
        'inCall': inCall,
        'micMuted': webrtc.micMuted,
        'locationSharing': sharingLocation,
      });
    } catch (_) {}
  }

  Future<void> _stopForegroundService() async {
    try {
      await _nativeChannel.invokeMethod('stopForegroundService');
    } catch (_) {}
  }

  Future<int> _getAndroidSdkInt() async {
    if (!Platform.isAndroid) return 0;
    if (_androidSdkInt != null) return _androidSdkInt!;
    try {
      final sdk = await _nativeChannel.invokeMethod<int>('getAndroidSdkInt');
      _androidSdkInt = sdk ?? 0;
    } catch (_) {
      _androidSdkInt = 0;
    }
    return _androidSdkInt!;
  }

  Future<bool> _setMediaProjectionForeground(bool active) async {
    if (!Platform.isAndroid) return true;
    try {
      if (!active) {
        await _nativeChannel.invokeMethod('stopScreenShareService');
        return true;
      }
      final raw = await _nativeChannel.invokeMethod('startScreenShareService', {
        'title': 'Sharing screen · P2P Room',
        'body': 'Screen share active in room $roomName',
      });
      if (raw is Map) {
        final ok = raw['ok'] == true;
        if (!ok) {
          final err = raw['error']?.toString();
          if (err != null && err.isNotEmpty) {
            webrtc.lastScreenShareError = err;
          }
        }
        return ok;
      }
      return raw == true;
    } catch (e) {
      if (active) {
        webrtc.lastScreenShareError = e.toString();
      }
      return !active;
    }
  }

  Future<bool> enterAndroidPip() async {
    try {
      return await _nativeChannel.invokeMethod<bool>('enterPip', {
            'inCall': inCall,
            'micMuted': webrtc.micMuted,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshAudioOutputs({bool requestBtPermission = false}) async {
    if (!Platform.isAndroid) return;
    if (requestBtPermission) {
      final sdk = await _getAndroidSdkInt();
      if (sdk >= 31) {
        try {
          await Permission.bluetoothConnect.request();
        } catch (_) {}
      }
    }
    try {
      final raw = await _nativeChannel.invokeMethod('getAudioOutputs');
      if (raw is Map) {
        audioOutputRoute = AudioOutputRouteX.fromId(raw['current']?.toString());
        bluetoothAvailable = raw['bluetoothAvailable'] == true;
        bluetoothDeviceName = raw['bluetoothName']?.toString();
        wiredHeadsetAvailable = raw['wiredAvailable'] == true;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setAudioOutput(AudioOutputRoute route) async {
    if (!Platform.isAndroid) return;
    if (route == AudioOutputRoute.bluetooth) {
      final sdk = await _getAndroidSdkInt();
      if (sdk >= 31) {
        final btPerm = await Permission.bluetoothConnect.request();
        if (btPerm.isPermanentlyDenied) {
          showPermissionSettingsPrompt(
            'Nearby devices permission is needed to route call audio to a Bluetooth headset.',
          );
          return;
        }
      }
    }
    try {
      final raw = await _nativeChannel.invokeMethod('setAudioOutput', {
        'route': route.id,
      });
      if (raw is Map) {
        audioOutputRoute = AudioOutputRouteX.fromId(
          (raw['applied'] ?? raw['current'])?.toString(),
        );
        bluetoothAvailable = raw['bluetoothAvailable'] == true;
        bluetoothDeviceName = raw['bluetoothName']?.toString();
        wiredHeadsetAvailable = raw['wiredAvailable'] == true;
        final err = raw['error']?.toString();
        if (err != null && err.isNotEmpty) {
          showToast(err);
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  void _startCallStatsTimer() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!inCall) return;
      final snap = await webrtc.collectCallStats();
      if (snap != null && inCall) {
        latestCallStats = snap;
        notifyListeners();
      }
    });
  }

  void _stopCallStatsTimer() {
    _statsTimer?.cancel();
    _statsTimer = null;
    latestCallStats = null;
  }

  Future<void> _maybeDeleteCompletedStagingFile(String? sourcePath) async {
    if (sourcePath == null) return;
    final stillInUse = transfers.values.any(
      (t) =>
          t.sourcePath == sourcePath &&
          (t.status == TransferStatus.transferring ||
              t.status == TransferStatus.pendingOffer),
    );
    if (stillInUse) return;
    if (_ephemeralStagingZips.remove(sourcePath) ||
        _ephemeralVoiceNotes.remove(sourcePath)) {
      try {
        final f = File(sourcePath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> _cleanupAllTransientCaches({
    bool clearNonSavedReceived = false,
  }) async {
    await webrtc.clearPartialCache();
    try {
      final tmp = await getTemporaryDirectory();
      final zipDir = Directory(p.join(tmp.path, 'p2p_zip_cache'));
      if (await zipDir.exists()) {
        await zipDir.delete(recursive: true);
      }
      final tmpEntities = await tmp.list().toList();
      for (final entity in tmpEntities) {
        if (entity is File) {
          final base = p.basename(entity.path);
          if (base.startsWith('vn_') && base.endsWith('.m4a')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    _ephemeralStagingZips.clear();
    _ephemeralVoiceNotes.clear();
    if (Platform.isAndroid) {
      try {
        await _nativeChannel.invokeMethod('clearTransientCaches');
      } catch (_) {}
    }
    if (clearNonSavedReceived) {
      for (final fp in receivedFilePaths.toList()) {
        if (!savedToDevicePaths.contains(fp)) {
          try {
            final f = File(fp);
            if (await f.exists()) await f.delete();
          } catch (_) {}
          receivedFilePaths.remove(fp);
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _callRingTimer?.cancel();
    _locationTimer?.cancel();
    _statsTimer?.cancel();
    for (final threadMap in _typingMap.values) {
      for (final entry in threadMap.values) {
        entry.timer.cancel();
      }
    }
    _typingMap.clear();
    unawaited(_recorder.dispose());
    super.dispose();
  }

  // =========================================================================
  // Messaging, Typing & Voice Notes (Over WebRTC DataChannel OR Offline Nearby)
  // =========================================================================

  List<String> typingNamesForThread(String thread) {
    final map = _typingMap[thread];
    if (map == null || map.isEmpty) return const [];
    return map.values.map((v) => v.name).toList();
  }

  void notifyTyping(bool isTyping, {String? thread}) {
    final targetThread = thread ?? activeChatThread;
    final scope = targetThread == 'room' ? 'room' : 'dm';
    if (isTyping) {
      final now = DateTime.now();
      if (_lastTypingSentAt != null &&
          now.difference(_lastTypingSentAt!).inMilliseconds < 1200) {
        return;
      }
      _lastTypingSentAt = now;
    } else {
      _lastTypingSentAt = null;
    }
    _dispatchAppPayload(targetThread, {
      'type': 'typing',
      'scope': scope,
      'targetId': scope == 'dm' ? targetThread : null,
      'senderId': myPeerId,
      'senderName': displayName,
      'isTyping': isTyping,
    });
  }

  void sendChatMessage(
    String text, {
    String? thread,
    ChatMessage? replyTo,
  }) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final targetThread = thread ?? activeChatThread;
    final scope = targetThread == 'room' ? 'room' : 'dm';
    final msgId = _uuid.v4();

    notifyTyping(false, thread: targetThread);

    String? replyPreview;
    if (replyTo != null) {
      replyPreview = replyTo.kind == ChatMessageKind.text
          ? replyTo.text
          : (replyTo.fileName ?? 'Attachment');
      if (replyPreview.length > 90) {
        replyPreview = '${replyPreview.substring(0, 87)}...';
      }
    }

    final wire = <String, dynamic>{
      'type': 'msg',
      'id': msgId,
      'text': clean,
      'scope': scope,
      'targetId': scope == 'dm' ? targetThread : null,
      'senderId': myPeerId,
      'senderName': displayName,
      'ts': DateTime.now().millisecondsSinceEpoch,
      if (replyTo != null) 'replyToId': replyTo.id,
      if (replyTo != null) 'replyToSender': replyTo.senderName,
      if (replyPreview != null) 'replyToPreview': replyPreview,
    };

    _dispatchAppPayload(targetThread, wire);
    messages.add(ChatMessage(
      id: msgId,
      thread: targetThread,
      senderId: myPeerId,
      senderName: displayName,
      isSelf: true,
      text: clean,
      replyToId: replyTo?.id,
      replyToSender: replyTo?.senderName,
      replyToPreview: replyPreview,
    ));
    notifyListeners();
  }

  void toggleReaction(ChatMessage msg, String emoji) {
    final set = msg.reactions.putIfAbsent(emoji, () => <String>{});
    final adding = !set.contains(myPeerId);
    if (adding) {
      set.add(myPeerId);
    } else {
      set.remove(myPeerId);
      if (set.isEmpty) msg.reactions.remove(emoji);
    }
    final scope = msg.thread == 'room' ? 'room' : 'dm';
    _dispatchAppPayload(msg.thread, {
      'type': 'msg-react',
      'msgId': msg.id,
      'emoji': emoji,
      'op': adding ? 'add' : 'remove',
      'scope': scope,
      'senderId': myPeerId,
    });
    notifyListeners();
  }

  void sendClipboardSnippet(String rawText) {
    final clean = rawText.trim();
    if (clean.isEmpty) return;
    final clipId = _uuid.v4();
    final snippet = ClipboardSnippet(
      id: clipId,
      text: clean,
      senderId: myPeerId,
      senderName: displayName,
      isSelf: true,
    );
    clipboardSnippets.insert(0, snippet);
    if (clipboardSnippets.length > 15) clipboardSnippets.removeLast();
    _dispatchAppPayload('room', {
      'type': 'clipboard-sync',
      'id': clipId,
      'text': clean,
      'senderId': myPeerId,
      'senderName': displayName,
      'ts': snippet.timestamp.millisecondsSinceEpoch,
    });
    notifyListeners();
  }

  void _dispatchAppPayload(String thread, Map<String, dynamic> wire) {
    if (thread == 'room') {
      webrtc.broadcastChatJson(wire);
      if (signalingMode == SignalingMode.nearby) {
        for (final p in peers.values) {
          if (!webrtc.isPeerDataOpen(p.id)) {
            signaling.nearby.sendJsonToPeer(p.id, wire);
          }
        }
      }
    } else {
      final sentRtc = webrtc.sendChatJson(thread, wire);
      if (!sentRtc && signalingMode == SignalingMode.nearby) {
        signaling.nearby.sendJsonToPeer(thread, wire);
      }
    }
  }

  Future<bool> _sendPeerControlJson(
    String peerId,
    Map<String, dynamic> wire,
  ) async {
    if (webrtc.sendChatJson(peerId, wire)) {
      return true;
    }
    if (signalingMode == SignalingMode.nearby &&
        signaling.nearby.isPeerConnectedAny(peerId)) {
      await signaling.nearby.sendJsonToPeer(peerId, wire);
      return true;
    }
    return false;
  }

  Future<void> toggleVoiceNoteRecording() async {
    if (isRecordingVoice) {
      isRecordingVoice = false;
      String? path;
      try {
        path = await _recorder.stop();
      } catch (_) {
        path = _recordingPath;
      }
      final started = _recordingStartedAt;
      _recordingStartedAt = null;
      _recordingPath = null;
      notifyListeners();
      if (path != null && started != null) {
        final f = File(path);
        if (await f.exists()) {
          final size = await f.length();
          if (peers.isEmpty || size <= 0) {
            try {
              await f.delete();
            } catch (_) {}
            if (peers.isEmpty) {
              showToast('No connected peers — voice note discarded.');
            }
            return;
          }
          _ephemeralVoiceNotes.add(path);
          await sendFileToRoomOrPeer(
            filePath: path,
            fileName: 'voice_note_${DateTime.now().millisecondsSinceEpoch}.m4a',
            mimeType: 'audio/mp4',
            totalBytes: size,
            thread: activeChatThread,
          );
        }
      }
      return;
    }

    final micOk = await Permission.microphone.request();
    if (!micOk.isGranted) {
      if (micOk.isPermanentlyDenied) {
        showPermissionSettingsPrompt(
          'Microphone permission is permanently denied. Enable it in Settings to record voice notes.',
        );
      } else {
        showToast('Microphone permission required for voice notes.');
      }
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      _recordingPath =
          p.join(dir.path, 'vn_${DateTime.now().millisecondsSinceEpoch}.m4a');
      await _recorder.start(const RecordConfig(), path: _recordingPath!);
      _recordingStartedAt = DateTime.now();
      isRecordingVoice = true;
      notifyListeners();
    } catch (_) {
      isRecordingVoice = false;
      _recordingStartedAt = null;
      _recordingPath = null;
      showToast('Could not start voice note (microphone may be busy).');
      notifyListeners();
    }
  }

  // =========================================================================
  // Unified Large File Sharing (Internet WebRTC + Offline Nearby BT/Wi-Fi)
  // =========================================================================

  Future<void> sendBundledZipToRoomOrPeer({
    List<String> filePaths = const [],
    String? folderPath,
    String? archiveName,
    String? thread,
  }) async {
    if (filePaths.isEmpty && (folderPath == null || folderPath.isEmpty)) return;
    if (peers.isEmpty) {
      showToast('No connected peers yet. Pair or connect a device first.');
      return;
    }
    try {
      final tmp = await getTemporaryDirectory();
      final zipDir = Directory(p.join(tmp.path, 'p2p_zip_cache'));
      if (!await zipDir.exists()) await zipDir.create(recursive: true);

      final rawBase = (archiveName?.trim().isNotEmpty == true)
          ? archiveName!.trim()
          : (folderPath != null
              ? p.basename(folderPath)
              : 'bundle_${DateTime.now().millisecondsSinceEpoch}');
      final safeBase = rawBase.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final zipFileName = safeBase.toLowerCase().endsWith('.zip')
          ? safeBase
          : '$safeBase.zip';
      final zipPath = p.join(
        zipDir.path,
        '${DateTime.now().millisecondsSinceEpoch}_$zipFileName',
      );

      showToast('Creating $zipFileName...');
      final createdSize = await Isolate.run<int>(() {
        final encoder = ZipFileEncoder()..create(zipPath);
        try {
          if (folderPath != null && folderPath.isNotEmpty) {
            final dir = Directory(folderPath);
            if (dir.existsSync()) {
              encoder.addDirectory(dir, includeDirName: true);
            }
          }
          for (final fp in filePaths) {
            final f = File(fp);
            if (f.existsSync()) {
              encoder.addFile(f);
            }
          }
        } finally {
          encoder.close();
        }
        final out = File(zipPath);
        return out.existsSync() ? out.lengthSync() : 0;
      });

      if (createdSize <= 0) {
        try {
          final f = File(zipPath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
        showToast('Selected folder or files were empty.');
        return;
      }

      _ephemeralStagingZips.add(zipPath);
      await sendFileToRoomOrPeer(
        filePath: zipPath,
        fileName: zipFileName,
        mimeType: 'application/zip',
        totalBytes: createdSize,
        thread: thread,
      );
    } catch (e) {
      showToast('Could not bundle archive: $e');
    }
  }

  Future<void> sendFileToRoomOrPeer({
    required String filePath,
    required String fileName,
    required String mimeType,
    required int totalBytes,
    String? thread,
  }) async {
    final targetThread = thread ?? activeChatThread;
    final scope = targetThread == 'room' ? 'room' : 'dm';
    final targets = targetThread == 'room'
        ? peers.values.toList()
        : peers.values.where((p) => p.id == targetThread).toList();

    if (targets.isEmpty) {
      showToast('No connected peers yet. Pair or connect a device first.');
      return;
    }

    final transferId = _uuid.v4();
    _addSystemOrFileMessage(
      thread: targetThread,
      senderId: myPeerId,
      senderName: displayName,
      isSelf: true,
      fileName: fileName,
      mimeType: mimeType,
      size: totalBytes,
      localPath: filePath,
      transferId: transferId,
    );

    for (final peer in targets) {
      final fileDcOpen = webrtc.isPeerFileDataOpen(peer.id);
      if (peer.nearbyEndpointId != null && !fileDcOpen) {
        // Offline Bluetooth / Wi-Fi Direct / Hotspot Native Payload Stream
        final key = 'nb:out:${peer.id}:$transferId';
        _nearbyOutgoingThreads[key] = targetThread;
        transfers[key] = FileTransferItem(
          id: key,
          transferId: transferId,
          peerId: peer.id,
          peerName: peer.name,
          thread: targetThread,
          fileName: fileName,
          mimeType: mimeType,
          totalBytes: totalBytes,
          direction: TransferDirection.sending,
          channelKind: TransferChannelKind.nearbyOffline,
          sourcePath: filePath,
        );
        notifyListeners();
        unawaited(signaling.nearby.sendNearbyFile(
          peerId: peer.id,
          transferId: transferId,
          filePath: filePath,
          fileName: fileName,
          mimeType: mimeType,
          totalBytes: totalBytes,
          thread: targetThread,
        ));
      } else if (totalBytes <= inlineFileLimitBytes) {
        final key = 'out:${peer.id}:$transferId';
        final item = FileTransferItem(
          id: key,
          transferId: transferId,
          peerId: peer.id,
          peerName: peer.name,
          thread: targetThread,
          fileName: fileName,
          mimeType: mimeType,
          totalBytes: totalBytes,
          direction: TransferDirection.sending,
          channelKind: signalingMode == SignalingMode.nearby
              ? TransferChannelKind.lanWifi
              : TransferChannelKind.webrtcInternet,
          sourcePath: filePath,
        );
        transfers[key] = item;
        if (!fileDcOpen) {
          item.status = TransferStatus.failed;
          item.errorMessage = 'Data channel is still connecting. Tap Retry in Peers.';
          unawaited(webrtc.retryPeerConnection(peer.id));
          showToast('Connecting data channel to ${peer.name} — try sending again in a moment.');
          continue;
        }
        // Auto-inline binary stream (<= 10 MB)
        unawaited(webrtc.sendFileStreamToPeer(
          peerId: peer.id,
          transferId: transferId,
          filePath: filePath,
          fileName: fileName,
          mimeType: mimeType,
          totalBytes: totalBytes,
          scope: scope,
        ));
      } else {
        // Large file (> 10 MB) WebRTC offer handshake matching HTML protocol
        if (!fileDcOpen) {
          unawaited(webrtc.retryPeerConnection(peer.id));
        }
        final key = 'out:${peer.id}:$transferId';
        final item = FileTransferItem(
          id: key,
          transferId: transferId,
          peerId: peer.id,
          peerName: peer.name,
          thread: targetThread,
          fileName: fileName,
          mimeType: mimeType,
          totalBytes: totalBytes,
          direction: TransferDirection.sending,
          channelKind: signalingMode == SignalingMode.nearby
              ? TransferChannelKind.lanWifi
              : TransferChannelKind.webrtcInternet,
          status: TransferStatus.pendingOffer,
          sourcePath: filePath,
          canResume: true,
          peerSupportsResume: peer.supportsResume,
        );
        transfers[key] = item;
        final meta = (
          filePath: filePath,
          fileName: fileName,
          mimeType: mimeType,
          totalBytes: totalBytes,
          scope: scope,
        );
        _pendingOutgoingFileOffers['${peer.id}:$transferId'] = meta;
        _resumableOutgoingMeta['${peer.id}:$transferId'] = meta;
        final sentOffer = await _sendPeerControlJson(peer.id, {
          'type': 'file-offer',
          'transferId': transferId,
          'fileName': fileName,
          'mimeType': mimeType,
          'size': totalBytes,
          'scope': scope,
          'resumable': true,
        });
        if (!sentOffer) {
          _pendingOutgoingFileOffers.remove('${peer.id}:$transferId');
          item.status = TransferStatus.failed;
          item.errorMessage = 'Peer data channel not connected yet';
          showToast('${peer.name} is still connecting — tap Retry in Peers.');
        }
      }
    }
    notifyListeners();
  }

  final Map<
      String,
      ({
        String filePath,
        String fileName,
        String mimeType,
        int totalBytes,
        String scope
      })> _pendingOutgoingFileOffers = {};

  final Map<
      String,
      ({
        String filePath,
        String fileName,
        String mimeType,
        int totalBytes,
        String scope
      })> _resumableOutgoingMeta = {};

  Future<void> acceptIncomingFileOffer(
    PendingFileOffer offer, {
    bool resumeFromCache = true,
  }) async {
    if (offer.channelKind != TransferChannelKind.nearbyOffline &&
        !webrtc.isPeerFileDataOpen(offer.peerId)) {
      unawaited(webrtc.retryPeerConnection(offer.peerId));
      showToast(
        'Reconnecting file channel to ${offer.peerName} — tap Accept again in a moment.',
      );
      return;
    }
    final offset = (resumeFromCache &&
            offer.peerSupportsResume &&
            offer.existingPartialBytes > 0 &&
            offer.existingPartialBytes < offer.size)
        ? offer.existingPartialBytes
        : 0;
    if (offset == 0) {
      await webrtc.deletePartialFor(offer.peerId, offer.fileName, offer.size);
    }
    final streamId = await webrtc.prepareIncomingFileStream(
      peerId: offer.peerId,
      transferId: offer.transferId,
      fileName: offer.fileName,
      mimeType: offer.mimeType,
      thread: offer.thread,
      totalBytes: offer.size,
      inline: false,
      resumeFromOffset: offset,
    );
    final sentAccept = await _sendPeerControlJson(offer.peerId, {
      'type': 'file-accept',
      'transferId': offer.transferId,
      'streamId': streamId,
      'window': WebRtcService.maxUnackedWindow,
      if (offset > 0) 'offset': offset,
    });
    if (!sentAccept) {
      await webrtc.cancelIncomingTransfer(offer.peerId, offer.transferId);
      showToast('Could not reach ${offer.peerName}. Check connection and retry.');
      return;
    }
    incomingFileOffers.remove(offer);
    final key = 'in:${offer.peerId}:${offer.transferId}';
    transfers[key] = FileTransferItem(
      id: key,
      transferId: offer.transferId,
      peerId: offer.peerId,
      peerName: offer.peerName,
      thread: offer.thread,
      fileName: offer.fileName,
      mimeType: offer.mimeType,
      totalBytes: offer.size,
      direction: TransferDirection.receiving,
      channelKind: offer.channelKind == TransferChannelKind.nearbyOffline
          ? TransferChannelKind.nearbyOffline
          : TransferChannelKind.webrtcInternet,
      status: TransferStatus.transferring,
      transferredBytes: offset,
      partialPath: offer.existingPartialPath,
      canResume: offer.peerSupportsResume,
      peerSupportsResume: offer.peerSupportsResume,
    );
    notifyListeners();
  }

  Future<void> resumeFailedTransfer(FileTransferItem item) async {
    if (item.direction != TransferDirection.receiving || !item.canResume) return;
    if (!webrtc.isPeerFileDataOpen(item.peerId)) {
      unawaited(webrtc.retryPeerConnection(item.peerId));
      showToast('Peer data channel is reconnecting — try Resume again in a moment.');
      return;
    }
    final cand = await webrtc.getPartialResumeCandidate(
      item.peerId,
      item.fileName,
      item.totalBytes,
    );
    final offset = cand?.bytes ?? 0;
    final streamId = await webrtc.prepareIncomingFileStream(
      peerId: item.peerId,
      transferId: item.transferId,
      fileName: item.fileName,
      mimeType: item.mimeType,
      thread: item.thread,
      totalBytes: item.totalBytes,
      inline: false,
      resumeFromOffset: offset,
    );
    final sentResume = await _sendPeerControlJson(item.peerId, {
      'type': 'file-resume-request',
      'transferId': item.transferId,
      'fileName': item.fileName,
      'totalBytes': item.totalBytes,
      'streamId': streamId,
      'window': WebRtcService.maxUnackedWindow,
      'offset': offset,
    });
    if (!sentResume) {
      await webrtc.cancelIncomingTransfer(item.peerId, item.transferId);
      showToast('Peer disconnected before resume could start.');
      return;
    }
    item.status = TransferStatus.transferring;
    item.transferredBytes = offset;
    item.errorMessage = null;
    item.partialPath = cand?.partialPath;
    notifyListeners();
  }

  void declineIncomingFileOffer(PendingFileOffer offer) {
    incomingFileOffers.remove(offer);
    unawaited(webrtc.deletePartialFor(offer.peerId, offer.fileName, offer.size));
    unawaited(_sendPeerControlJson(offer.peerId, {
      'type': 'file-decline',
      'transferId': offer.transferId,
    }));
    notifyListeners();
  }

  void cancelOutgoingFileOffer(FileTransferItem item) {
    _pendingOutgoingFileOffers.remove('${item.peerId}:${item.transferId}');
    _resumableOutgoingMeta.remove('${item.peerId}:${item.transferId}');
    unawaited(_sendPeerControlJson(item.peerId, {
      'type': 'file-offer-cancel',
      'transferId': item.transferId,
    }));
    unawaited(_maybeDeleteCompletedStagingFile(item.sourcePath));
    transfers.remove(item.id);
    notifyListeners();
  }

  Future<void> cancelFileTransfer(FileTransferItem item) async {
    if (item.status == TransferStatus.pendingOffer &&
        item.direction == TransferDirection.sending) {
      cancelOutgoingFileOffer(item);
      return;
    }

    final isIncoming = item.direction == TransferDirection.receiving;
    item.status = TransferStatus.failed;
    item.speedBps = 0;
    item.canResume = false;
    item.partialPath = null;
    item.errorMessage =
        isIncoming ? 'Cancelled by receiver' : 'Cancelled by sender';
    notifyListeners();

    if (item.channelKind == TransferChannelKind.nearbyOffline) {
      await signaling.nearby.cancelFileTransfer(
        item.peerId,
        item.transferId,
        isIncoming: isIncoming,
      );
      return;
    }

    if (isIncoming) {
      await webrtc.cancelIncomingTransfer(item.peerId, item.transferId);
      await webrtc.deletePartialFor(item.peerId, item.fileName, item.totalBytes);
    } else {
      _resumableOutgoingMeta.remove('${item.peerId}:${item.transferId}');
      await webrtc.cancelOutgoingTransfer(item.peerId, item.transferId);
      await _maybeDeleteCompletedStagingFile(item.sourcePath);
    }
  }

  // =========================================================================
  // Audio / Video Call Lifecycle
  // =========================================================================

  Map<String, dynamic> _localMediaStatePayload() => {
        'mic': !webrtc.micMuted,
        'cam': !webrtc.camMuted &&
            (webrtc.localStream?.getVideoTracks().isNotEmpty ?? false),
        'screen': webrtc.isScreenSharing,
      };

  Future<void> _syncInitialCallAudioRoute({required bool video}) async {
    if (!Platform.isAndroid) return;
    await refreshAudioOutputs();
    if (bluetoothAvailable) {
      await setAudioOutput(AudioOutputRoute.bluetooth);
    } else if (wiredHeadsetAvailable) {
      await setAudioOutput(AudioOutputRoute.earpiece);
    } else if (video) {
      await setAudioOutput(AudioOutputRoute.speaker);
    } else {
      await setAudioOutput(AudioOutputRoute.earpiece);
    }
  }

  Future<void> startCall({required bool video}) async {
    if (signalingMode == SignalingMode.nearby &&
        peers.isNotEmpty &&
        peers.values
            .every((p) => p.transport == PeerTransportType.nearbyBluetoothWifi)) {
      showToast(
        'Voice & video calls need Same Wi-Fi / Hotspot LAN or Internet. Bluetooth Nearby supports chat & files.',
      );
      return;
    }

    final sdk = await _getAndroidSdkInt();
    final perms = await [
      Permission.microphone,
      if (video) Permission.camera,
      if (Platform.isAndroid && sdk >= 31) Permission.bluetoothConnect,
    ].request();
    final micStatus = perms[Permission.microphone];
    if (micStatus?.isGranted != true) {
      if (micStatus?.isPermanentlyDenied == true) {
        showPermissionSettingsPrompt(
          'Microphone permission is permanently denied. Enable it in Settings to start calls.',
        );
      } else {
        showToast('Microphone permission is required for calls.');
      }
      return;
    }
    bool effectiveVideo = video;
    final camStatus = perms[Permission.camera];
    if (video && camStatus?.isGranted != true) {
      effectiveVideo = false;
      if (camStatus?.isPermanentlyDenied == true) {
        showPermissionSettingsPrompt(
          'Camera permission is denied permanently — starting voice-only call. Enable Camera in Settings anytime.',
        );
      } else {
        showToast('Camera permission denied — starting voice-only call.');
      }
    }

    await refreshAudioOutputs();

    try {
      await webrtc.startLocalMedia(
        video: effectiveVideo,
        quality: videoQuality,
        forceSpeaker:
            effectiveVideo && !bluetoothAvailable && !wiredHeadsetAvailable,
      );
    } catch (e) {
      showToast('Could not start camera/microphone: $e');
      return;
    }
    inCall = true;
    callWithVideo = effectiveVideo;
    callStartedAt = DateTime.now();
    unawaited(_syncInitialCallAudioRoute(video: effectiveVideo));
    unawaited(_syncCallNotification());
    _startCallStatsTimer();

    for (final pid in peers.keys) {
      _dispatchAppPayload(pid, {
        'type': 'call-invite',
        'senderId': myPeerId,
        'senderName': displayName,
        'video': effectiveVideo,
        'dcSig': true,
      });
    }
    notifyListeners();
  }

  Future<void> acceptIncomingCall() async {
    final inv = incomingCall;
    if (inv == null) return;
    _callRingTimer?.cancel();
    incomingCall = null;

    final sdk = await _getAndroidSdkInt();
    final perms = await [
      Permission.microphone,
      if (inv.video) Permission.camera,
      if (Platform.isAndroid && sdk >= 31) Permission.bluetoothConnect,
    ].request();
    final micStatus = perms[Permission.microphone];
    if (micStatus?.isGranted != true) {
      if (micStatus?.isPermanentlyDenied == true) {
        showPermissionSettingsPrompt(
          'Microphone permission is permanently denied. Enable it in Settings to answer calls.',
        );
      } else {
        showToast('Microphone permission is required to answer calls.');
      }
      _dispatchAppPayload(inv.peerId, {
        'type': 'call-end',
        'senderId': myPeerId,
      });
      notifyListeners();
      return;
    }
    bool effectiveVideo = inv.video;
    final camStatus = perms[Permission.camera];
    if (inv.video && camStatus?.isGranted != true) {
      effectiveVideo = false;
      if (camStatus?.isPermanentlyDenied == true) {
        showPermissionSettingsPrompt(
          'Camera permission is denied permanently — joining with voice only.',
        );
      } else {
        showToast('Camera permission denied — joining with voice only.');
      }
    }

    await refreshAudioOutputs();

    try {
      await webrtc.startLocalMedia(
        video: effectiveVideo,
        quality: videoQuality,
        forceSpeaker:
            effectiveVideo && !bluetoothAvailable && !wiredHeadsetAvailable,
      );
    } catch (e) {
      showToast('Could not access microphone/camera: $e');
      _dispatchAppPayload(inv.peerId, {
        'type': 'call-end',
        'senderId': myPeerId,
      });
      notifyListeners();
      return;
    }
    inCall = true;
    callWithVideo = effectiveVideo;
    callStartedAt = DateTime.now();
    peers[inv.peerId]?.inCall = true;
    unawaited(_syncInitialCallAudioRoute(video: effectiveVideo));
    unawaited(_syncCallNotification());
    _startCallStatsTimer();

    _dispatchAppPayload(inv.peerId, {
      'type': 'call-accept',
      'senderId': myPeerId,
      'dcSig': true,
      ..._localMediaStatePayload(),
    });
    activeTabIndex = 2; // Call Studio tab
    notifyListeners();
  }

  void declineIncomingCall() {
    final inv = incomingCall;
    if (inv == null) return;
    _callRingTimer?.cancel();
    incomingCall = null;
    _dispatchAppPayload(inv.peerId, {
      'type': 'call-end',
      'senderId': myPeerId,
    });
    notifyListeners();
  }

  Future<void> endCall({bool notifyPeers = true}) async {
    _callRingTimer?.cancel();
    _stopCallStatsTimer();
    incomingCall = null;
    if (notifyPeers && inCall) {
      _dispatchAppPayload('room', {
        'type': 'call-end',
        'senderId': myPeerId,
      });
    }
    inCall = false;
    callWithVideo = false;
    callStartedAt = null;
    isInPipMode = false;
    audioOutputRoute = AudioOutputRoute.speaker;
    bluetoothAvailable = false;
    bluetoothDeviceName = null;
    wiredHeadsetAvailable = false;
    for (final p in peers.values) {
      p.inCall = false;
      p.micMuted = false;
      p.camMuted = false;
      p.screenSharing = false;
    }
    final wasSharing = webrtc.isScreenSharing;
    await webrtc.stopLocalMedia();
    if (wasSharing) {
      unawaited(_setMediaProjectionForeground(false));
    }
    unawaited(_syncCallNotification());
    notifyListeners();
  }

  Future<void> toggleMic() async {
    await webrtc.toggleMic();
    webrtc.broadcastChatJson({
      'type': 'media-state',
      ..._localMediaStatePayload(),
    });
    unawaited(_syncCallNotification());
    notifyListeners();
  }

  Future<void> toggleCam() async {
    final hasVideo = webrtc.localStream?.getVideoTracks().isNotEmpty ?? false;
    if (!hasVideo) {
      final camPerm = await Permission.camera.request();
      if (!camPerm.isGranted) {
        if (camPerm.isPermanentlyDenied) {
          showPermissionSettingsPrompt(
            'Camera permission is permanently denied. Enable it in Settings to turn on video.',
          );
        } else {
          showToast('Camera permission is required for video.');
        }
        return;
      }
    }
    final wasVideo = callWithVideo;
    final active = await webrtc.toggleCamOrEnableVideo(quality: videoQuality);
    if (active) {
      callWithVideo = true;
      if (!wasVideo) {
        await refreshAudioOutputs();
        if (!bluetoothAvailable &&
            !wiredHeadsetAvailable &&
            audioOutputRoute == AudioOutputRoute.earpiece) {
          await setAudioOutput(AudioOutputRoute.speaker);
        }
      }
    }
    webrtc.broadcastChatJson({
      'type': 'media-state',
      ..._localMediaStatePayload(),
    });
    notifyListeners();
  }

  Future<void> toggleScreenShare() async {
    if (screenShareBusy) return;
    screenShareBusy = true;
    notifyListeners();
    try {
      final wasSharing = webrtc.isScreenSharing;
      if (!wasSharing && Platform.isAndroid) {
        // Request POST_NOTIFICATIONS only on Android 13+ (API 33+).
        // Skipping on Android 12 avoids unnecessary activity pause/resume before capture.
        final sdk = await _getAndroidSdkInt();
        if (sdk >= 33) {
          try {
            await Permission.notification.request();
          } catch (_) {}
        }
      }
      final active = await webrtc.toggleScreenShare(
        onPermissionGrantedBeforeCapture: () => _setMediaProjectionForeground(true),
        onCaptureStopped: () async {
          await _setMediaProjectionForeground(false);
        },
      );
      if (!wasSharing && !active) {
        final detail = (webrtc.lastScreenShareError ?? '').trim();
        showToast(
          detail.isNotEmpty
              ? 'Screen share failed: $detail'
              : 'Screen sharing was cancelled or unavailable on this device.',
        );
      }
      webrtc.broadcastChatJson({
        'type': 'media-state',
        ..._localMediaStatePayload(),
      });
    } finally {
      screenShareBusy = false;
      notifyListeners();
    }
  }

  Future<void> setQuality(VideoQualityPreset q) async {
    videoQuality = q;
    await webrtc.applyVideoQuality(q);
    notifyListeners();
  }

  // =========================================================================
  // Live Location Sharing
  // =========================================================================

  Future<void> startLocationSharing() async {
    locationServiceDisabled = false;
    locationPermissionPermanentlyDenied = false;

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      locationServiceDisabled = true;
      showToast('Turn on your phone Location (GPS) toggle first.');
      notifyListeners();
      return;
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever) {
      locationPermissionPermanentlyDenied = true;
      showPermissionSettingsPrompt(
        'Location permission is permanently denied. Enable it in Settings to share live GPS.',
      );
      notifyListeners();
      return;
    }
    if (perm == LocationPermission.denied) {
      showToast('Location permission required.');
      notifyListeners();
      return;
    }

    locationConsentGiven = true;
    sharingLocation = true;
    await _savePrefs();
    unawaited(_syncCallNotification());
    await _pushCurrentLocation(showErrors: true);
    if (!sharingLocation || !inRoom || _disposed) return;
    _locationTimer?.cancel();
    _locationTimer = Timer.periodic(
      Duration(seconds: locationIntervalSec),
      (_) => _pushCurrentLocation(),
    );
    notifyListeners();
  }

  Future<void> _pushCurrentLocation({bool showErrors = false}) async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        locationServiceDisabled = true;
        showToast('Phone Location (GPS) was turned off — live sharing paused.');
        stopLocationSharing();
        return;
      }
      locationServiceDisabled = false;
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 12),
          ),
        );
      } on TimeoutException {
        pos = await Geolocator.getLastKnownPosition();
        if (pos == null) rethrow;
      }
      if (!sharingLocation || !inRoom || _disposed) return;
      final now = DateTime.now();
      locationPins[myPeerId] = LocationPin(
        peerId: myPeerId,
        name: displayName,
        lat: pos.latitude,
        lng: pos.longitude,
        accuracy: pos.accuracy,
        updatedAt: now,
        isSelf: true,
      );
      _dispatchAppPayload('room', {
        'type': 'location',
        'lat': pos.latitude,
        'lng': pos.longitude,
        'acc': pos.accuracy,
        'ts': now.millisecondsSinceEpoch,
      });
      notifyListeners();
    } on LocationServiceDisabledException {
      locationServiceDisabled = true;
      showToast('Turn on your phone Location (GPS) toggle.');
      stopLocationSharing();
    } catch (_) {
      if (showErrors) {
        showToast('Waiting for GPS fix — move near a window or check Location.');
      }
    }
  }

  void setLocationInterval(int seconds) {
    locationIntervalSec = seconds;
    unawaited(_savePrefs());
    if (sharingLocation) {
      _locationTimer?.cancel();
      _locationTimer = Timer.periodic(
        Duration(seconds: locationIntervalSec),
        (_) => _pushCurrentLocation(),
      );
    }
    notifyListeners();
  }

  void stopLocationSharing() {
    if (!sharingLocation) return;
    sharingLocation = false;
    _locationTimer?.cancel();
    _locationTimer = null;
    locationPins.remove(myPeerId);
    _dispatchAppPayload('room', {'type': 'location-stop'});
    unawaited(_syncCallNotification());
    notifyListeners();
  }

  void setMeetupPin(double lat, double lng, {String label = 'Meet here'}) {
    final pin = MeetupPin(
      lat: lat,
      lng: lng,
      label: label,
      setById: myPeerId,
      setByName: displayName,
      updatedAt: DateTime.now(),
      isSelf: true,
    );
    meetupPin = pin;
    _dispatchAppPayload('room', {
      'type': 'meetup-pin',
      'lat': lat,
      'lng': lng,
      'label': label,
      'senderName': displayName,
      'ts': pin.updatedAt.millisecondsSinceEpoch,
    });
    notifyListeners();
  }

  void clearMeetupPin() {
    if (meetupPin == null) return;
    meetupPin = null;
    _dispatchAppPayload('room', {'type': 'meetup-pin-clear'});
    notifyListeners();
  }

  double distanceMetersBetween(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const dist = Distance();
    return dist.as(
      LengthUnit.Meter,
      LatLng(lat1, lng1),
      LatLng(lat2, lng2),
    );
  }

  String formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    if (meters < 10000) return '${(meters / 1000).toStringAsFixed(2)} km';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String compassBearing(double lat1, double lng1, double lat2, double lng2) {
    const dist = Distance();
    final deg = (dist.bearing(LatLng(lat1, lng1), LatLng(lat2, lng2)) + 360) % 360;
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    return dirs[((deg + 22.5) / 45).floor() % 8];
  }

  // =========================================================================
  // Tic-Tac-Toe (HTML-Compatible: Invite / Accept / Move / Rematch / Leave + Bot)
  // =========================================================================

  void configureTtt({
    TttMode? mode,
    TttVariant? variant,
    TttDifficulty? difficulty,
  }) {
    if (ttt.mode == TttMode.peer && mode != null && mode != TttMode.peer) {
      leavePeerTtt(silent: true);
    }
    ttt = ttt.copyWith(
      mode: mode,
      variant: variant,
      difficulty: difficulty,
      board: List<String?>.filled(9, null),
      xMoves: const [],
      oMoves: const [],
      turn: 'X',
      clearWinner: true,
      winningLine: const [],
      seq: 0,
      rematchMe: false,
      rematchPeer: false,
    );
    notifyListeners();
  }

  void challengePeerTtt(String peerId) {
    final pName = peers[peerId]?.name ?? 'Peer';
    if (outgoingTttInvite != null && outgoingTttInvite!.peerId != peerId) {
      _dispatchAppPayload(outgoingTttInvite!.peerId, {
        'type': 'ttt-leave',
        'gameId': outgoingTttInvite!.gameId,
        'senderId': myPeerId,
      });
    }
    final gameId = 'g_${_uuid.v4().substring(0, 10)}';
    outgoingTttInvite = TttInvite(
      gameId: gameId,
      peerId: peerId,
      peerName: pName,
      variant: ttt.variant,
    );
    _dispatchAppPayload(peerId, {
      'type': 'ttt-invite',
      'gameId': gameId,
      'variant': ttt.variant.name,
      'senderId': myPeerId,
      'senderName': displayName,
    });
    showToast('Sent Tic-Tac-Toe challenge to $pName…');
    notifyListeners();
  }

  void cancelOutgoingTttInvite() {
    final out = outgoingTttInvite;
    if (out == null) return;
    outgoingTttInvite = null;
    _dispatchAppPayload(out.peerId, {
      'type': 'ttt-leave',
      'gameId': out.gameId,
      'senderId': myPeerId,
    });
    notifyListeners();
  }

  void acceptIncomingTttInvite() {
    final inv = incomingTttInvite;
    if (inv == null) return;
    incomingTttInvite = null;
    outgoingTttInvite = null;
    if (ttt.mode == TttMode.peer &&
        ttt.opponentId != null &&
        ttt.opponentId != inv.peerId) {
      leavePeerTtt(silent: true);
    }
    _dispatchAppPayload(inv.peerId, {
      'type': 'ttt-accept',
      'gameId': inv.gameId,
      'senderId': myPeerId,
    });
    ttt = TttGameState(
      gameId: inv.gameId,
      mode: TttMode.peer,
      variant: inv.variant,
      opponentId: inv.peerId,
      opponentName: inv.peerName,
      myMark: 'O',
    );
    activeTabIndex = 4;
    showToast('Match started vs ${inv.peerName}!');
    notifyListeners();
  }

  void declineIncomingTttInvite() {
    final inv = incomingTttInvite;
    if (inv == null) return;
    incomingTttInvite = null;
    _dispatchAppPayload(inv.peerId, {
      'type': 'ttt-decline',
      'gameId': inv.gameId,
      'senderId': myPeerId,
    });
    notifyListeners();
  }

  void leavePeerTtt({bool silent = false}) {
    if (ttt.mode == TttMode.peer && ttt.opponentId != null) {
      _dispatchAppPayload(ttt.opponentId!, {
        'type': 'ttt-leave',
        'gameId': ttt.gameId,
        'senderId': myPeerId,
      });
    }
    ttt = const TttGameState(mode: TttMode.bot);
    if (!silent) {
      showToast('Left Tic-Tac-Toe match.');
    }
    notifyListeners();
  }

  void makeTttMove(int index) {
    if (ttt.winner != null || ttt.board[index] != null) return;
    if (ttt.mode == TttMode.peer &&
        (ttt.opponentId == null || ttt.turn != ttt.myMark)) {
      return;
    }
    if (ttt.mode == TttMode.bot && ttt.turn != 'X') return;

    final moveMark = ttt.turn;
    final sentSeq = ttt.seq;
    _applyTttMove(index, moveMark);

    if (ttt.mode == TttMode.peer && ttt.opponentId != null) {
      _dispatchAppPayload(ttt.opponentId!, {
        'type': 'ttt-move',
        'gameId': ttt.gameId,
        'round': ttt.round,
        'seq': sentSeq,
        'cell': index,
        'idx': index,
        'mark': moveMark,
        'senderId': myPeerId,
      });
    } else if (ttt.mode == TttMode.bot && ttt.winner == null && ttt.turn == 'O') {
      Timer(const Duration(milliseconds: 280), _performBotMove);
    }
  }

  void _startNextTttPeerRound() {
    final nextFirst = ttt.round % 2 == 0 ? 'X' : 'O';
    ttt = ttt.copyWith(
      board: List<String?>.filled(9, null),
      xMoves: const [],
      oMoves: const [],
      turn: nextFirst,
      clearWinner: true,
      winningLine: const [],
      round: ttt.round + 1,
      seq: 0,
      rematchMe: false,
      rematchPeer: false,
    );
    notifyListeners();
  }

  void resetTttScores() {
    ttt = ttt.copyWith(
      board: List<String?>.filled(9, null),
      xMoves: const [],
      oMoves: const [],
      turn: 'X',
      clearWinner: true,
      winningLine: const [],
      xScore: 0,
      oScore: 0,
      draws: 0,
      round: 1,
      seq: 0,
    );
    notifyListeners();
  }

  void resetTttRound() {
    if (ttt.mode == TttMode.peer && ttt.opponentId != null) {
      if (ttt.winner == null) {
        leavePeerTtt();
        return;
      }
      if (ttt.rematchPeer) {
        _dispatchAppPayload(ttt.opponentId!, {
          'type': 'ttt-rematch',
          'gameId': ttt.gameId,
          'round': ttt.round,
          'senderId': myPeerId,
        });
        _startNextTttPeerRound();
      } else if (!ttt.rematchMe) {
        ttt = ttt.copyWith(rematchMe: true);
        _dispatchAppPayload(ttt.opponentId!, {
          'type': 'ttt-rematch',
          'gameId': ttt.gameId,
          'round': ttt.round,
          'senderId': myPeerId,
        });
        notifyListeners();
      }
      return;
    }

    final nextFirst = ttt.round % 2 == 0 ? 'X' : 'O';
    ttt = ttt.copyWith(
      board: List<String?>.filled(9, null),
      xMoves: const [],
      oMoves: const [],
      turn: nextFirst,
      clearWinner: true,
      winningLine: const [],
      round: ttt.round + 1,
      seq: 0,
    );
    if (ttt.mode == TttMode.bot && ttt.turn == 'O') {
      Timer(const Duration(milliseconds: 300), _performBotMove);
    }
    notifyListeners();
  }

  void _applyTttMove(int idx, String mark) {
    final nextBoard = List<String?>.from(ttt.board);
    final nextX = List<int>.from(ttt.xMoves);
    final nextO = List<int>.from(ttt.oMoves);

    if (ttt.variant == TttVariant.infinity) {
      final list = mark == 'X' ? nextX : nextO;
      if (list.length >= 3) {
        final oldest = list.removeAt(0);
        nextBoard[oldest] = null;
      }
      list.add(idx);
    } else {
      (mark == 'X' ? nextX : nextO).add(idx);
    }

    nextBoard[idx] = mark;
    final winCheck = _checkTttWinner(nextBoard);
    String? winner = winCheck.winner;
    if (winner == null && nextBoard.every((e) => e != null)) {
      winner = 'draw';
    }

    ttt = ttt.copyWith(
      board: nextBoard,
      xMoves: nextX,
      oMoves: nextO,
      turn: mark == 'X' ? 'O' : 'X',
      seq: ttt.seq + 1,
      winner: winner,
      winningLine: winCheck.line,
      xScore: winner == 'X' ? ttt.xScore + 1 : ttt.xScore,
      oScore: winner == 'O' ? ttt.oScore + 1 : ttt.oScore,
      draws: winner == 'draw' ? ttt.draws + 1 : ttt.draws,
    );
    notifyListeners();
  }

  void _performBotMove() {
    if (ttt.winner != null || ttt.turn != 'O') return;
    final empties = <int>[];
    for (int i = 0; i < 9; i++) {
      if (ttt.board[i] == null) empties.add(i);
    }
    if (empties.isEmpty) return;

    int chosen;
    final rng = Random();
    if (ttt.difficulty == TttDifficulty.easy ||
        (ttt.difficulty == TttDifficulty.medium && rng.nextBool())) {
      chosen = empties[rng.nextInt(empties.length)];
    } else {
      chosen = _bestBotMove(ttt.board);
    }
    _applyTttMove(chosen, 'O');
  }

  int _bestBotMove(List<String?> board) {
    if (ttt.variant == TttVariant.infinity) {
      final maxDepth = ttt.difficulty == TttDifficulty.hard ? 6 : 3;
      int bestScore = -9999;
      int move = board.indexWhere((e) => e == null);
      for (int i = 0; i < 9; i++) {
        if (board[i] != null) continue;
        final next = _simulateInfinityMove(board, ttt.xMoves, ttt.oMoves, i, 'O');
        final score = _minimaxInfinity(
          next.board,
          next.xMoves,
          next.oMoves,
          false,
          1,
          maxDepth,
          -9999,
          9999,
        );
        if (score > bestScore) {
          bestScore = score;
          move = i;
        }
      }
      return move;
    }

    int bestScore = -999;
    int move = board.indexWhere((e) => e == null);
    for (int i = 0; i < 9; i++) {
      if (board[i] != null) continue;
      final copy = List<String?>.from(board)..[i] = 'O';
      final score = _minimax(copy, false, 0, -999, 999);
      if (score > bestScore) {
        bestScore = score;
        move = i;
      }
    }
    return move;
  }

  ({List<String?> board, List<int> xMoves, List<int> oMoves}) _simulateInfinityMove(
    List<String?> board,
    List<int> xMoves,
    List<int> oMoves,
    int idx,
    String mark,
  ) {
    final nb = List<String?>.from(board);
    final nx = List<int>.from(xMoves);
    final no = List<int>.from(oMoves);
    final list = mark == 'X' ? nx : no;
    if (list.length >= 3) {
      final oldest = list.removeAt(0);
      nb[oldest] = null;
    }
    list.add(idx);
    nb[idx] = mark;
    return (board: nb, xMoves: nx, oMoves: no);
  }

  int _evalInfinityHeuristic(List<String?> b) {
    const lines = [
      [0, 1, 2],
      [3, 4, 5],
      [6, 7, 8],
      [0, 3, 6],
      [1, 4, 7],
      [2, 5, 8],
      [0, 4, 8],
      [2, 4, 6],
    ];
    int score = 0;
    for (final l in lines) {
      int oCount = 0;
      int xCount = 0;
      for (final idx in l) {
        if (b[idx] == 'O') oCount++;
        if (b[idx] == 'X') xCount++;
      }
      if (oCount == 2 && xCount == 0) score += 6;
      if (xCount == 2 && oCount == 0) score -= 6;
      if (oCount == 1 && xCount == 0) score += 1;
      if (xCount == 1 && oCount == 0) score -= 1;
    }
    if (b[4] == 'O') score += 2;
    if (b[4] == 'X') score -= 2;
    return score;
  }

  int _minimaxInfinity(
    List<String?> b,
    List<int> xMoves,
    List<int> oMoves,
    bool isMax,
    int depth,
    int maxDepth,
    int alpha,
    int beta,
  ) {
    final res = _checkTttWinner(b);
    if (res.winner == 'O') return 100 - depth;
    if (res.winner == 'X') return depth - 100;
    if (depth >= maxDepth) return _evalInfinityHeuristic(b);

    if (isMax) {
      int best = -9999;
      for (int i = 0; i < 9; i++) {
        if (b[i] != null) continue;
        final next = _simulateInfinityMove(b, xMoves, oMoves, i, 'O');
        final val = _minimaxInfinity(
          next.board,
          next.xMoves,
          next.oMoves,
          false,
          depth + 1,
          maxDepth,
          alpha,
          beta,
        );
        best = max(best, val);
        alpha = max(alpha, best);
        if (beta <= alpha) break;
      }
      return best;
    } else {
      int best = 9999;
      for (int i = 0; i < 9; i++) {
        if (b[i] != null) continue;
        final next = _simulateInfinityMove(b, xMoves, oMoves, i, 'X');
        final val = _minimaxInfinity(
          next.board,
          next.xMoves,
          next.oMoves,
          true,
          depth + 1,
          maxDepth,
          alpha,
          beta,
        );
        best = min(best, val);
        beta = min(beta, best);
        if (beta <= alpha) break;
      }
      return best;
    }
  }

  int _minimax(List<String?> b, bool isMax, int depth, int alpha, int beta) {
    final res = _checkTttWinner(b);
    if (res.winner == 'O') return 10 - depth;
    if (res.winner == 'X') return depth - 10;
    if (b.every((e) => e != null)) return 0;

    if (isMax) {
      int best = -999;
      for (int i = 0; i < 9; i++) {
        if (b[i] != null) continue;
        b[i] = 'O';
        best = max(best, _minimax(b, false, depth + 1, alpha, beta));
        b[i] = null;
        alpha = max(alpha, best);
        if (beta <= alpha) break;
      }
      return best;
    } else {
      int best = 999;
      for (int i = 0; i < 9; i++) {
        if (b[i] != null) continue;
        b[i] = 'X';
        best = min(best, _minimax(b, true, depth + 1, alpha, beta));
        b[i] = null;
        beta = min(beta, best);
        if (beta <= alpha) break;
      }
      return best;
    }
  }

  ({String? winner, List<int> line}) _checkTttWinner(List<String?> b) {
    const lines = [
      [0, 1, 2],
      [3, 4, 5],
      [6, 7, 8],
      [0, 3, 6],
      [1, 4, 7],
      [2, 5, 8],
      [0, 4, 8],
      [2, 4, 6],
    ];
    for (final line in lines) {
      final a = b[line[0]];
      if (a != null && a == b[line[1]] && a == b[line[2]]) {
        return (winner: a, line: line);
      }
    }
    return (winner: null, line: const []);
  }

  // =========================================================================
  // Incoming Peer App-Level Messages Router
  // =========================================================================

  Future<void> _handlePeerAppMessage(
      String peerId, Map<String, dynamic> msg) async {
    final type = msg['type'] as String?;
    final pName = peers[peerId]?.name ?? 'Peer';

    switch (type) {
      case 'dc-caps':
        final capPeer = peers[peerId];
        if (capPeer != null) {
          capPeer.supportsRtcSignal = msg['rtcSignal'] != false;
          capPeer.supportsBinFile = msg['binFile'] != false;
          capPeer.supportsResume = msg['resume'] == true;
          notifyListeners();
        }
        break;

      case 'msg':
      case 'chat':
        final scope = msg['scope'] == 'dm' ? peerId : 'room';
        final text = (msg['text'] as String?) ?? '';
        if (text.isEmpty) break;
        final incomingId = (msg['id'] as String?)?.trim();
        final resolvedId =
            (incomingId != null && incomingId.isNotEmpty) ? incomingId : _uuid.v4();
        if (messages.any((m) => m.id == resolvedId)) break;
        messages.add(ChatMessage(
          id: resolvedId,
          thread: scope,
          senderId: peerId,
          senderName: (msg['senderName'] as String?) ?? pName,
          isSelf: false,
          text: text,
          replyToId: msg['replyToId'] as String?,
          replyToSender: msg['replyToSender'] as String?,
          replyToPreview: msg['replyToPreview'] as String?,
        ));
        if (activeTabIndex != 1) unreadChatCount += 1;
        notifyListeners();
        break;

      case 'msg-react':
        final targetId = msg['msgId'] as String?;
        final emoji = msg['emoji'] as String?;
        final op = msg['op'] as String? ?? 'add';
        if (targetId != null && emoji != null && emoji.isNotEmpty) {
          for (final m in messages) {
            if (m.id == targetId) {
              final set = m.reactions.putIfAbsent(emoji, () => <String>{});
              if (op == 'remove') {
                set.remove(peerId);
                if (set.isEmpty) m.reactions.remove(emoji);
              } else {
                set.add(peerId);
              }
              notifyListeners();
              break;
            }
          }
        }
        break;

      case 'clipboard-sync':
        final cText = (msg['text'] as String?) ?? '';
        if (cText.trim().isEmpty) break;
        final cid = (msg['id'] as String?) ?? _uuid.v4();
        if (!clipboardSnippets.any((c) => c.id == cid)) {
          clipboardSnippets.insert(
            0,
            ClipboardSnippet(
              id: cid,
              text: cText,
              senderId: peerId,
              senderName: (msg['senderName'] as String?) ?? pName,
              isSelf: false,
            ),
          );
          if (clipboardSnippets.length > 15) clipboardSnippets.removeLast();
          showToast('$pName shared a clipboard snippet');
          notifyListeners();
        }
        break;

      case 'typing':
        final scope = msg['scope'] == 'dm' ? peerId : 'room';
        final map = _typingMap.putIfAbsent(scope, () => {});
        map[peerId]?.timer.cancel();
        if (msg['isTyping'] == true) {
          map[peerId] = (
            name: (msg['senderName'] as String?) ?? pName,
            timer: Timer(const Duration(seconds: 4), () {
              _typingMap[scope]?.remove(peerId);
              notifyListeners();
            }),
          );
        } else {
          map.remove(peerId);
        }
        notifyListeners();
        break;

      case 'file-bin-start':
        final tid = (msg['transferId'] as String? ?? '').trim();
        final size = (msg['size'] as num?)?.toInt() ?? 0;
        if (tid.isEmpty || size < 0) break;
        final fileName = (msg['fileName'] as String?) ?? 'file';
        final mimeType =
            (msg['mimeType'] as String?) ?? 'application/octet-stream';
        final thread = msg['scope'] == 'dm' ? peerId : 'room';
        try {
          final streamId = await webrtc.prepareIncomingFileStream(
            peerId: peerId,
            transferId: tid,
            fileName: fileName,
            mimeType: mimeType,
            thread: thread,
            totalBytes: size,
            inline: true,
          );
          await _sendPeerControlJson(peerId, {
            'type': 'file-bin-ready',
            'transferId': tid,
            'streamId': streamId,
            'window': WebRtcService.maxUnackedWindow,
          });
        } catch (_) {
          await _sendPeerControlJson(peerId, {
            'type': 'file-cancel',
            'transferId': tid,
            'role': 'receiver',
            'reason': 'Could not open file on device',
          });
        }
        break;

      case 'file-offer':
        final tid = msg['transferId'] as String? ?? _uuid.v4();
        final offerKey = '$peerId:$tid';
        final dup = _inFlightOfferKeys.contains(offerKey) ||
            incomingFileOffers.any(
              (o) => o.peerId == peerId && o.transferId == tid,
            );
        if (dup) break;
        _inFlightOfferKeys.add(offerKey);
        try {
          final fileName = (msg['fileName'] as String?) ?? 'large_file';
          final size = (msg['size'] as num?)?.toInt() ?? 0;
          final peerSupportsResume = (msg['resumable'] == true) ||
              (peers[peerId]?.supportsResume == true);
          final partial = peerSupportsResume
              ? await webrtc.getPartialResumeCandidate(peerId, fileName, size)
              : null;
          if (!incomingFileOffers
              .any((o) => o.peerId == peerId && o.transferId == tid)) {
            incomingFileOffers.add(PendingFileOffer(
              transferId: tid,
              peerId: peerId,
              peerName: pName,
              thread: msg['scope'] == 'dm' ? peerId : 'room',
              fileName: fileName,
              mimeType:
                  (msg['mimeType'] as String?) ?? 'application/octet-stream',
              size: size,
              channelKind: signalingMode == SignalingMode.nearby
                  ? TransferChannelKind.lanWifi
                  : TransferChannelKind.webrtcInternet,
              peerSupportsResume: peerSupportsResume,
              existingPartialBytes: partial?.bytes ?? 0,
              existingPartialPath: partial?.partialPath,
            ));
            showToast(
              partial != null
                  ? '$pName offered $fileName (resumable from cache)'
                  : '$pName wants to send a large file',
            );
            notifyListeners();
          }
        } finally {
          _inFlightOfferKeys.remove(offerKey);
        }
        break;

      case 'file-offer-cancel':
        final tid = msg['transferId'] as String? ?? '';
        incomingFileOffers.removeWhere(
            (o) => o.peerId == peerId && o.transferId == tid);
        notifyListeners();
        break;

      case 'file-accept':
        final tid = msg['transferId'] as String? ?? '';
        final sid = (msg['streamId'] as num?)?.toInt();
        final win = (msg['window'] as num?)?.toInt();
        final offset = (msg['offset'] as num?)?.toInt() ?? 0;
        final meta = _pendingOutgoingFileOffers.remove('$peerId:$tid') ??
            _resumableOutgoingMeta['$peerId:$tid'];
        if (meta != null && sid != null) {
          unawaited(webrtc.sendFileStreamToPeer(
            peerId: peerId,
            transferId: tid,
            filePath: meta.filePath,
            fileName: meta.fileName,
            mimeType: meta.mimeType,
            totalBytes: meta.totalBytes,
            scope: meta.scope,
            preAllocatedStreamId: sid,
            peerWindowBytes: win,
            startOffset: offset,
          ));
        }
        break;

      case 'file-resume-request':
        final tid = msg['transferId'] as String? ?? '';
        final sid = (msg['streamId'] as num?)?.toInt();
        final win = (msg['window'] as num?)?.toInt();
        final offset = (msg['offset'] as num?)?.toInt() ?? 0;
        final fName = msg['fileName'] as String?;
        final totalBytes = (msg['totalBytes'] as num?)?.toInt();
        var meta = _resumableOutgoingMeta['$peerId:$tid'];
        if (meta == null && fName != null && totalBytes != null) {
          for (final e in _resumableOutgoingMeta.entries) {
            if (e.key.startsWith('$peerId:') &&
                e.value.fileName == fName &&
                e.value.totalBytes == totalBytes) {
              meta = e.value;
              break;
            }
          }
        }
        if (meta != null && sid != null && await File(meta.filePath).exists()) {
          final existingItem = transfers['out:$peerId:$tid'];
          if (existingItem != null) {
            existingItem.status = TransferStatus.transferring;
            existingItem.transferredBytes = offset;
            existingItem.errorMessage = null;
          }
          notifyListeners();
          unawaited(webrtc.sendFileStreamToPeer(
            peerId: peerId,
            transferId: tid,
            filePath: meta.filePath,
            fileName: meta.fileName,
            mimeType: meta.mimeType,
            totalBytes: meta.totalBytes,
            scope: meta.scope,
            preAllocatedStreamId: sid,
            peerWindowBytes: win,
            startOffset: offset,
          ));
        } else {
          await _sendPeerControlJson(peerId, {
            'type': 'file-cancel',
            'transferId': tid,
            'role': 'sender',
            'reason': 'Source file no longer available on sender',
          });
        }
        break;

      case 'file-decline':
        final tid = msg['transferId'] as String? ?? '';
        final declinedMeta = _pendingOutgoingFileOffers.remove('$peerId:$tid');
        _resumableOutgoingMeta.remove('$peerId:$tid');
        final item = transfers['out:$peerId:$tid'];
        if (item != null) item.status = TransferStatus.declined;
        unawaited(_maybeDeleteCompletedStagingFile(declinedMeta?.filePath));
        showToast('$pName declined the file.');
        notifyListeners();
        break;

      case 'call-invite':
        final video = msg['video'] != false;
        // If already in a call, auto-join this peer cleanly like the web app
        if (inCall) {
          peers[peerId]?.inCall = true;
          _dispatchAppPayload(peerId, {
            'type': 'call-accept',
            'senderId': myPeerId,
            'dcSig': true,
            ..._localMediaStatePayload(),
          });
          notifyListeners();
          break;
        }
        incomingCall = IncomingCallInvite(
          peerId: peerId,
          peerName: (msg['senderName'] as String?) ?? pName,
          video: video,
        );
        _callRingTimer?.cancel();
        _callRingTimer = Timer(const Duration(seconds: 45), () {
          incomingCall = null;
          notifyListeners();
        });
        notifyListeners();
        break;

      case 'call-accept':
        final pInfo = peers[peerId];
        if (pInfo != null) {
          pInfo.inCall = true;
          if (msg.containsKey('mic')) pInfo.micMuted = msg['mic'] == false;
          if (msg.containsKey('cam')) pInfo.camMuted = msg['cam'] == false;
          if (msg.containsKey('screen')) {
            pInfo.screenSharing = msg['screen'] == true;
          }
        }
        showToast('$pName joined the call.');
        notifyListeners();
        break;

      case 'call-end':
        if (incomingCall?.peerId == peerId) {
          _callRingTimer?.cancel();
          incomingCall = null;
        }
        final endPeer = peers[peerId];
        if (endPeer != null) {
          endPeer.inCall = false;
          endPeer.micMuted = false;
          endPeer.camMuted = false;
          endPeer.screenSharing = false;
        }
        showToast('$pName left the call.');
        notifyListeners();
        break;

      case 'media-state':
        final pInfo = peers[peerId];
        if (pInfo != null) {
          pInfo.inCall = true;
          pInfo.micMuted = msg['mic'] == false;
          pInfo.camMuted = msg['cam'] == false;
          pInfo.screenSharing = msg['screen'] == true;
          notifyListeners();
        }
        break;

      case 'location':
        final lat = (msg['lat'] as num?)?.toDouble();
        final lng = (msg['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          locationPins[peerId] = LocationPin(
            peerId: peerId,
            name: pName,
            lat: lat,
            lng: lng,
            accuracy: (msg['acc'] as num?)?.toDouble() ?? 10,
            updatedAt: DateTime.now(),
            isSelf: false,
          );
          notifyListeners();
        }
        break;

      case 'location-stop':
        locationPins.remove(peerId);
        notifyListeners();
        break;

      case 'meetup-pin':
        final lat = (msg['lat'] as num?)?.toDouble();
        final lng = (msg['lng'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          meetupPin = MeetupPin(
            lat: lat,
            lng: lng,
            label: (msg['label'] as String?) ?? 'Meet here',
            setById: peerId,
            setByName: (msg['senderName'] as String?) ?? pName,
            updatedAt: DateTime.now(),
            isSelf: false,
          );
          showToast('$pName set a meetup pin');
          notifyListeners();
        }
        break;

      case 'meetup-pin-clear':
        if (meetupPin != null) {
          meetupPin = null;
          notifyListeners();
        }
        break;

      case 'ttt-invite':
        final gid = (msg['gameId'] as String?) ?? _uuid.v4().substring(0, 10);
        final variant = msg['variant'] == 'infinity'
            ? TttVariant.infinity
            : TttVariant.classic;
        if (ttt.mode == TttMode.peer && ttt.gameId == gid) break;
        // Simultaneous invite tie-break matching HTML
        if (outgoingTttInvite?.peerId == peerId) {
          if (myPeerId.compareTo(peerId) > 0) {
            outgoingTttInvite = null;
            incomingTttInvite = null;
            _dispatchAppPayload(peerId, {
              'type': 'ttt-accept',
              'gameId': gid,
              'senderId': myPeerId,
            });
            ttt = TttGameState(
              gameId: gid,
              mode: TttMode.peer,
              variant: variant,
              opponentId: peerId,
              opponentName: pName,
              myMark: 'O',
            );
            activeTabIndex = 4;
            showToast('Match started vs $pName!');
            notifyListeners();
          }
          break;
        }
        incomingTttInvite = TttInvite(
          gameId: gid,
          peerId: peerId,
          peerName: (msg['senderName'] as String?) ?? pName,
          variant: variant,
        );
        showToast('$pName challenged you to Tic-Tac-Toe!');
        notifyListeners();
        break;

      case 'ttt-accept':
        final gid = msg['gameId'] as String? ?? '';
        final out = outgoingTttInvite;
        if (out == null || out.peerId != peerId || (gid.isNotEmpty && gid != out.gameId)) {
          break;
        }
        outgoingTttInvite = null;
        incomingTttInvite = null;
        ttt = TttGameState(
          gameId: out.gameId,
          mode: TttMode.peer,
          variant: out.variant,
          opponentId: peerId,
          opponentName: pName,
          myMark: 'X',
        );
        activeTabIndex = 4;
        showToast('$pName accepted your Tic-Tac-Toe invite!');
        notifyListeners();
        break;

      case 'ttt-decline':
        final gid = msg['gameId'] as String? ?? '';
        if (outgoingTttInvite?.peerId == peerId &&
            (gid.isEmpty || gid == outgoingTttInvite?.gameId)) {
          outgoingTttInvite = null;
          showToast('$pName declined your game invite.');
          notifyListeners();
        }
        break;

      case 'ttt-move':
        final gid = msg['gameId'] as String?;
        if (ttt.mode != TttMode.peer ||
            ttt.opponentId != peerId ||
            (gid != null && ttt.gameId.isNotEmpty && gid != ttt.gameId)) {
          break;
        }
        final cell = (msg['cell'] as num?)?.toInt() ?? (msg['idx'] as num?)?.toInt();
        final mark = (msg['mark'] as String?) ?? ttt.turn;
        if (cell != null &&
            cell >= 0 &&
            cell < 9 &&
            ttt.board[cell] == null &&
            ttt.winner == null &&
            mark == ttt.turn &&
            mark != ttt.myMark) {
          _applyTttMove(cell, mark);
        }
        break;

      case 'ttt-rematch':
        if (ttt.mode != TttMode.peer || ttt.opponentId != peerId) break;
        if (ttt.rematchMe) {
          _startNextTttPeerRound();
        } else {
          ttt = ttt.copyWith(rematchPeer: true);
          showToast('$pName wants a rematch.');
          notifyListeners();
        }
        break;

      case 'ttt-leave':
        final gid = msg['gameId'] as String? ?? '';
        if (incomingTttInvite?.peerId == peerId &&
            (gid.isEmpty || gid == incomingTttInvite?.gameId)) {
          incomingTttInvite = null;
        }
        if (outgoingTttInvite?.peerId == peerId &&
            (gid.isEmpty || gid == outgoingTttInvite?.gameId)) {
          outgoingTttInvite = null;
          showToast('$pName declined your game invite.');
        }
        if (ttt.mode == TttMode.peer &&
            ttt.opponentId == peerId &&
            (gid.isEmpty || gid == ttt.gameId)) {
          ttt = const TttGameState(mode: TttMode.bot);
          showToast('$pName left the Tic-Tac-Toe match.');
        }
        notifyListeners();
        break;
    }
  }

  void _addSystemOrFileMessage({
    required String thread,
    required String senderId,
    required String senderName,
    required bool isSelf,
    required String fileName,
    required String mimeType,
    required int size,
    required String localPath,
    required String transferId,
  }) {
    messages.add(ChatMessage(
      id: _uuid.v4(),
      thread: thread,
      senderId: senderId,
      senderName: senderName,
      isSelf: isSelf,
      kind: mimeType.startsWith('audio/')
          ? ChatMessageKind.voiceNote
          : ChatMessageKind.file,
      fileName: fileName,
      mimeType: mimeType,
      fileSize: size,
      localFilePath: localPath,
      transferId: transferId,
    ));
    if (!isSelf && activeTabIndex != 1) {
      unreadChatCount += 1;
    }
  }

  Future<void> _refreshSavedFilesList() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final saveDir = Directory(p.join(dir.path, 'P2PRoom_Received'));
      if (!await saveDir.exists()) return;
      final entities = await saveDir.list().toList();
      final files = entities.whereType<File>().toList();
      final stats = <String, DateTime>{};
      for (final f in files) {
        stats[f.path] = await f.lastModified();
      }
      files.sort((a, b) => stats[b.path]!.compareTo(stats[a.path]!));
      receivedFilePaths
        ..clear()
        ..addAll(files.map((e) => e.path));
    } catch (_) {}
  }

  String cleanReceivedFileName(String pathOrName) {
    final base = p.basename(pathOrName);
    final stripped = base.replaceFirst(RegExp(r'^\d{10,14}_'), '').trim();
    return stripped.isEmpty ? base : stripped;
  }

  static const Map<String, String> _mimeByExt = {
    '.apk': 'application/vnd.android.package-archive',
    '.pdf': 'application/pdf',
    '.zip': 'application/zip',
    '.rar': 'application/vnd.rar',
    '.7z': 'application/x-7z-compressed',
    '.tar': 'application/x-tar',
    '.gz': 'application/gzip',
    '.json': 'application/json',
    '.txt': 'text/plain',
    '.log': 'text/plain',
    '.md': 'text/markdown',
    '.csv': 'text/csv',
    '.xml': 'text/xml',
    '.html': 'text/html',
    '.htm': 'text/html',
    '.doc': 'application/msword',
    '.docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    '.xls': 'application/vnd.ms-excel',
    '.xlsx':
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    '.ppt': 'application/vnd.ms-powerpoint',
    '.pptx':
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.png': 'image/png',
    '.webp': 'image/webp',
    '.gif': 'image/gif',
    '.heic': 'image/heic',
    '.heif': 'image/heif',
    '.svg': 'image/svg+xml',
    '.avif': 'image/avif',
    '.mp4': 'video/mp4',
    '.mov': 'video/quicktime',
    '.mkv': 'video/x-matroska',
    '.webm': 'video/webm',
    '.avi': 'video/x-msvideo',
    '.3gp': 'video/3gpp',
    '.mp3': 'audio/mpeg',
    '.m4a': 'audio/mp4',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
    '.opus': 'audio/ogg',
    '.aac': 'audio/aac',
    '.flac': 'audio/flac',
  };

  String inferMimeType(String fileName, [String? hint]) {
    final cleanName = cleanReceivedFileName(fileName).toLowerCase();
    final ext = p.extension(cleanName);
    final mapped = _mimeByExt[ext];
    if (mapped != null) return mapped;
    final h = hint?.trim();
    if (h != null && h.isNotEmpty && h != 'application/octet-stream') {
      return h;
    }
    return 'application/octet-stream';
  }

  Future<void> openReceivedFile(
    String filePath, {
    String? fileName,
    String? mimeType,
    bool chooseApp = false,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      showToast('File no longer exists on device.');
      return;
    }
    final cleanName = cleanReceivedFileName(fileName ?? filePath);
    final resolvedMime = inferMimeType(cleanName, mimeType);

    if (Platform.isAndroid) {
      try {
        final raw = await _nativeChannel.invokeMethod('openFile', {
          'path': filePath,
          'fileName': cleanName,
          'mimeType': resolvedMime,
          'chooseApp': chooseApp,
        });
        if (raw is Map) {
          if (raw['ok'] == true) return;
          if (raw['needsInstallPermission'] == true) {
            showToast(
              'Enable "Allow from this source" for P2P Room, then tap Open again.',
            );
            return;
          }
          final err = raw['error']?.toString().trim();
          if (err != null && err.isNotEmpty) {
            showToast(err);
            return;
          }
          return;
        }
      } on MissingPluginException {
        // Fall through to OpenFilex if native handler is unavailable
      } catch (_) {}
    }

    final res = await OpenFilex.open(filePath, type: resolvedMime);
    if (res.type != ResultType.done) {
      showToast(
        res.message.isNotEmpty
            ? res.message
            : 'No app found on this device to open $cleanName.',
      );
    }
  }

  Future<bool> saveReceivedFileToDevice(
    String filePath, {
    String? fileName,
    String? mimeType,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      showToast('File no longer exists on device.');
      return false;
    }
    final cleanName = cleanReceivedFileName(fileName ?? filePath);
    final resolvedMime = inferMimeType(cleanName, mimeType);

    if (Platform.isAndroid) {
      final sdk = await _getAndroidSdkInt();
      if (sdk > 0 && sdk < 29) {
        final perm = await Permission.storage.request();
        if (!perm.isGranted) {
          if (perm.isPermanentlyDenied) {
            showPermissionSettingsPrompt(
              'Storage permission is permanently denied. Enable it in Settings to save files to Downloads.',
            );
          } else {
            showToast('Storage permission is required to save into Downloads.');
          }
          return false;
        }
      }
      try {
        final raw = await _nativeChannel.invokeMethod('saveToDownloads', {
          'path': filePath,
          'fileName': cleanName,
          'mimeType': resolvedMime,
        });
        if (raw is Map && raw['ok'] == true) {
          savedToDevicePaths.add(filePath);
          final location =
              raw['location']?.toString() ?? 'Downloads/P2P Room/$cleanName';
          showToast('Saved to $location');
          notifyListeners();
          return true;
        }
        final err = (raw is Map ? raw['error']?.toString() : null) ??
            'Could not save file to device.';
        showToast(err);
        return false;
      } catch (e) {
        showToast('Save failed: $e');
        return false;
      }
    }

    showToast('Saved inside P2P Room folder.');
    return true;
  }

  Future<void> saveAllReceivedFilesToDevice() async {
    final pending = receivedFilePaths
        .where((fp) => !savedToDevicePaths.contains(fp))
        .toList();
    if (pending.isEmpty) {
      showToast('All received files are already saved to Downloads/P2P Room.');
      return;
    }
    int savedCount = 0;
    for (final fp in pending) {
      final file = File(fp);
      if (!await file.exists()) continue;
      final cleanName = cleanReceivedFileName(fp);
      final resolvedMime = inferMimeType(cleanName);
      if (Platform.isAndroid) {
        final sdk = await _getAndroidSdkInt();
        if (sdk > 0 && sdk < 29) {
          final perm = await Permission.storage.request();
          if (!perm.isGranted) {
            if (perm.isPermanentlyDenied) {
              showPermissionSettingsPrompt(
                'Storage permission is permanently denied. Enable it in Settings to save files to Downloads.',
              );
            } else {
              showToast('Storage permission is required to save into Downloads.');
            }
            return;
          }
        }
        try {
          final raw = await _nativeChannel.invokeMethod('saveToDownloads', {
            'path': fp,
            'fileName': cleanName,
            'mimeType': resolvedMime,
          });
          if (raw is Map && raw['ok'] == true) {
            savedToDevicePaths.add(fp);
            savedCount++;
          }
        } catch (_) {}
      } else {
        savedToDevicePaths.add(fp);
        savedCount++;
      }
    }
    notifyListeners();
    if (savedCount > 0) {
      showToast(
        'Saved $savedCount file${savedCount == 1 ? '' : 's'} to Downloads/P2P Room',
      );
    } else {
      showToast('Could not save files to Downloads.');
    }
  }
}
