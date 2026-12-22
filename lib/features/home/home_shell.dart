import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/intake/share_intake.dart';
import '../../core/notifications/notifier.dart';
import '../chat/chat_screen.dart';
import '../learn/learn_screen.dart';
import '../learn/review_screen.dart';
import '../memory/memory_screen.dart';
import '../schedules/schedules_screen.dart';
import '../settings/settings_screen.dart';
import '../share/share_sheet.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.ctx, required this.onReset});

  final AppContext ctx;
  final VoidCallback onReset;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _learnTab = 1;
  static const _schedulesTab = 2;

  /// The launch notification is handled once per process, not on every rebuild of the shell.
  static bool _launchHandled = false;

  int _tab = 0;
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    _taps = Notifier.taps.listen(_openPayload);
    WidgetsBinding.instance.addPostFrameCallback((_) => ShareIntake.listen(_openShare));
    if (!_launchHandled) {
      _launchHandled = true;
      Notifier.launchPayload().then((p) {
        if (p != null) _openPayload(p);
      });
    }
  }

  @override
  void dispose() {
    _taps?.cancel();
    ShareIntake.stop();
    super.dispose();
  }

  void _openShare(String text) {
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ShareSheet(ctx: widget.ctx, text: text),
    );
  }

  /// Routes a tapped notification: cards open their review, jobs open Schedules.
  void _openPayload(String payload) {
    if (!mounted) return;
    final id = int.tryParse(payload.split(':').last);
    if (payload.startsWith('card:') && id != null) {
      setState(() => _tab = _learnTab);
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(learning: widget.ctx.learning, focusCardId: id),
      ));
    } else if (payload.startsWith('job:')) {
      setState(() => _tab = _schedulesTab);
    } else if (payload == 'chat') {
      setState(() => _tab = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctx = widget.ctx;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          ChatScreen(ctx: ctx),
          LearnScreen(ctx: ctx),
          SchedulesScreen(ctx: ctx),
          MemoryScreen(ctx: ctx),
          SettingsScreen(ctx: ctx, onReset: widget.onReset),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.school_outlined), label: 'Learn'),
          NavigationDestination(icon: Icon(Icons.schedule), label: 'Schedules'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), label: 'Memory'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
  }
}
