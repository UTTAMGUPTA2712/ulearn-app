import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../../core/secure/secrets.dart';
import '../common/theme.dart';
import '../common/tide.dart';

/// Hides the app behind fingerprint, face or the phone's PIN when enabled.
class AppLock extends StatefulWidget {
  const AppLock({super.key, required this.child});

  final Widget child;

  static final _auth = LocalAuthentication();

  static Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock LearnKnock',
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      return false;
    }
  }

  static Future<bool> isSupported() => _auth.isDeviceSupported();

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  /// Short trips to another app (picking a file, a permission) don't re-lock.
  static const _grace = Duration(seconds: 30);

  bool _locked = true;
  bool _asking = false;
  String? _error;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _unlock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_asking) return;
    if (state == AppLifecycleState.paused) {
      _hiddenAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final hidden = _hiddenAt;
      _hiddenAt = null;
      if (hidden != null && DateTime.now().difference(hidden) > _grace) _relock();
    }
  }

  Future<void> _relock() async {
    if (_locked || !await Secrets.flag(Secrets.appLock)) return;
    if (!mounted) return;
    setState(() => _locked = true);
    await _unlock();
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    var ok = false;
    String? error;
    try {
      final on = await Secrets.flag(Secrets.appLock).timeout(const Duration(seconds: 10));
      ok = !on || await AppLock.authenticate();
    } catch (e) {
      // Stay locked: without the setting we can't tell if the lock is on.
      error = '$e';
    } finally {
      _asking = false;
    }
    if (!mounted) return;
    setState(() {
      _locked = !ok;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The app stays mounted underneath so nothing in progress is lost.
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: _locked,
          child: IgnorePointer(ignoring: _locked, child: widget.child),
        ),
        if (_locked)
          Positioned.fill(
            child: ImmersiveScaffold(
              world: Palette.worlds.first,
              level: 0.4,
              builder: (_) => Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_error != null) ...[
                        Text(
                          'LearnKnock can\'t read this phone\'s secure storage.\n\n'
                          'Try again, or restart the phone. If it keeps happening, the saved key is damaged: '
                          'clear the app\'s storage in Android Settings → Apps → LearnKnock → Storage, set it up '
                          'again and restore a backup. Clearing erases everything in the app.\n\n$_error',
                          textAlign: TextAlign.center,
                          maxLines: 20,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 16),
                      ],
                      FilledButton.icon(
                        onPressed: _unlock,
                        icon: const Icon(Icons.lock_open),
                        label: Text(_error == null ? 'Unlock' : 'Try again'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
