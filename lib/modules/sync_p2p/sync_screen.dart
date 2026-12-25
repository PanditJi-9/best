import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/engine_interfaces.dart';
import '../../core/sync/backup_file_store.dart';
import '../../core/sync/webdav_sync.dart';

/// Real Zero-Cloud Sync & Encrypted Backup screen:
/// - Real AES-256-GCM `.bestbak` export/import via `BackupFileStore` + `SyncCipher`
///   (automatic pre-import safety snapshot, API keys strictly excluded)
/// - Real WebDAV Sync with conditional writes (`If-Match` / `If-None-Match` -> HTTP 412 safe merge)
class SyncP2pScreen extends ConsumerStatefulWidget {
  const SyncP2pScreen({super.key});

  @override
  ConsumerState<SyncP2pScreen> createState() => _SyncP2pScreenState();
}

class _SyncP2pScreenState extends ConsumerState<SyncP2pScreen> {
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _webDavPassCtrl = TextEditingController();
  String? _statusMessage;
  String? _lastEtag;
  bool _busy = false;

  @override
  void dispose() {
    _passCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _webDavPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _exportLocal() async {
    setState(() => _busy = true);
    try {
      final File f = await BackupFileStore.exportEncrypted(
        repository: ref.read(libraryRepositoryProvider),
        passphrase: _passCtrl.text,
      );
      if (!mounted) return;
      setState(() => _statusMessage = 'Saved encrypted backup:\n${f.path}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importLocal() async {
    setState(() => _busy = true);
    try {
      final File? safety = await BackupFileStore.pickAndImportEncrypted(
        repository: ref.read(libraryRepositoryProvider),
        passphrase: _passCtrl.text,
      );
      if (safety == null) return;
      ref.read(libraryVersionProvider.notifier).state++;
      ref.read(historyVersionProvider.notifier).state++;
      if (!mounted) return;
      setState(
        () => _statusMessage =
            'Restore complete. Safety snapshot saved:\n${safety.path}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  WebDavSync? _buildWebDav() => WebDavSync.fromSettings(
    url: _urlCtrl.text,
    username: _userCtrl.text,
    password: _webDavPassCtrl.text,
    client: ref.read(httpClientProvider),
  );

  Future<void> _pushWebDav() async {
    final WebDavSync? client = _buildWebDav();
    if (client == null) {
      setState(
        () => _statusMessage = 'Enter a valid HTTPS WebDAV URL (HTTP allowed only for localhost/127.0.0.1).',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final LibraryRepository repo = ref.read(libraryRepositoryProvider);
      final Map<String, Object?> snapshot = await repo.exportSnapshotJson();
      final WebDavPushResult res = await client.push(
        plaintextJson: jsonEncode(snapshot),
        passphrase: _passCtrl.text,
        ifMatchEtag: _lastEtag,
        createOnlyIfMissing: _lastEtag == null,
      );
      _lastEtag = res.etag;
      if (!mounted) return;
      setState(() => _statusMessage = 'WebDAV push complete.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pullWebDav() async {
    final WebDavSync? client = _buildWebDav();
    if (client == null) {
      setState(
        () => _statusMessage = 'Enter a valid HTTPS WebDAV URL (HTTP allowed only for localhost/127.0.0.1).',
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final WebDavPullResult? res = await client.pull(
        passphrase: _passCtrl.text,
      );
      if (res == null) {
        if (!mounted) return;
        setState(() => _statusMessage = 'No remote backup file found yet.');
        return;
      }
      _lastEtag = res.etag;
      final Map<String, Object?> decoded = Map<String, Object?>.from(
        jsonDecode(res.plaintextJson) as Map<dynamic, dynamic>,
      );
      await ref.read(libraryRepositoryProvider).importSnapshotJson(decoded);
      ref.read(libraryVersionProvider.notifier).state++;
      ref.read(historyVersionProvider.notifier).state++;
      if (!mounted) return;
      setState(() => _statusMessage = 'WebDAV pull & import complete.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.isArabic ? 'المزامنة والنسخ الاحتياطي' : 'Sync & Backup',
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (_statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_statusMessage!),
                ),
              ),
            ),
          TextField(
            controller: _passCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: l10n.isArabic
                  ? 'كلمة مرور التشفير (AES-256-GCM)'
                  : 'Encryption Passphrase (AES-256-GCM)',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.isArabic
                        ? 'نسخ احتياطي محلي مشفّر (.bestbak)'
                        : 'Local Encrypted Backup (.bestbak)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.isArabic
                        ? 'مفاتيح API مستثناة دائمًا، ويتم حفظ لقطة أمان قبل أي استعادة.'
                        : 'API keys excluded. Safety snapshot saved before any restore.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      FilledButton.icon(
                        onPressed: _busy ? null : _exportLocal,
                        icon: const Icon(Icons.archive_outlined),
                        label: Text(
                          l10n.isArabic ? 'تصدير .bestbak' : 'Export .bestbak',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _importLocal,
                        icon: const Icon(Icons.restore_page_outlined),
                        label: Text(
                          l10n.isArabic
                              ? 'استيراد واستعادة'
                              : 'Import & Restore',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.isArabic
                        ? 'مزامنة WebDAV الشرطية (If-Match / 412)'
                        : 'WebDAV Conditional Sync (If-Match / 412)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'WebDAV Folder URL (HTTPS)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _userCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _webDavPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: <Widget>[
                      FilledButton.icon(
                        onPressed: _busy ? null : _pushWebDav,
                        icon: const Icon(Icons.cloud_upload_outlined),
                        label: Text(l10n.isArabic ? 'رفع آمن' : 'Push'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pullWebDav,
                        icon: const Icon(Icons.cloud_download_outlined),
                        label: Text(l10n.isArabic ? 'سحب ودمج' : 'Pull'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
