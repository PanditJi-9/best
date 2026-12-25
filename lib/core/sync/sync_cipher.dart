import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Thrown when an encrypted backup or WebDAV envelope cannot be opened.
class SyncCipherException implements Exception {
  const SyncCipherException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Restored & adapted AES-256-GCM + PBKDF2-HMAC-SHA256 cipher from `legacy-prototype`.
class SyncCipher {
  const SyncCipher._();

  static const String format = 'best.sync';
  static const int version = 1;
  static const int defaultIterations = 150000;
  static final List<int> _aad = utf8.encode('$format.v$version');

  static Future<SecretKey> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) {
    final Pbkdf2 pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(password: passphrase, nonce: salt);
  }

  static Future<String> seal({
    required String plaintext,
    required String passphrase,
    int iterations = defaultIterations,
    Random? random,
  }) async {
    if (passphrase.trim().length < 4) {
      throw const SyncCipherException(
        'Passphrase must be at least 4 characters.',
      );
    }
    final Random rng = random ?? Random.secure();
    final List<int> salt = List<int>.generate(16, (int _) => rng.nextInt(256));
    final SecretKey key = await _deriveKey(passphrase, salt, iterations);
    final AesGcm algorithm = AesGcm.with256bits();
    final List<int> nonce = algorithm.newNonce();
    final SecretBox box = await algorithm.encrypt(
      utf8.encode(plaintext),
      secretKey: key,
      nonce: nonce,
      aad: _aad,
    );

    return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
      'format': format,
      'v': version,
      'kdf': 'pbkdf2-sha256',
      'iter': iterations,
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'mac': base64Encode(box.mac.bytes),
      'data': base64Encode(box.cipherText),
    });
  }

  static Future<String> open({
    required String envelopeJson,
    required String passphrase,
  }) async {
    if (passphrase.trim().length < 4) {
      throw const SyncCipherException(
        'Passphrase must be at least 4 characters.',
      );
    }
    try {
      final Map<String, dynamic> map =
          jsonDecode(envelopeJson) as Map<String, dynamic>;
      if (map['format'] != format) {
        throw const SyncCipherException('Unrecognized backup format.');
      }
      final int iterations =
          (map['iter'] as num?)?.toInt() ?? defaultIterations;
      final List<int> salt = base64Decode(map['salt'] as String);
      final List<int> nonce = base64Decode(map['nonce'] as String);
      final List<int> mac = base64Decode(map['mac'] as String);
      final List<int> data = base64Decode(map['data'] as String);
      final SecretKey key = await _deriveKey(passphrase, salt, iterations);
      final AesGcm algorithm = AesGcm.with256bits();
      final List<int> clear = await algorithm.decrypt(
        SecretBox(data, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
        aad: _aad,
      );
      return utf8.decode(clear);
    } on SyncCipherException {
      rethrow;
    } catch (_) {
      throw const SyncCipherException(
        'Wrong passphrase or corrupted backup file.',
      );
    }
  }
}
