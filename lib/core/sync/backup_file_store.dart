import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/engine_interfaces.dart';
import 'sync_cipher.dart';

/// Real encrypted `.bestbak` local backup store with automatic pre-import safety snapshot.
class BackupFileStore {
  const BackupFileStore._();

  static Future<File> exportEncrypted({
    required LibraryRepository repository,
    required String passphrase,
  }) async {
    final Map<String, Object?> snapshot = await repository.exportSnapshotJson();
    final String sealed = await SyncCipher.seal(
      plaintext: jsonEncode(snapshot),
      passphrase: passphrase,
    );
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory dir = Directory(p.join(docs.path, 'backups'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final String stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      ':',
      '-',
    );
    final File file = File(p.join(dir.path, 'best-$stamp.bestbak'));
    await file.writeAsString(sealed, flush: true);
    return file;
  }

  static Future<File?> pickAndImportEncrypted({
    required LibraryRepository repository,
    required String passphrase,
  }) async {
    final FilePickerResult? picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
    );
    final String? path = picked?.files.single.path;
    if (path == null) return null;

    // 1. Always capture an automatic pre-import safety snapshot first.
    final File safetySnapshot = await exportEncrypted(
      repository: repository,
      passphrase: passphrase,
    );

    // 2. Decrypt and import the chosen backup.
    final String envelope = await File(path).readAsString();
    final String plaintext = await SyncCipher.open(
      envelopeJson: envelope,
      passphrase: passphrase,
    );
    final Map<String, Object?> snapshot = Map<String, Object?>.from(
      jsonDecode(plaintext) as Map<dynamic, dynamic>,
    );
    await repository.importSnapshotJson(snapshot);
    return safetySnapshot;
  }
}
