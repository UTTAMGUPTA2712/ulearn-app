import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/intake/share_intake.dart';
import '../../core/notifications/notifier.dart';
import '../chat/chat_screen.dart';
import '../learn/review_screen.dart';
import '../me/me_screen.dart';
import '../schedules/schedules_screen.dart';
import '../share/share_sheet.dart';
import '../today/today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.ctx, required this.onReset});

  final AppContext ctx;
  final VoidCallback onReset;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _todayTab = 0;
  static const _askTab = 1;
  static const _meTab = 2;

  /// The launch notification is handled once per process, not on every rebuild of the shell.
  static bool _launchHandled = false;

  int _tab = _todayTab;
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
      setState(() => _tab = _todayTab);
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(learning: widget.ctx.learning, focusCardId: id),
      ));
    } else if (payload.startsWith('job:')) {
      setState(() => _tab = _meTab);
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SchedulesScreen(ctx: widget.ctx)));
    } else if (payload == 'chat') {
      setState(() => _tab = _askTab);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctx = widget.ctx;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          TodayScreen(ctx: ctx),
          ChatScreen(ctx: ctx),
          MeScreen(ctx: ctx, onReset: widget.onReset),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today_outlined), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Ask'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'Me'),
        ],
      ),
    );
  }
}
