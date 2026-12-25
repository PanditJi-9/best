import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/engine_interfaces.dart';

/// Restored & adapted bounded disk + RAM LRU image cache from `legacy-prototype`.
/// Deduplicates in-flight requests, enforces a 160 MB disk cap and 24-entry RAM cap,
/// and supports authenticated headers and local file lookup for ML Kit OCR.
class PageImageCache implements ImageCacheEngine {
  PageImageCache({
    required http.Client client,
    Directory? directory,
    this.maxBytes = 160 * 1024 * 1024,
    this.memoryEntries = 24,
  }) : _client = client,
       _directory = directory;

  final http.Client _client;
  final int maxBytes;
  final int memoryEntries;

  Directory? _directory;
  final LinkedHashMap<String, Uint8List> _memory =
      LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  int _writesSincePrune = 0;

  String _key(String url, Map<String, String>? headers) {
    final StringBuffer sb = StringBuffer(url);
    if (headers != null && headers.isNotEmpty) {
      final List<String> keys = headers.keys.toList()..sort();
      for (final String k in keys) {
        sb
          ..write('|')
          ..write(k.toLowerCase())
          ..write('=')
          ..write(headers[k]);
      }
    }
    return sha256.convert(utf8.encode(sb.toString())).toString();
  }

  Future<Directory?> _resolveDir() async {
    if (_directory != null) return _directory;
    try {
      final Directory base = await getTemporaryDirectory();
      final Directory dir = Directory(p.join(base.path, 'page_image_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _directory = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  void _touchMemory(String key, Uint8List bytes) {
    _memory.remove(key);
    _memory[key] = bytes;
    while (_memory.length > memoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  @override
  Uint8List? memoryBytes(String url, {Map<String, String>? headers}) {
    final String key = _key(url, headers);
    final Uint8List? hit = _memory[key];
    if (hit != null) {
      _touchMemory(key, hit);
    }
    return hit;
  }

  @override
  Future<Uint8List?> load(String url, {Map<String, String>? headers}) {
    final String key = _key(url, headers);
    final Uint8List? mem = _memory[key];
    if (mem != null) {
      _touchMemory(key, mem);
      return Future<Uint8List?>.value(mem);
    }
    return _inFlight.putIfAbsent(key, () {
      final Future<Uint8List?> future = _fetchOrRead(key, url, headers);
      unawaited(
        future.whenComplete(() {
          if (identical(_inFlight[key], future)) {
            _inFlight.remove(key);
          }
        }),
      );
      return future;
    });
  }

  @override
  Future<File?> cachedFile(String url, {Map<String, String>? headers}) async {
    final Directory? dir = await _resolveDir();
    if (dir == null) return null;
    final String key = _key(url, headers);
    final File f = File(p.join(dir.path, '$key.img'));
    if (await f.exists()) return f;
    final Uint8List? bytes = await load(url, headers: headers);
    if (bytes == null || bytes.isEmpty) return null;
    return await f.exists() ? f : null;
  }

  Future<Uint8List?> _fetchOrRead(
    String key,
    String url,
    Map<String, String>? headers,
  ) async {
    final Directory? dir = await _resolveDir();
    final File? file = dir != null ? File(p.join(dir.path, '$key.img')) : null;

    if (file != null && await file.exists()) {
      try {
        final Uint8List bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          _touchMemory(key, bytes);
          return bytes;
        }
      } catch (_) {}
    }

    try {
      final Uri uri = Uri.parse(url);
      final http.Response res = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 25));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final Uint8List bytes = res.bodyBytes;
      if (bytes.isEmpty) return null;

      _touchMemory(key, bytes);
      if (file != null) {
        try {
          await file.writeAsBytes(bytes, flush: false);
          _writesSincePrune++;
          if (_writesSincePrune >= 20) {
            _writesSincePrune = 0;
            unawaited(_pruneDisk());
          }
        } catch (_) {}
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pruneDisk() async {
    final Directory? dir = await _resolveDir();
    if (dir == null) return;
    try {
      final List<File> files = <File>[];
      int total = 0;
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is File) {
          final FileStat stat = await entity.stat();
          total += stat.size;
          files.add(entity);
        }
      }
      if (total <= maxBytes) return;
      files.sort((File a, File b) {
        return a.lastModifiedSync().compareTo(b.lastModifiedSync());
      });
      for (final File f in files) {
        if (total <= maxBytes) break;
        final int size = await f.length();
        await f.delete();
        total -= size;
      }
    } catch (_) {}
  }

  @override
  Future<int> diskUsageBytes() async {
    final Directory? dir = await _resolveDir();
    if (dir == null || !await dir.exists()) return 0;
    int total = 0;
    try {
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is File) {
          total += await entity.length();
        }
      }
    } catch (_) {}
    return total;
  }

  @override
  Future<void> clear() async {
    _memory.clear();
    final Directory? dir = await _resolveDir();
    if (dir == null || !await dir.exists()) return;
    try {
      await for (final FileSystemEntity entity in dir.list()) {
        if (entity is File) {
          await entity.delete();
        }
      }
    } catch (_) {}
  }
}
