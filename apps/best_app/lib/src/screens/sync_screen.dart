import 'dart:async';

import 'package:best_data/best_data.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/generated/app_localizations.dart';
import '../providers.dart';
import '../settings/sync_merge_screen.dart';

enum _ConflictAction { cancel, download, review }

/// One encrypted file on the person's own server.
///
/// The screen is a form, a passphrase, and the sync actions, because that is
/// the whole feature: there is no account to create and no Best server to
/// trust. The passphrase is kept in memory only, so leaving the screen forgets
/// it.
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  late final TextEditingController _url;
  late final TextEditingController _user;
  late final TextEditingController _password;
  final TextEditingController _passphrase = TextEditingController();
  bool _busy = false;
  bool _testing = false;
  bool _conflict = false;
  String? _error;
  String? _status;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(syncSettingsProvider);
    _url = TextEditingController(text: settings.url);
    _user = TextEditingController(text: settings.username);
    _password = TextEditingController(text: settings.password);
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    _passphrase.dispose();
    super.dispose();
  }

  SyncSettings get _settings => SyncSettings(
        url: _url.text,
        username: _user.text,
        password: _password.text,
      );

  void _persist() => ref.read(syncSettingsProvider.notifier).save(_settings);

  Future<void> _upload() async {
    final l10n = AppLocalizations.of(context);
    _conflict = false;
    await _run((controller) async {
      final result = await controller.upload(_passphrase.text);
      return l10n.syncUploaded(
        result.works,
        result.units,
        result.sources,
      );
    });
    if (mounted && _conflict) await _showConflictDialog();
  }

  /// A read-only probe: it never writes, decrypts or touches the passphrase.
  /// It reports whether the server answered and which validator it holds.
  Future<void> _testConnection() async {
    if (_busy || _testing) return;
    final l10n = AppLocalizations.of(context);
    _persist();
    setState(() {
      _testing = true;
      _error = null;
      _status = null;
    });
    String message;
    var failed = false;
    try {
      final settings = _settings;
      final sync = WebDavSync.fromSettings(
        url: settings.url,
        username: settings.username,
        password: settings.password,
        client: ref.read(httpClientProvider),
      );
      if (sync == null) {
        failed = true;
        message = l10n.syncBadUrl;
      } else {
        final snapshot = await sync.fetch();
        if (!snapshot.exists) {
          message = l10n.syncTestReachable;
        } else if (snapshot.etag == null) {
          message = l10n.syncTestNoEtag;
        } else {
          message = l10n.syncTestOk(snapshot.etag!);
        }
      }
    } on TimeoutException {
      failed = true;
      message = l10n.syncTestTimeout;
    } on SyncException catch (error) {
      failed = true;
      message = _syncErrorText(l10n, error, l10n.syncTestFailed);
    } catch (_) {
      failed = true;
      message = l10n.syncTestFailed;
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      if (failed) {
        _error = message;
      } else {
        _status = message;
      }
    });
  }

  String _syncErrorText(
    AppLocalizations l10n,
    SyncException error,
    String fallback,
  ) {
    if (error is SyncConflictException) return l10n.syncConflict;
    final message = error.message;
    if (message.contains('nothing on the server')) return l10n.syncEmptyRemote;
    if (message.contains('https://')) return l10n.syncBadUrl;
    if (message.contains('HTTP 401') || message.contains('HTTP 403')) {
      return l10n.syncAuthFailed;
    }
    return fallback;
  }

  /// A conflict is never resolved silently: the server copy moved on after
  /// this device's last sync, so the person chooses to pull, compare per item
  /// and merge, or leave everything untouched.
  Future<void> _showConflictDialog() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final action = await showDialog<_ConflictAction>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.syncConflictTitle),
        content: Text(l10n.syncConflictBody),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_ConflictAction.cancel),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          OutlinedButton(
            key: const ValueKey('sync-conflict-review'),
            onPressed: () =>
                Navigator.of(context).pop(_ConflictAction.review),
            child: Text(l10n.syncMergeReview),
          ),
          FilledButton(
            key: const ValueKey('sync-conflict-download'),
            onPressed: () =>
                Navigator.of(context).pop(_ConflictAction.download),
            child: Text(l10n.syncDownload),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == _ConflictAction.review) {
      await _reviewMerge();
    } else if (action == _ConflictAction.download) {
      await _download();
    }
  }

  /// Fetches the decrypted server copy without touching local data, then opens
  /// the side-by-side compare screen. Nothing is uploaded until the person
  /// confirms the per-item merge there.
  Future<void> _reviewMerge() async {
    if (_busy || _testing) return;
    final l10n = AppLocalizations.of(context);
    final passphrase = _passphrase.text;
    _persist();
    setState(() {
      _busy = true;
      _conflict = false;
      _error = null;
      _status = null;
    });
    late final BackupDocument remoteDocument;
    late final String? remoteEtag;
    try {
      final remote = await ref
          .read(syncControllerProvider)
          .fetchRemoteDocument(passphrase);
      remoteDocument = remote.document;
      remoteEtag = remote.etag;
    } on SyncException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _syncErrorText(l10n, error, l10n.syncMergeFailed);
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = l10n.syncMergeFailed;
      });
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final applied = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SyncMergeScreen(
          passphrase: passphrase,
          remote: remoteDocument,
          remoteEtag: remoteEtag,
        ),
      ),
    );
    if (applied == true && mounted) {
      setState(() => _status = l10n.syncMergeApplied);
    }
  }

  Future<void> _download() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.syncConfirmTitle),
        content: Text(l10n.syncConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.syncDownload),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run((controller) async {
      final result = await controller.download(_passphrase.text);
      return l10n.syncDownloaded(
        result.works,
        result.units,
        result.sources,
      );
    });
  }

  /// Saves the form, then runs one operation. Every failure is a sentence in
  /// the form, not a snackbar that disappears before it is read.
  Future<void> _run(
    Future<String> Function(SyncController controller) action,
  ) async {
    if (_busy || _testing) return;
    _persist();
    setState(() {
      _busy = true;
      _conflict = false;
      _error = null;
      _status = null;
    });
    try {
      final message = await action(ref.read(syncControllerProvider));
      if (!mounted) return;
      setState(() => _status = message);
    } on SyncConflictException {
      if (!mounted) return;
      setState(() {
        _conflict = true;
        _error = AppLocalizations.of(context).syncConflict;
      });
    } on SyncException catch (error) {
      if (!mounted) return;
      setState(
        () => _error = _syncErrorText(
          AppLocalizations.of(context),
          error,
          AppLocalizations.of(context).syncServerError,
        ),
      );
    } on BackupException catch (_) {
      if (!mounted) return;
      setState(
        () => _error = AppLocalizations.of(context).syncBackupError,
      );
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = AppLocalizations.of(context).syncUnexpectedError,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.syncTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BestRadius.lg),
              border: Border.all(color: theme.colorScheme.outlineVariant),
              color: theme.colorScheme.surfaceContainerLow,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.syncBody,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l10n.syncUrl,
              hintText: l10n.syncUrlHint,
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _user,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.syncUser),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: l10n.syncPassword),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _passphrase,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.syncPassphrase,
              helperText: l10n.syncPassphraseNote,
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy || _testing ? null : _upload,
            icon: const Icon(Icons.cloud_upload_outlined, size: 19),
            label: Text(l10n.syncUpload),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy || _testing ? null : _download,
            icon: const Icon(Icons.cloud_download_outlined, size: 19),
            label: Text(l10n.syncDownload),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy || _testing ? null : _testConnection,
            icon: const Icon(Icons.network_check_rounded, size: 19),
            label: Text(l10n.syncTestConnection),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('sync-review-merge'),
            onPressed: _busy || _testing ? null : _reviewMerge,
            icon: const Icon(Icons.compare_arrows_rounded, size: 19),
            label: Text(l10n.syncMergeReview),
          ),
          if (_busy || _testing) ...[
            const SizedBox(height: 18),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_status != null) ...[
            const SizedBox(height: 18),
            _Note(
              icon: Icons.check_circle_outline_rounded,
              color: BestColors.jade,
              text: _status!,
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 18),
            _Note(
              icon: Icons.error_outline_rounded,
              color: theme.colorScheme.error,
              text: _error!,
            ),
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BestRadius.md),
        color: color.withValues(alpha: 0.10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}