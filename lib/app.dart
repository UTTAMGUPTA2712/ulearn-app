import 'package:flutter/material.dart';

import 'core/app_context.dart';
import 'core/db/database.dart';
import 'features/home/home_shell.dart';
import 'features/setup/setup_screen.dart';

class UlearnApp extends StatelessWidget {
  const UlearnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ulearn',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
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

  Future<AppContext?> _load() async {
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
        final ctx = snap.data;
        if (ctx == null) return SetupScreen(onDone: _reload);
        return HomeShell(ctx: ctx, onReset: _reload);
      },
    );
  }
}
