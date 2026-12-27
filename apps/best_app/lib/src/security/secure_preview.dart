import 'package:flutter/services.dart';

/// Best-effort bridge for the native `FLAG_SECURE` switch.
///
/// Pure Flutter cannot set Android's secure-window flag, so the app also
/// draws an opaque privacy cover whenever it leaves the foreground. If a host
/// implements `app.best/security#setSecurePreview` the flag is toggled too;
/// a missing handler is silently ignored.
abstract final class SecurePreview {
  static const MethodChannel _channel = MethodChannel('app.best/security');

  static Future<void> setEnabled(bool enabled) async {
    try {
      await _channel.invokeMethod<void>(
        'setSecurePreview',
        <String, Object?>{'enabled': enabled},
      );
    } catch (_) {
      // No native handler on this platform: the Flutter cover still applies.
    }
  }
}
