import 'package:flutter/material.dart';

import '../../core/db/database.dart';
import '../../core/learning/knocks.dart';

/// "today 4:00 PM", "tomorrow 10:00 AM" or "Fri, Dec 25 10:00 AM".
String friendlyTime(BuildContext context, DateTime t) {
  final l = MaterialLocalizations.of(context);
  final time = TimeOfDay.fromDateTime(t).format(context);
  final today = DateUtils.dateOnly(DateTime.now());
  if (DateUtils.isSameDay(t, today)) return 'today $time';
  if (DateUtils.isSameDay(t, DateUtils.addDaysToDate(today, 1))) return 'tomorrow $time';
  return '${l.formatMediumDate(t)} $time';
}

/// Picks how often and between which times questions arrive.
class KnockTimes extends StatelessWidget {
  const KnockTimes({super.key, required this.plan, required this.onChanged});

  final KnockPlan plan;
  final ValueChanged<KnockPlan> onChanged;

  static const _choices = {60: 'Every hour', 120: 'Every 2 hours', 240: 'Every 4 hours', null: 'Once a day'};

  Widget _time(BuildContext context, String label, int minutes, ValueChanged<int> onPicked) {
    final time = TimeOfDay(hour: minutes ~/ 60 % 24, minute: minutes % 60);
    return OutlinedButton(
      onPressed: () async {
        final t = await showTimePicker(context: context, initialTime: time);
        if (t != null) onPicked(t.hour * 60 + t.minute);
      },
      child: Text('$label ${time.format(context)}'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final every = plan.every;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final MapEntry(key: minutes, value: label) in {
              // One set in Schedules may use another interval.
              if (!_choices.containsKey(every)) every: 'Every $every minutes',
              ..._choices,
            }.entries)
              ChoiceChip(
                label: Text(label),
                selected: every == minutes,
                onSelected: (_) => onChanged(KnockPlan(every: minutes, from: plan.from, to: plan.to)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _time(context, every == null ? 'At' : 'From', plan.from,
                (m) => onChanged(KnockPlan(every: every, from: m, to: plan.to))),
            if (every != null)
              _time(context, 'To', plan.to, (m) => onChanged(KnockPlan(every: every, from: plan.from, to: m))),
          ],
        ),
      ],
    );
  }
}

/// Changes the knock times or turns knocks off. [jobs] are the current ones.
Future<void> showKnockSheet(BuildContext context, Knocks knocks, List<Job> jobs) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _KnockSheet(knocks: knocks, jobs: jobs),
    );

class _KnockSheet extends StatefulWidget {
  const _KnockSheet({required this.knocks, required this.jobs});

  final Knocks knocks;
  final List<Job> jobs;

  @override
  State<_KnockSheet> createState() => _KnockSheetState();
}

class _KnockSheetState extends State<_KnockSheet> {
  late KnockPlan _plan = widget.jobs.isEmpty ? const KnockPlan() : KnockPlan.of(widget.jobs.first);
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Not saved. $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _plan.problem ?? _error;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('When should I knock?', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            KnockTimes(
              plan: _plan,
              onChanged: (p) => setState(() {
                _plan = p;
                _error = null;
              }),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _plan.problem != null ? null : () => _run(() => widget.knocks.save(_plan)),
              child: const Text('Save'),
            ),
            if (widget.jobs.any((j) => j.enabled))
              TextButton(onPressed: () => _run(widget.knocks.turnOff), child: const Text('Turn off')),
          ],
        ),
      ),
    );
  }
}
