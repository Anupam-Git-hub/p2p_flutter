import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as std_crypto;
import 'package:pointycastle/export.dart';

class RoomCryptoKeys {
  final String roomHash;
  final Uint8List aesKey;

  const RoomCryptoKeys({
    required this.roomHash,
    required this.aesKey,
  });
}

/// Wire-compatible cryptography & manual SDP compression matching
/// p2p-room_updateddownl_c5cd688e.html byte-for-byte.
class CryptoService {
  static const int _pbkdf2Iterations = 100000;
  static const int _ivLength = 12;
  static const int _maxEncryptedChars = 48000;
  static final Random _rng = Random.secure();

  static Uint8List _randomBytes(int length) {
    final out = Uint8List(length);
    for (int i = 0; i < length; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  /// Derives {roomHash, aesKey} identically to WebCrypto PBKDF2-SHA256:
  /// password = "${room}\0${passphrase.trim()}"
  /// salt     = "p2p-room-v1:salt:${room}"
  /// 512 bits -> first 32 bytes SHA-256 hex = roomHash; next 32 bytes = AES-256-GCM key.
  static Future<RoomCryptoKeys> deriveRoomKeys(
    String room,
    String passphrase,
  ) async {
    final passwordBytes = utf8.encode('$room\u0000${passphrase.trim()}');
    final saltBytes = utf8.encode('p2p-room-v1:salt:$room');

    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(Uint8List.fromList(saltBytes), _pbkdf2Iterations, 64));

    final derived = derivator.process(Uint8List.fromList(passwordBytes));
    final roomPreimage = derived.sublist(0, 32);
    final aesKey = Uint8List.fromList(derived.sublist(32, 64));

    final digest = std_crypto.sha256.convert(roomPreimage);
    return RoomCryptoKeys(roomHash: digest.toString(), aesKey: aesKey);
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
      if (raw.length < 28) return null; // 12 IV + >=16 tag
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

    // Extract fragment if pasted as full #offer= or #answer= URL
    if (text.contains('#offer=')) {
      text = text.split('#offer=').last.split('&').first;
    } else if (text.contains('#answer=')) {
      text = text.split('#answer=').last.split('&').first;
    }

    try {
      List<int> jsonBytes;
      if (text.startsWith('z.')) {
        final payload = _fromUrlBase64(text.substring(2));
        jsonBytes = ZLibCodec(raw: true).decode(payload);
      } else if (text.startsWith('r.')) {
        jsonBytes = _fromUrlBase64(text.substring(2));
      } else {
        // Fallback plain JSON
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
}
