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
  StreamSubscription<ShownNotice>? _notices;
  Timer? _ticker;
  AppLifecycleListener? _lifecycle;
  bool _ticking = false;

  @override
  void initState() {
    super.initState();
    _taps = Notifier.taps.listen(_openPayload);
    _notices = Notifier.shown.listen(_showNotice);
    // While the app is open, don't wait for Android's alarm: check for due
    // schedules ourselves. This is also what pops them up inside the app.
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) => _tick());
    _lifecycle = AppLifecycleListener(onResume: _tick);
    _tick();
    Notifier.allowed().then((ok) {
      if (!ok) Notifier.requestPermissions().catchError((Object e) => debugPrint('permissions: $e'));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => ShareIntake.listen(_openShare));
    if (!_launchHandled) {
      _launchHandled = true;
      Notifier.launchPayload().then((p) {
        if (p != null) _openPayload(p);
      });
    }
  }

  Future<void> _tick() async {
    if (_ticking) return;
    _ticking = true;
    try {
      final ran = await widget.ctx.scheduler.runDue(widget.ctx);
      if (ran > 0) await widget.ctx.scheduler.armNext();
    } catch (e) {
      debugPrint('foreground run failed: $e');
    } finally {
      _ticking = false;
    }
  }

  /// A knock that arrived while the app is open, shown on screen as well.
  void _showNotice(ShownNotice n) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearMaterialBanners()
      ..showMaterialBanner(MaterialBanner(
        leading: const Icon(Icons.notifications_active_outlined),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(n.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(n.body, maxLines: 3, overflow: TextOverflow.ellipsis),
          ],
        ),
        actions: [
          if (n.payload != null)
            TextButton(
              onPressed: () {
                messenger.hideCurrentMaterialBanner();
                _openPayload(n.payload!);
              },
              child: const Text('Open'),
            ),
          TextButton(onPressed: messenger.hideCurrentMaterialBanner, child: const Text('Dismiss')),
        ],
      ));
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _notices?.cancel();
    _lifecycle?.dispose();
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
