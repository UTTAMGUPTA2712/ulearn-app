import '../app_context.dart';
import '../google/google_auth.dart';
import '../secure/secrets.dart';
import 'backup_service.dart';

/// Encrypted copy of the database in the hidden app folder of the user's Drive.
class DriveBackup {
  DriveBackup(this.ctx);

  final AppContext ctx;

  Future<String> run() async {
    final passphrase = await Secrets.read(Secrets.backupPassphrase);
    if (passphrase == null) throw BackupException('Choose a backup passphrase in Settings first.');
    // Fail before the slow encryption step if Google isn't reachable.
    await GoogleAuth.token();
    final bytes = await BackupService(ctx.db).create(passphrase);
    await ctx.google.uploadBackup(bytes);
    return 'backed up ${(bytes.length / 1024).ceil()} KB';
  }

  Future<void> restore(String passphrase) async {
    final latest = await ctx.google.latestBackup();
    if (latest == null) throw BackupException('There is no LearnKnock backup in this Google account.');
    await BackupService(ctx.db).restore(await ctx.google.downloadBackup(latest.id), passphrase);
    await Secrets.write(Secrets.backupPassphrase, passphrase);
    await ctx.scheduler.skipMissed();
  }
}
