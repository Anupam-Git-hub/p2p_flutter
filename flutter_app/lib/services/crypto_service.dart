import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart' as std_crypto;
import 'package:flutter/services.dart';
import 'package:pointycastle/export.dart';

class RoomCryptoKeys {
  final String roomHash;
  final Uint8List aesKey;

  const RoomCryptoKeys({
    required this.roomHash,
    required this.aesKey,
  });
}

/// Wire-compatible cryptography, room naming, and manual SDP compression
/// matching p2p-room_updateddownl_c5cd688e.html byte-for-byte.
class CryptoService {
  static const String defaultRoom = 'p2p-mesh-demo-room-94821';
  static const int _pbkdf2Iterations = 100000;
  static const int _ivLength = 12;
  static const int _maxEncryptedChars = 48000;
  static const MethodChannel _nativeChannel =
      MethodChannel('com.p2proom.app/native');
  static final Map<String, RoomCryptoKeys> _keyCache = {};
  static final Random _rng = Random.secure();

  /// Exact cycling display-name examples (`gn`) from the HTML file.
  static const List<String> exampleDisplayNames = [
    'e.g. Ranchhoddas Shamaldas Chanchad',
    'e.g. Pushpa Raj',
    'e.g. Bareilly Ki Barfi',
    'e.g. Baburao Ganpatrao Apte',
    'e.g. Kill Bill Pandey',
    'e.g. Lucknow Ki Lassi',
    'e.g. Pandit Gangadhar Vidyadhar Mayadhar Omkarnath Shastri',
  ];

  static const List<String> _adj = [
    'calm', 'amber', 'crisp', 'north', 'slate', 'clear', 'cedar', 'quiet',
    'lunar', 'silver', 'bright', 'coral', 'maple', 'river', 'frost', 'swift',
  ];
  static const List<String> _noun = [
    'harbor', 'studio', 'mesa', 'bridge', 'cove', 'summit', 'field', 'orbit',
    'meadow', 'ridge', 'beacon', 'grove', 'delta', 'plaza', 'pine', 'haven',
  ];
  static const String _passAlphabet =
      'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// Matches HTML `En(e)`: trims, lowercases, replaces invalid chars with '-', collapses '--', max 48 chars.
  static String sanitizeRoomName(String raw) {
    final normalized = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '-')
        .replaceAll(RegExp(r'-+'), '-');
    if (normalized.isEmpty) return defaultRoom;
    return normalized.length > 48 ? normalized.substring(0, 48) : normalized;
  }

  /// Matches HTML `ar()`
  static String generateRandomRoom() {
    final a = _adj[_rng.nextInt(_adj.length)];
    final n = _noun[_rng.nextInt(_noun.length)];
    final hex = List.generate(4, (_) => _rng.nextInt(16).toRadixString(16)).join();
    return '$a-$n-$hex';
  }

  /// Matches HTML `or()`
  static String generateRandomPassphrase() {
    final chars = List.generate(
      16,
      (_) => _passAlphabet[_rng.nextInt(_passAlphabet.length)],
    );
    return '${chars.sublist(0, 4).join()}-${chars.sublist(4, 8).join()}-'
        '${chars.sublist(8, 12).join()}-${chars.sublist(12, 16).join()}';
  }

  static Uint8List _randomBytes(int length) {
    final out = Uint8List(length);
    for (int i = 0; i < length; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  /// Derives {roomHash, aesKey} matching WebCrypto PBKDF2-SHA256 (100k iterations).
  /// Fast path: in-memory cache (0 ms) -> native Android BoringSSL (~20-60 ms)
  /// -> pure-Dart Isolate.run fallback (for older Android API <26 or non-ASCII).
  static Future<RoomCryptoKeys> deriveRoomKeys(
    String room,
    String passphrase,
  ) async {
    final cleanRoom = sanitizeRoomName(room);
    final cleanPass = passphrase.trim();
    final cacheKey = '$cleanRoom\u0000$cleanPass';
    final cached = _keyCache[cacheKey];
    if (cached != null) return cached;

    final passwordStr = '$cleanRoom $cleanPass';
    final saltBytes = Uint8List.fromList(utf8.encode('p2p-room-v1:salt:$cleanRoom'));

    try {
      final nativeRes = await _nativeChannel.invokeMethod<dynamic>(
        'deriveRoomKeys',
        <String, dynamic>{
          'password': passwordStr,
          'salt': saltBytes,
          'iterations': _pbkdf2Iterations,
        },
      );
      if (nativeRes is Map) {
        final hash = nativeRes['roomHash'] as String?;
        final aes = nativeRes['aesKey'];
        if (hash != null && hash.length == 64 && aes is Uint8List && aes.length == 32) {
          final keys = RoomCryptoKeys(roomHash: hash, aesKey: aes);
          _keyCache[cacheKey] = keys;
          return keys;
        }
      }
    } catch (_) {}

    final keys = await Isolate.run(() {
      final passwordBytes = utf8.encode(passwordStr);
      final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
        ..init(Pbkdf2Parameters(
          saltBytes,
          _pbkdf2Iterations,
          64,
        ));

      final derived = derivator.process(Uint8List.fromList(passwordBytes));
      final roomPreimage = derived.sublist(0, 32);
      final aesKey = Uint8List.fromList(derived.sublist(32, 64));

      final digest = std_crypto.sha256.convert(roomPreimage);
      return RoomCryptoKeys(roomHash: digest.toString(), aesKey: aesKey);
    });
    _keyCache[cacheKey] = keys;
    return keys;
  }

  static String encryptJson(Uint8List aesKey, Map<String, dynamic> payload) {
    final iv = _randomBytes(_ivLength);
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));

    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(KeyParameter(aesKey), 128, iv, Uint8List(0)),
      );

    final encrypted = cipher.process(plaintext);
    final out = Uint8List(iv.length + encrypted.length)
      ..setRange(0, iv.length, iv)
      ..setRange(iv.length, iv.length + encrypted.length, encrypted);

    return base64Encode(out);
  }

  static Map<String, dynamic>? decryptJson(Uint8List aesKey, String encoded) {
    if (encoded.isEmpty || encoded.length > _maxEncryptedChars) return null;
    try {
      final raw = base64Decode(encoded);
      if (raw.length < 28) return null;
      final iv = raw.sublist(0, _ivLength);
      final cipherBytes = raw.sublist(_ivLength);

      final cipher = GCMBlockCipher(AESEngine())
        ..init(
          false,
          AEADParameters(KeyParameter(aesKey), 128, iv, Uint8List(0)),
        );

      final plainBytes = cipher.process(cipherBytes);
      final decoded = jsonDecode(utf8.decode(plainBytes));
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Manual QR / Copy-Paste compression compatible with HTML `z.` (deflate-raw) & `r.` (raw).
  static String encodeManualSignal(Map<String, dynamic> data) {
    final jsonBytes = utf8.encode(jsonEncode(data));
    try {
      final compressed = ZLibCodec(raw: true).encode(jsonBytes);
      return 'z.${_toUrlBase64(compressed)}';
    } catch (_) {
      return 'r.${_toUrlBase64(jsonBytes)}';
    }
  }

  static Map<String, dynamic>? decodeManualSignal(String rawInput) {
    String text = rawInput.trim();
    if (text.isEmpty) return null;

    if (text.contains('#offer=')) {
      text = text.split('#offer=').last.split('&').first;
    } else if (text.contains('#answer=')) {
      text = text.split('#answer=').last.split('&').first;
    }

    try {
      List<int> jsonBytes;
      if (text.startsWith('z.')) {
        final payload = _fromUrlBase64(text.substring(2));
        if (payload.length > _maxEncryptedChars) return null;
        final decoded = ZLibCodec(raw: true).decode(payload);
        if (decoded.length > 65536) return null;
        jsonBytes = decoded;
      } else if (text.startsWith('r.')) {
        final decoded = _fromUrlBase64(text.substring(2));
        if (decoded.length > 65536) return null;
        jsonBytes = decoded;
      } else {
        if (text.length > 65536) return null;
        final parsed = jsonDecode(text);
        return parsed is Map<String, dynamic> ? parsed : null;
      }
      final parsed = jsonDecode(utf8.decode(jsonBytes));
      return parsed is Map<String, dynamic> ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  static String _toUrlBase64(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static List<int> _fromUrlBase64(String b64) {
    String normalized = b64.replaceAll('-', '+').replaceAll('_', '/');
    while (normalized.length % 4 != 0) {
      normalized += '=';
    }
    return base64Decode(normalized);
  }

  static const List<String> _sasWords = [
    'amber', 'anchor', 'apple', 'atlas', 'aurora', 'beacon', 'birch', 'breeze',
    'bridge', 'canyon', 'cedar', 'cinder', 'cloud', 'clover', 'cobalt', 'comet',
    'copper', 'coral', 'crater', 'crest', 'crimson', 'crystal', 'cypress', 'dawn',
    'delta', 'drift', 'dune', 'echo', 'ember', 'emerald', 'falcon', 'fern',
    'fjord', 'flint', 'forest', 'frost', 'galaxy', 'glacier', 'granite', 'grove',
    'harbor', 'haven', 'hazel', 'horizon', 'indigo', 'island', 'ivory', 'jade',
    'jasper', 'kestrel', 'lagoon', 'lantern', 'larch', 'laurel', 'linen', 'lotus',
    'lunar', 'maple', 'marble', 'meadow', 'mesa', 'mist', 'monarch', 'moss',
  ];

  /// Computes a deterministic 4-word + 6-digit SAS safety fingerprint
  /// between two peers in the room (order-independent across peers).
  static ({String words, String digits}) computeSafetyFingerprint({
    required String room,
    required String passphrase,
    required String localPeerId,
    required String remotePeerId,
  }) {
    final cleanRoom = sanitizeRoomName(room);
    final ids = [localPeerId.trim(), remotePeerId.trim()]..sort();
    final seed = utf8.encode(
      'p2p-sas-v1:$cleanRoom:${passphrase.trim()}:${ids[0]}:${ids[1]}',
    );
    final digest = std_crypto.sha256.convert(seed).bytes;
    final words = [
      _sasWords[digest[0] % _sasWords.length],
      _sasWords[digest[1] % _sasWords.length],
      _sasWords[digest[2] % _sasWords.length],
      _sasWords[digest[3] % _sasWords.length],
    ].join(' · ');
    final numVal =
        ((digest[4] << 16) | (digest[5] << 8) | digest[6]) % 1000000;
    final digits = numVal.toString().padLeft(6, '0');
    return (words: words, digits: digits);
  }

  /// Room-level deterministic safety fingerprint derived from room name + passphrase.
  static ({String words, String digits}) computeRoomSafetyCode({
    required String room,
    required String passphrase,
  }) {
    final cleanRoom = sanitizeRoomName(room);
    final seed = utf8.encode('p2p-room-sas-v1:$cleanRoom:${passphrase.trim()}');
    final digest = std_crypto.sha256.convert(seed).bytes;
    final words = [
      _sasWords[digest[0] % _sasWords.length],
      _sasWords[digest[1] % _sasWords.length],
      _sasWords[digest[2] % _sasWords.length],
      _sasWords[digest[3] % _sasWords.length],
    ].join(' · ');
    final numVal =
        ((digest[4] << 16) | (digest[5] << 8) | digest[6]) % 1000000;
    final digits = numVal.toString().padLeft(6, '0');
    return (words: words, digits: digits);
  }
}
