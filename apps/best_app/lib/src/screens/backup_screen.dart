import 'dart:io';

import 'package:best_data/best_data.dart';
import 'package:best_ui/best_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../backup/encrypted_backup.dart';
import '../backup/selective_restore.dart';
import '../l10n/generated/app_localizations.dart';
import '../labels.dart';
import '../providers.dart';
import '../settings/diagnostics_screen.dart';

/// One document, no account, no server.
///
/// The screen is deliberately boring: copy or save on the way out, paste on the
/// way in, and a confirmation that says exactly what a restore does. A backup
/// that needs a manual is a backup nobody takes.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  final TextEditingController _input = TextEditingController();
  final TextEditingController _passphrase = TextEditingController();
  final TextEditingController _passphraseConfirm = TextEditingController();
  bool _encrypt = false;
  bool _busy = false;
  String? _error;
  String? _passError;

  @override
  void dispose() {
    _input.dispose();
    _passphrase.dispose();
    _passphraseConfirm.dispose();
    super.dispose();
  }

  /// Produces the plaintext or password-encrypted document the export actions
  /// publish. Returns null after showing a validation error.
  Future<String?> _exportText() async {
    final l10n = AppLocalizations.of(context);
    final backup = await ref.read(backupControllerProvider).export();
    if (!_encrypt) return backup.text;
    final passphrase = _passphrase.text;
    if (passphrase.length < 8) {
      setState(() => _passError = l10n.backupPassphraseShort);
      return null;
    }
    if (passphrase != _passphraseConfirm.text) {
      setState(() => _passError = l10n.backupPassphraseMismatch);
      return null;
    }
    if (_passError != null) setState(() => _passError = null);
    return EncryptedBackup.seal(plaintext: backup.text, passphrase: passphrase);
  }

  Future<File> _writeText(String text) async {
    final directory = ref.read(downloadRootProvider);
    return ref.read(backupFileStoreProvider).write(text, directory);
  }

  Future<void> _copy() async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context);
    try {
      final text = await _exportText();
      if (text == null) return;
      await Clipboard.setData(ClipboardData(text: text));
      _toast(_encrypt ? l10n.backupEncryptedReady : l10n.backupCopied);
    } catch (error) {
      _toast(_encrypt ? l10n.backupEncryptFailed : '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context);
    try {
      final text = await _exportText();
      if (text == null) return;
      final file = await _writeText(text);
      _toast(
        '${l10n.backupSaved(p.basename(file.path))}\n${l10n.backupLocalNote}',
      );
    } catch (error) {
      _toast(_encrypt ? l10n.backupEncryptFailed : '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_busy) return;
    final title = AppLocalizations.of(context).backupTitle;
    final l10n = AppLocalizations.of(context);
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    setState(() => _busy = true);
    try {
      final text = await _exportText();
      if (text == null) return;
      final file = await _writeText(text);
      if (!mounted) return;
      await ref
          .read(backupFileSharerProvider)
          .share(file.path, title: title, origin: origin);
      if (_encrypt) _toast(l10n.backupEncryptedReady);
    } catch (error) {
      _toast(_encrypt ? l10n.backupEncryptFailed : '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAutoBackupNow() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final file = await ref.read(autoBackupProvider.notifier).runNow();
      _toast(
        file == null ? l10n.backupScheduleFailed : l10n.backupScheduleDone,
      );
    } catch (_) {
      _toast(l10n.backupScheduleFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askPassphrase() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          void submit() {
            final value = controller.text;
            if (value.isEmpty) {
              setDialogState(() => error = l10n.backupPassphraseRequired);
              return;
            }
            Navigator.of(dialogContext).pop(value);
          }

          return AlertDialog(
            title: Text(l10n.backupRestoreEncryptedTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.backupRestoreEncryptedBody),
                const SizedBox(height: BestSpace.md),
                TextField(
                  key: const ValueKey('backup-restore-passphrase'),
                  controller: controller,
                  autofocus: true,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    labelText: l10n.backupPassphraseLabel,
                    errorText: error,
                    errorMaxLines: 2,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                key: const ValueKey('backup-unlock'),
                onPressed: submit,
                child: Text(l10n.backupEnterPassphrase),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _restore() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    var raw = _input.text.trim();
    if (raw.isEmpty) return;

    if (EncryptedBackup.isEncrypted(raw)) {
      final passphrase = await _askPassphrase();
      if (passphrase == null || !mounted) return;
      try {
        raw = await EncryptedBackup.open(envelope: raw, passphrase: passphrase);
      } on SyncException {
        setState(() => _error = l10n.backupEncryptedWrongPass);
        return;
      } catch (_) {
        setState(() => _error = l10n.backupEncryptedUnsupported);
        return;
      }
    }

    final BackupDocument document;
    try {
      document = LibraryBackup.decodeDocument(raw);
    } on BackupException catch (error) {
      setState(() => _error = '${error.message} ${l10n.backupFailed}');
      return;
    }
    setState(() => _error = null);
    final hasSettings = appSettingsFromBackup(raw) != null;
    if (document.isEmpty && !hasSettings) {
      _toast(l10n.backupEmpty);
      return;
    }

    if (!mounted) return;
    final selection = await showDialog<BackupRestoreSelection>(
      context: context,
      builder: (_) =>
          _RestoreOptionsDialog(document: document, hasSettings: hasSettings),
    );
    if (selection == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final report = await ref
          .read(backupControllerProvider)
          .restore(raw, selection: selection);
      _toast(
        '${l10n.backupRestored(report.media, report.units, report.progress)}'
        '${selection.reader && !document.reader.isEmpty ? '\n${l10n.backupReaderRestored}' : ''}'
        '${selection.settings && hasSettings ? '\n${l10n.backupRestoredSettings}' : ''}',
      );
      if (mounted) _input.clear();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final lastBackup = ref.watch(autoBackupProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.backupTitle)),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.backupBody,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                ),
                const SizedBox(height: BestSpace.sm),
                Text(
                  l10n.backupReaderNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: BestSpace.sm),
                Text(
                  l10n.backupPrivacyNote,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 15,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.backupDownloadsNote,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Builder(
            builder: (buttonContext) => FilledButton.icon(
              onPressed: _busy ? null : () => _share(buttonContext),
              icon: const Icon(Icons.ios_share_rounded, size: 19),
              label: Text(l10n.backupExport),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _copy,
            icon: const Icon(Icons.copy_all_outlined, size: 19),
            label: Text(l10n.backupCopy),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.save_alt_outlined, size: 19),
            label: Text(l10n.backupLocalCopy),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const ValueKey('backup-encrypt-toggle'),
            value: _encrypt,
            onChanged: _busy
                ? null
                : (bool value) => setState(() {
                    _encrypt = value;
                    _passError = null;
                  }),
            secondary: const Icon(Icons.enhanced_encryption_outlined, size: 19),
            title: Text(
              l10n.backupEncryptedTitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              l10n.backupEncryptedBody,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            contentPadding: EdgeInsets.zero,
          ),
          if (_encrypt) ...[
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('backup-passphrase'),
              controller: _passphrase,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.backupPassphraseLabel,
                errorText: _passError,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('backup-passphrase-confirm'),
              controller: _passphraseConfirm,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: l10n.backupPassphraseConfirm,
              ),
            ),
          ],
          const SizedBox(height: 26),
          Text(
            l10n.backupRestoreSection,
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 0,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: theme.colorScheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BestRadius.lg),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: ExpansionTile(
              initiallyExpanded: _error != null || _input.text.isNotEmpty,
              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              leading: const Icon(Icons.restore_page_outlined, size: 20),
              title: Text(
                l10n.backupRestore,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              children: [
                TextField(
                  controller: _input,
                  minLines: 4,
                  maxLines: 8,
                  keyboardType: TextInputType.multiline,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: BestFontFamily.mono,
                    height: 1.4,
                  ),
                  decoration: InputDecoration(
                    hintText: l10n.backupPaste,
                    errorText: _error,
                    errorMaxLines: 4,
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _restore,
                    icon: const Icon(Icons.settings_backup_restore, size: 19),
                    label: Text(l10n.backupRestore),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 26),
          Text(
            l10n.backupScheduleTitle.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: BestType.tracking(context, 1.4),
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Material(
            color: theme.colorScheme.surfaceContainerLow,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BestRadius.lg),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile.adaptive(
                    key: const ValueKey('backup-auto-toggle'),
                    value: settings.autoBackupEnabled,
                    onChanged: _busy
                        ? null
                        : ref
                              .read(settingsProvider.notifier)
                              .setAutoBackupEnabled,
                    secondary: const Icon(
                      Icons.schedule_send_outlined,
                      size: 19,
                    ),
                    title: Text(
                      l10n.backupScheduleTitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      l10n.backupScheduleBody,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (settings.autoBackupEnabled) ...[
                    const SizedBox(height: 4),
                    Text(
                      l10n.backupScheduleFrequency,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          key: const ValueKey('backup-schedule-daily'),
                          label: Text(l10n.backupScheduleDaily),
                          selected: settings.autoBackupDays < 7,
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          onSelected: (_) => ref
                              .read(settingsProvider.notifier)
                              .setAutoBackupDays(1),
                        ),
                        ChoiceChip(
                          key: const ValueKey('backup-schedule-weekly'),
                          label: Text(l10n.backupScheduleWeekly),
                          selected: settings.autoBackupDays >= 7,
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          onSelected: (_) => ref
                              .read(settingsProvider.notifier)
                              .setAutoBackupDays(7),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      l10n.backupScheduleKeep,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final count in const [2, 3, 5, 10])
                          ChoiceChip(
                            key: ValueKey('backup-schedule-keep-$count'),
                            label: Text('$count'),
                            selected: settings.autoBackupKeep == count,
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            onSelected: (_) => ref
                                .read(settingsProvider.notifier)
                                .setAutoBackupKeep(count),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const ValueKey('backup-run-now'),
                      onPressed: _busy ? null : _runAutoBackupNow,
                      icon: const Icon(Icons.backup_outlined, size: 18),
                      label: Text(l10n.backupScheduleRunNow),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    lastBackup == null
                        ? l10n.backupScheduleNever
                        : '${l10n.backupScheduleLast}: ${shortDate(lastBackup.millisecondsSinceEpoch)}',
                    key: const ValueKey('backup-schedule-last'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.backupScheduleNote,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            key: const ValueKey('backup-diagnostics'),
            onPressed: _busy
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsDiagnosticsScreen(),
                    ),
                  ),
            icon: const Icon(Icons.bug_report_outlined, size: 19),
            label: Text(l10n.diagnosticsOpen),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }
}

class _RestoreOptionsDialog extends StatefulWidget {
  const _RestoreOptionsDialog({
    required this.document,
    required this.hasSettings,
  });

  final BackupDocument document;
  final bool hasSettings;

  @override
  State<_RestoreOptionsDialog> createState() => _RestoreOptionsDialogState();
}

class _RestoreOptionsDialogState extends State<_RestoreOptionsDialog> {
  BackupRestoreSelection _selection = const BackupRestoreSelection();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final document = widget.document;
    final selection = _selection;
    return AlertDialog(
      title: Text(l10n.backupRestoreTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.backupPreview(
                document.snapshot.media.length,
                document.snapshot.units.length,
                document.snapshot.progress.length,
              ),
            ),
            const SizedBox(height: BestSpace.md),
            Text(l10n.backupRestoreBody),
            if (!document.reader.isEmpty) ...[
              const SizedBox(height: BestSpace.md),
              Text(l10n.backupReaderNote),
            ],
            if (document.categories.isNotEmpty) ...[
              const SizedBox(height: BestSpace.md),
              Text(l10n.backupCategoriesNote),
            ],
            const SizedBox(height: BestSpace.lg),
            Text(
              l10n.backupRestoreOptions,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            _RestoreCheck(
              key: const ValueKey('restore-library'),
              label: l10n.backupRestoreLibrary,
              value: selection.library,
              onChanged: (value) => setState(
                () => _selection = selection.copyWith(library: value),
              ),
            ),
            _RestoreCheck(
              key: const ValueKey('restore-progress'),
              label: l10n.backupRestoreProgress,
              value: selection.progress,
              onChanged: (value) => setState(
                () => _selection = selection.copyWith(progress: value),
              ),
            ),
            _RestoreCheck(
              key: const ValueKey('restore-reader'),
              label: l10n.backupRestoreReader,
              value: selection.reader,
              onChanged: (value) => setState(
                () => _selection = selection.copyWith(reader: value),
              ),
            ),
            _RestoreCheck(
              key: const ValueKey('restore-categories'),
              label: l10n.backupRestoreCategories,
              value: selection.categories,
              onChanged: (value) => setState(
                () => _selection = selection.copyWith(categories: value),
              ),
            ),
            _RestoreCheck(
              key: const ValueKey('restore-sources'),
              label: l10n.backupRestoreSources,
              value: selection.sources,
              onChanged: (value) => setState(
                () => _selection = selection.copyWith(sources: value),
              ),
            ),
            _RestoreCheck(
              key: const ValueKey('restore-settings'),
              label: l10n.backupRestoreSettings,
              value: widget.hasSettings && selection.settings,
              onChanged: widget.hasSettings
                  ? (value) => setState(
                      () => _selection = selection.copyWith(settings: value),
                    )
                  : null,
            ),
            if (_selection.isEmpty) ...[
              const SizedBox(height: 6),
              Text(
                l10n.backupRestoreNone,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('backup-restore-confirm'),
          onPressed: _selection.isEmpty
              ? null
              : () => Navigator.of(context).pop(_selection),
          child: Text(l10n.backupRestoreSelected),
        ),
      ],
    );
  }
}

class _RestoreCheck extends StatelessWidget {
  const _RestoreCheck({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CheckboxListTile(
      value: value,
      onChanged: onChanged == null
          ? null
          : (bool? next) => onChanged!(next ?? false),
      title: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
    );
  }
}
