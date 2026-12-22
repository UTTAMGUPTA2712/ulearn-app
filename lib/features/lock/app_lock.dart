import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';

import '../../core/secure/secrets.dart';

/// Hides the app behind fingerprint, face or the phone's PIN when enabled.
class AppLock extends StatefulWidget {
  const AppLock({super.key, required this.child});

  final Widget child;

  static final _auth = LocalAuthentication();

  static Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock Ulearn',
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
    final ok = !await Secrets.flag(Secrets.appLock) || await AppLock.authenticate();
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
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
            child: Material(
              child: Center(
                child: FilledButton.icon(
                  onPressed: _unlock,
                  icon: const Icon(Icons.lock_open),
                  label: const Text('Unlock'),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
