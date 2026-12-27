import 'dart:convert';

import 'package:best_data/best_data.dart';

/// Password-protected backup envelopes.
///
/// The payload is encrypted with AES-256-GCM and a PBKDF2-HMAC-SHA256 key
/// through the same well-tested [SyncCipher] that protects WebDAV sync. The
/// envelope is JSON, so a reader can see that it is a Best encrypted file while
/// the shelf, history and settings stay opaque.
abstract final class EncryptedBackup {
  static bool isEncrypted(String raw) {
    final trimmed = raw.trimLeft();
    if (!trimmed.startsWith('{')) return false;
    try {
      final parsed = jsonDecode(trimmed);
      if (parsed is! Map<String, Object?>) return false;
      return parsed['format'] == SyncCipher.format;
    } catch (_) {
      return false;
    }
  }

  static Future<String> seal({
    required String plaintext,
    required String passphrase,
  }) {
    return SyncCipher.seal(plaintext: plaintext, passphrase: passphrase);
  }

  static Future<String> open({
    required String envelope,
    required String passphrase,
  }) {
    return SyncCipher.open(envelope: envelope, passphrase: passphrase);
  }
}
