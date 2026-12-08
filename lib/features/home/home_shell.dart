import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../chat/chat_screen.dart';
import '../memory/memory_screen.dart';
import '../schedules/schedules_screen.dart';
import '../settings/settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.ctx, required this.onReset});

  final AppContext ctx;
  final VoidCallback onReset;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final ctx = widget.ctx;
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          ChatScreen(ctx: ctx),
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
          NavigationDestination(icon: Icon(Icons.schedule), label: 'Schedules'),
          NavigationDestination(icon: Icon(Icons.psychology_outlined), label: 'Memory'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
  }
}
