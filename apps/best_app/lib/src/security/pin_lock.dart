import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Immutable record of a salted PIN hash. The PIN itself is never stored.
class PinRecord {
  const PinRecord({required this.salt, required this.hash});

  final String salt;
  final String hash;
}

/// Salted, iterated SHA-256 hashing for the app PIN fallback.
///
/// This is a local convenience lock, not a full disk-encryption key: the app
/// data itself remains protected by Android's own sandbox.
abstract final class PinCodec {
  static const int _rounds = 12000;

  static bool isValidPin(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);

  static PinRecord create(String pin) {
    final random = Random.secure();
    final saltBytes = List<int>.generate(16, (_) => random.nextInt(256));
    final salt = base64Encode(saltBytes);
    return PinRecord(salt: salt, hash: _derive(pin, salt));
  }

  static bool verify(PinRecord record, String pin) {
    final candidate = _derive(pin, record.salt);
    if (candidate.length != record.hash.length) return false;
    var diff = 0;
    for (var i = 0; i < candidate.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ record.hash.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _derive(String pin, String salt) {
    List<int> bytes = utf8.encode('$salt:$pin');
    for (var i = 0; i < _rounds; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
  }
}
