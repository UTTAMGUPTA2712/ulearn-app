import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/memory/memory_service.dart';

/// Everything the assistant knows about you: view, add, delete.
class MemoryScreen extends StatelessWidget {
  const MemoryScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('What I know about you')),
      floatingActionButton: FloatingActionButton(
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
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: mems.length,
            itemBuilder: (_, i) {
              final m = mems[i];
              return ListTile(
                leading: Chip(label: Text(m.category), visualDensity: VisualDensity.compact),
                title: Text(m.content),
                trailing: IconButton(
                  tooltip: 'Forget',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => ctx.memory.forget(m.id),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final text = TextEditingController();
    var category = 'other';
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Add a fact'),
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
                onChanged: (v) => setState(() => category = v ?? 'other'),
              ),
              TextField(
                controller: text,
                autofocus: true,
                decoration: const InputDecoration(hintText: 'e.g. User is preparing for SDE-2 interviews'),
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
