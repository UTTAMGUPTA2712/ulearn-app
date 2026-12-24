import 'dart:async';

import 'package:flutter/material.dart';

import 'core/app_context.dart';
import 'core/db/database.dart';
import 'features/common/brand.dart';
import 'features/common/theme.dart';
import 'features/home/home_shell.dart';
import 'features/lock/app_lock.dart';
import 'features/setup/setup_screen.dart';

class LearnKnockApp extends StatelessWidget {
  const LearnKnockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Brand.name,
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      // Above the navigator, so the lock also covers open pages and dialogs.
      builder: (_, child) => AppLock(child: child!),
      home: const RootGate(),
    );
  }
}

/// Shows setup until an API key exists, then the main app.
class RootGate extends StatefulWidget {
  const RootGate({super.key});

  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> {
  late Future<AppContext?> _ctx;

  @override
  void initState() {
    super.initState();
    _ctx = _load();
  }

  /// Shows an error instead of loading for ever.
  Future<AppContext?> _load() => _open().timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw TimeoutException('Opening took too long. Close the app fully and open it again.'),
      );

  Future<AppContext?> _open() async {
    final ctx = await AppContext.create(AppDatabase.instance);
    // Re-arm on every launch in case the alarm was lost (force-stop, update).
    await ctx?.scheduler.armNext();
    return ctx;
  }

  void _reload() => setState(() => _ctx = _load());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppContext?>(
      future: _ctx,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('LearnKnock could not open its data.\n\n${snap.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _reload, child: const Text('Try again')),
                ]),
              ),
            ),
          );
        }
        final ctx = snap.data;
        if (ctx == null) return SetupScreen(onDone: _reload);
        return HomeShell(ctx: ctx, onReset: _reload);
      },
    );
  }
}
