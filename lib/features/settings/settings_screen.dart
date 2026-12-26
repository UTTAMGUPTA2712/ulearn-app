import 'package:drift/drift.dart' show ComparableExpr;
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/notifications/notifier.dart';
import '../../core/secure/secrets.dart';
import '../setup/setup_screen.dart';
import 'private_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.ctx, required this.onReset});

  final AppContext ctx;
  final VoidCallback onReset;

  Future<(int, int, int, int)> _usageToday() async {
    final start = DateTime.now().copyWith(hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0);
    final rows = await (ctx.db.select(ctx.db.llmUsage)
          ..where((t) => t.createdAt.isBiggerOrEqualValue(start)))
        .get();
    var prompt = 0, cached = 0, output = 0;
    for (final UsageRecord r in rows) {
      prompt += r.promptTokens;
      cached += r.cachedTokens;
      output += r.outputTokens;
    }
    return (rows.length, prompt, cached, output);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          _ModelTile(
            ctx: ctx,
            icon: Icons.chat_outlined,
            title: 'Chat model',
            get: (s) => s.chatModel,
            set: (s, m) => s.chatModel = m,
          ),
          _ModelTile(
            ctx: ctx,
            icon: Icons.bolt_outlined,
            title: 'Fast model',
            get: (s) => s.fastModel,
            set: (s, m) => s.fastModel = m,
          ),
          FutureBuilder<(int, int, int, int)>(
            future: _usageToday(),
            builder: (_, snap) {
              final u = snap.data;
              return ListTile(
                leading: const Icon(Icons.data_usage),
                title: const Text('Usage today'),
                subtitle: Text(u == null
                    ? '…'
                    : '${u.$1} calls · ${u.$2} input tokens (${u.$3} from cache) · ${u.$4} output tokens'),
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
            subtitle: Text('Android Settings → Apps → LearnKnock → Battery → Unrestricted. '
                'Xiaomi/OnePlus/Samsung etc. need extra steps: see dontkillmyapp.com'),
          ),
          const Divider(),
          PrivateSettings(ctx: ctx),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.key_off_outlined),
            title: Text(ctx.gemini.apiKey.isEmpty ? 'Add a Gemini API key' : 'Change API key'),
            subtitle: Text(ctx.gemini.apiKey.isEmpty
                ? 'Turns on AI cards, chat and lessons'
                : 'The old key is kept until you save a new one'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (page) => SetupScreen(
                current: ctx.settings,
                onDone: () {
                  Navigator.of(page).pop();
                  onReset();
                },
              ),
            )),
          ),
        ],
      ),
    );
  }
}

/// Shows the model in use; tap to pick another one your key offers.
class _ModelTile extends StatefulWidget {
  const _ModelTile({
    required this.ctx,
    required this.icon,
    required this.title,
    required this.get,
    required this.set,
  });

  final AppContext ctx;
  final IconData icon;
  final String title;
  final String Function(ModelSettings) get;
  final void Function(ModelSettings, String) set;

  @override
  State<_ModelTile> createState() => _ModelTileState();
}

class _ModelTileState extends State<_ModelTile> {
  bool _busy = false;

  Future<void> _change() async {
    final settings = widget.ctx.settings;
    final before = widget.get(settings);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final models = await widget.ctx.gemini.listTextModels();
      if (!mounted) return;
      setState(() => _busy = false);
      final picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            children: [
              for (final m in models)
                ListTile(
                  title: Text(m),
                  trailing: m == before ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(sheet, m),
                ),
            ],
          ),
        ),
      );
      if (picked == null || picked == before) return;
      widget.set(settings, picked);
      await Secrets.saveModels(settings);
    } catch (e) {
      widget.set(settings, before);
      messenger.showSnackBar(SnackBar(content: Text('Model not changed. $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(widget.icon),
        title: Text(widget.title),
        subtitle: Text(widget.get(widget.ctx.settings)),
        trailing: _busy
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.chevron_right),
        onTap: _busy ? null : _change,
      );
}
