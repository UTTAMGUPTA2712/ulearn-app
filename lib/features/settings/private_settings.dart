import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/backup/auto_backup.dart';
import '../../core/backup/backup_service.dart';
import '../../core/db/database.dart';
import '../../core/google/google_auth.dart';
import '../../core/secure/secrets.dart';
import '../lock/app_lock.dart';

/// Google account, Drive backup and app lock.
class PrivateSettings extends StatefulWidget {
  const PrivateSettings({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<PrivateSettings> createState() => _PrivateSettingsState();
}

class _PrivateSettingsState extends State<PrivateSettings> {
  bool _google = false;
  bool _lock = false;
  bool _busy = false;
  Job? _backupJob;

  AppDatabase get _db => widget.ctx.db;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final google = await GoogleAuth.isConnected();
    final lock = await Secrets.flag(Secrets.appLock);
    final jobs = await (_db.select(_db.jobs)..where((t) => t.kind.equals('backup'))).get();
    if (!mounted) return;
    setState(() {
      _google = google;
      _lock = lock;
      _backupJob = jobs.firstOrNull;
    });
  }

  /// Runs [action], then shows its message (or the error) and refreshes.
  Future<void> _do(Future<String?> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String? message;
    try {
      message = await action();
    } catch (e) {
      message = '$e';
    }
    if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  Future<String?> _askPassphrase({required bool create}) => showDialog<String>(
        context: context,
        builder: (_) => _PassphraseDialog(create: create),
      );

  Future<String?> _backupNow() async {
    if (await Secrets.read(Secrets.backupPassphrase) == null) {
      final phrase = await _askPassphrase(create: true);
      if (phrase == null) return null;
      await Secrets.write(Secrets.backupPassphrase, phrase);
    }
    return 'Drive: ${await DriveBackup(widget.ctx).run()}';
  }

  Future<String?> _toggleAuto(bool on) async {
    final job = _backupJob;
    if (!on) {
      if (job != null) await widget.ctx.scheduler.deleteJob(job.id);
      return null;
    }
    final result = await _backupNow(); // also proves that it works
    if (result == null) return null;
    await widget.ctx.scheduler.addJob(JobsCompanion.insert(
      kind: 'backup',
      title: 'Drive backup',
      payload: '',
      atMinuteOfDay: const Value(3 * 60),
    ));
    return '$result. Next one at 03:00.';
  }

  Future<String?> _restore() async {
    final phrase = await _askPassphrase(create: false);
    if (phrase == null) return null;
    await DriveBackup(widget.ctx).restore(phrase);
    return 'Backup restored';
  }

  Future<String?> _toggleLock(bool on) async {
    if (on && !await AppLock.isSupported()) {
      return 'Set a screen lock (PIN, fingerprint or face) on the phone first';
    }
    // Asked both ways: proves it works, and stops others from switching it off.
    if (!await AppLock.authenticate()) return 'Not unlocked, nothing changed';
    await Secrets.setFlag(Secrets.appLock, on);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: const Text('Google account'),
          subtitle: Text(_google
              ? 'Connected: Gmail, Calendar, Tasks, Drive backup, prices'
              : 'Not connected. Needs a one-time setup, see the README'),
          trailing: TextButton(
            onPressed: _busy
                ? null
                : () => _do(() async {
                      if (_google) {
                        await GoogleAuth.disconnect();
                        return 'Disconnected here. To remove access fully: myaccount.google.com/permissions';
                      }
                      await GoogleAuth.connect();
                      return 'Google connected';
                    }),
            child: Text(_google ? 'Disconnect' : 'Connect'),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.cloud_upload_outlined),
          title: const Text('Nightly Drive backup'),
          subtitle: const Text('Encrypted with your passphrase, in a hidden app folder'),
          value: _backupJob != null,
          onChanged: _google && !_busy ? (v) => _do(() => _toggleAuto(v)) : null,
        ),
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('Back up now'),
          enabled: _google && !_busy,
          onTap: () => _do(_backupNow),
        ),
        ListTile(
          leading: const Icon(Icons.settings_backup_restore),
          title: const Text('Restore from Drive'),
          subtitle: const Text('Replaces everything in the app on this phone'),
          enabled: _google && !_busy,
          onTap: () => _do(_restore),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint),
          title: const Text('App lock'),
          subtitle: const Text('Fingerprint, face or phone PIN'),
          value: _lock,
          onChanged: _busy ? null : (v) => _do(() => _toggleLock(v)),
        ),
      ],
    );
  }
}

class _PassphraseDialog extends StatefulWidget {
  const _PassphraseDialog({required this.create});

  final bool create;

  @override
  State<_PassphraseDialog> createState() => _PassphraseDialogState();
}

class _PassphraseDialogState extends State<_PassphraseDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  void _submit() {
    final phrase = _first.text;
    if (phrase.length < BackupService.minPassphrase) {
      setState(() => _error = 'At least ${BackupService.minPassphrase} characters');
    } else if (widget.create && phrase != _second.text) {
      setState(() => _error = 'The two entries are different');
    } else {
      Navigator.pop(context, phrase);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.create ? 'Choose a backup passphrase' : 'Restore backup?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.create
                ? 'You need it to restore on a new phone. Write it down: it can\'t be recovered.'
                : 'Everything in the app on this phone is replaced by the backup. Enter its passphrase.'),
            const SizedBox(height: 12),
            TextField(
              controller: _first,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Passphrase', errorText: _error),
            ),
            if (widget.create)
              TextField(
                controller: _second,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Again'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.create ? 'Save' : 'Replace and restore')),
      ],
    );
  }
}
