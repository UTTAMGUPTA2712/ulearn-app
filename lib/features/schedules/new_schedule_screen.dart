import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/scheduler/scheduler.dart';
import '../../core/suggestions.dart';
import '../common/pick_field.dart';

enum _Repeat { once, daily, interval }

/// Creates a schedule by picking, without going through Chat.
class NewScheduleScreen extends StatefulWidget {
  const NewScheduleScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<NewScheduleScreen> createState() => _NewScheduleScreenState();
}

class _NewScheduleScreenState extends State<NewScheduleScreen> {
  static const _kinds = {
    'reminder': ('Reminder', Icons.alarm),
    'card_drop': ('Questions', Icons.style),
    'briefing': ('Daily briefing', Icons.wb_sunny_outlined),
    'llm_task': ('AI update', Icons.auto_awesome),
    'page_watch': ('Watch a web page', Icons.find_in_page_outlined),
  };

  static const _intervals = {
    15: '15 min', 30: '30 min', 60: '1 hour', 120: '2 hours', 180: '3 hours', 240: '4 hours', //
  };

  final _what = TextEditingController();
  final _url = TextEditingController();
  String _kind = 'reminder';
  _Repeat _repeat = _Repeat.daily;
  TimeOfDay _at = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _from = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _to = const TimeOfDay(hour: 21, minute: 0);
  int _interval = 120;
  int _days = 127;
  late DateTime _date = DateUtils.addDaysToDate(DateUtils.dateOnly(DateTime.now()), 1);
  List<String> _topics = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.ctx.learning.topicNames().then((t) {
      if (mounted) setState(() => _topics = t);
    });
  }

  @override
  void dispose() {
    _what.dispose();
    _url.dispose();
    super.dispose();
  }

  void _setKind(String kind) => setState(() {
        _kind = kind;
        _what.clear();
        _repeat = switch (kind) {
          'page_watch' => _Repeat.interval,
          _ => _Repeat.daily,
        };
      });

  static int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;

  /// The title and payload, or a message about what is missing.
  ({String title, String payload, String? error}) _content() {
    final what = _what.text.trim();
    ({String title, String payload, String? error}) ok(String title, String payload) =>
        (title: title, payload: payload, error: null);
    ({String title, String payload, String? error}) missing(String error) => (title: '', payload: '', error: error);
    switch (_kind) {
      case 'briefing':
        return ok('Daily briefing', 'Daily briefing');
      case 'page_watch':
        final url = _url.text.trim();
        if (!RegExp(r'^https?://\S+$').hasMatch(url)) return missing('Paste a full web address, starting with https://');
        return ok('Watch ${Uri.tryParse(url)?.host ?? url}', jsonEncode({'url': url, 'instruction': what}));
      default:
        if (what.isEmpty) return missing('Pick something from the list, or type your own');
        return ok(_kind == 'card_drop' ? 'Cards: $what' : what, what);
    }
  }

  Future<void> _create() async {
    void say(String message) => ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    final content = _content();
    if (content.error != null) return say(content.error!);
    final once = DateTime(_date.year, _date.month, _date.day, _at.hour, _at.minute);
    if (_repeat == _Repeat.once && !once.isAfter(DateTime.now())) return say('Pick a time in the future');
    if (_repeat != _Repeat.once && _days == 0) return say('Pick at least one day');
    if (_repeat == _Repeat.interval && _minutes(_to) <= _minutes(_from)) {
      return say('The end time must be after the start time');
    }
    setState(() => _busy = true);
    try {
      await widget.ctx.scheduler.addJob(JobsCompanion.insert(
        kind: _kind,
        title: content.title,
        payload: content.payload,
        atMinuteOfDay: Value(_repeat == _Repeat.daily ? _minutes(_at) : null),
        intervalMinutes: Value(_repeat == _Repeat.interval ? _interval : null),
        daysMask: Value(_repeat == _Repeat.once ? 127 : _days),
        windowStartMinute: Value(_repeat == _Repeat.interval ? _minutes(_from) : null),
        windowEndMinute: Value(_repeat == _Repeat.interval ? _minutes(_to) : null),
        nextRunAt: Value(_repeat == _Repeat.once ? once : null),
      ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      say('$e');
    }
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );

  Widget _time(String label, TimeOfDay value, ValueChanged<TimeOfDay> onPicked) => OutlinedButton.icon(
        icon: const Icon(Icons.schedule),
        label: Text('$label ${Scheduler.formatMinute(_minutes(value))}'),
        onPressed: () async {
          final t = await showTimePicker(context: context, initialTime: value);
          if (t != null && mounted) setState(() => onPicked(t));
        },
      );

  Widget _pick(String label, List<String> options) =>
      PickField(key: ValueKey(_kind), controller: _what, options: options, label: label);

  List<Widget> _details() => switch (_kind) {
        'reminder' => [_pick('Remind me to', reminders)],
        'card_drop' => [
            _pick('Topic', [..._topics, ...learningTopics]),
            const SizedBox(height: 8),
            const Text('Sends a card that is due, from any topic. When none are due, a quick fact on this topic.'),
          ],
        'briefing' => [
            const Text('Your calendar, tasks and study summary. Calendar and tasks need Google '
                'connected in Settings.'),
          ],
        'llm_task' => [_pick('Update me on', aiTasks)],
        _ => [
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                  labelText: 'Web address', hintText: 'https://…', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            _pick('Tell me about', pageChanges),
          ],
      };

  List<Widget> _when() => [
        SegmentedButton<_Repeat>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _Repeat.once, label: Text('Once')),
            ButtonSegment(value: _Repeat.daily, label: Text('Daily')),
            ButtonSegment(value: _Repeat.interval, label: Text('Repeat')),
          ],
          selected: {_repeat},
          onSelectionChanged: (s) => setState(() => _repeat = s.first),
        ),
        const SizedBox(height: 12),
        if (_repeat == _Repeat.interval) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(key: minutes, value: label) in _intervals.entries)
                ChoiceChip(
                  label: Text(label),
                  selected: _interval == minutes,
                  onSelected: (_) => setState(() => _interval = minutes),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [_time('From', _from, (t) => _from = t), _time('To', _to, (t) => _to = t)],
          ),
        ] else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_repeat == _Repeat.once)
                OutlinedButton.icon(
                  icon: const Icon(Icons.event),
                  label: Text(MaterialLocalizations.of(context).formatMediumDate(_date)),
                  onPressed: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateUtils.dateOnly(now),
                      lastDate: DateTime(now.year + 5),
                    );
                    if (d != null && mounted) setState(() => _date = d);
                  },
                ),
              _time('At', _at, (t) => _at = t),
            ],
          ),
        if (_repeat != _Repeat.once) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final MapEntry(key: label, value: mask) in const {'Every day': 127, 'Weekdays': 31, 'Weekend': 96}.entries)
                ChoiceChip(
                  label: Text(label),
                  selected: _days == mask,
                  onSelected: (_) => setState(() => _days = mask),
                ),
            ],
          ),
          Wrap(
            spacing: 4,
            children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  showCheckmark: false,
                  label: Text('${Scheduler.dayNames[d - 1][0].toUpperCase()}${Scheduler.dayNames[d - 1].substring(1)}'),
                  selected: Scheduler.dayOn(_days, d),
                  onSelected: (_) => setState(() => _days ^= 1 << (d - 1)),
                ),
            ],
          ),
        ],
      ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('New schedule')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _heading('What'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final MapEntry(key: kind, value: (label, icon)) in _kinds.entries)
                      ChoiceChip(
                        showCheckmark: false,
                        avatar: Icon(icon, size: 18),
                        label: Text(label),
                        selected: _kind == kind,
                        onSelected: (_) => _setKind(kind),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                ..._details(),
                _heading('When'),
                ..._when(),
                const SizedBox(height: 24),
                FilledButton(onPressed: _busy ? null : _create, child: const Text('Create')),
              ],
            ),
          ),
        ),
      );
}
