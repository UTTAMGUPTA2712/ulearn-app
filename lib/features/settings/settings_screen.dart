import 'package:drift/drift.dart' show ComparableExpr;
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/notifications/notifier.dart';
import '../../core/secure/secrets.dart';
import 'private_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.ctx, required this.onReset});

  final AppContext ctx;
  final VoidCallback onReset;

  Future<(int, int, int)> _usageToday() async {
    final start = DateTime.now().copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
    final rows = await (ctx.db.select(ctx.db.llmUsage)
          ..where((t) => t.createdAt.isBiggerOrEqualValue(start)))
        .get();
    var prompt = 0, output = 0;
    for (final UsageRecord r in rows) {
      prompt += r.promptTokens;
      output += r.outputTokens;
    }
    return (rows.length, prompt, output);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.chat_outlined),
            title: const Text('Chat model'),
            subtitle: Text(ctx.settings.chatModel),
          ),
          ListTile(
            leading: const Icon(Icons.bolt_outlined),
            title: const Text('Fast model'),
            subtitle: Text(ctx.settings.fastModel),
          ),
          FutureBuilder<(int, int, int)>(
            future: _usageToday(),
            builder: (_, snap) {
              final u = snap.data;
              return ListTile(
                leading: const Icon(Icons.data_usage),
                title: const Text('Usage today'),
                subtitle: Text(u == null
                    ? '…'
                    : '${u.$1} calls · ${u.$2} input tokens · ${u.$3} output tokens'),
              );
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Notification & exact-alarm permissions'),
            onTap: Notifier.requestPermissions,
          ),
          ListTile(
            leading: const Icon(Icons.alarm_on),
            title: const Text('Re-arm scheduler'),
            onTap: () async {
              await ctx.scheduler.armNext();
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Scheduler re-armed')));
              }
            },
          ),
          const ListTile(
            leading: Icon(Icons.battery_alert_outlined),
            title: Text('Allow background running'),
            subtitle: Text('Android Settings → Apps → Ulearn → Battery → Unrestricted. '
                'Xiaomi/OnePlus/Samsung etc. need extra steps: see dontkillmyapp.com'),
          ),
          const Divider(),
          PrivateSettings(ctx: ctx),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.key_off_outlined),
            title: const Text('Change API key / models'),
            subtitle: const Text('Your memory and schedules are kept'),
            onTap: () async {
              await Secrets.clearApiKey();
              onReset();
            },
          ),
        ],
      ),
    );
  }
}
