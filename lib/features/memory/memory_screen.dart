import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/memory/memory_service.dart';
import '../../core/suggestions.dart';
import '../common/pick_field.dart';

/// Everything the assistant knows about you: view, add, delete.
class MemoryScreen extends StatelessWidget {
  const MemoryScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('What I know about you')),
      floatingActionButton: FloatingActionButton(
        heroTag: null,
        tooltip: 'Add a fact',
        onPressed: () => _add(context),
        child: const Icon(Icons.add),
      ),
      body: StreamBuilder<List<Memory>>(
        stream: ctx.memory.watchActive(),
        builder: (context, snap) {
          final mems = snap.data ?? const <Memory>[];
          if (mems.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Nothing yet. Chat with me and I\'ll learn as we go.',
                    textAlign: TextAlign.center),
              ),
            );
          }
          final theme = Theme.of(context);
          final categories = {...MemoryService.categories, for (final m in mems) m.category};
          return ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              for (final c in categories)
                if (mems.where((m) => m.category == c).toList() case final facts when facts.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: Text('${c[0].toUpperCase()}${c.substring(1)}', style: theme.textTheme.titleLarge),
                  ),
                  for (final m in facts)
                    ListTile(
                      contentPadding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
                      title: Text(m.content, style: theme.textTheme.bodyLarge),
                      trailing: IconButton(
                        tooltip: 'Forget',
                        icon: Icon(Icons.delete_outline, color: theme.colorScheme.onSurfaceVariant),
                        onPressed: () => ctx.memory.forget(m.id),
                      ),
                    ),
                ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final text = TextEditingController();
    var category = 'goal';
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Add a fact'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<String>(
                value: category,
                isExpanded: true,
                items: [
                  for (final cat in MemoryService.categories)
                    DropdownMenuItem(value: cat, child: Text(cat)),
                ],
                onChanged: (v) => setState(() {
                  category = v ?? 'other';
                  text.clear();
                }),
              ),
              const SizedBox(height: 12),
              PickField(
                key: ValueKey(category),
                controller: text,
                options: memoryFacts[category] ?? [for (final facts in memoryFacts.values) ...facts],
                label: 'Fact',
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (saved == true && text.text.trim().isNotEmpty) {
      await ctx.memory.remember(category, text.text.trim());
    }
  }
}
