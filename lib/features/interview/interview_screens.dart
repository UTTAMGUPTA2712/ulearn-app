import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/interview/interview_service.dart';
import '../../core/suggestions.dart';
import '../common/code_text.dart';
import '../common/pick_field.dart';
import 'interview_session_screen.dart';

/// Past mock interviews, and the way into a new one.
class InterviewsScreen extends StatefulWidget {
  const InterviewsScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<InterviewsScreen> createState() => _InterviewsScreenState();
}

class _InterviewsScreenState extends State<InterviewsScreen> {
  late final Stream<List<Interview>> _all = widget.ctx.interviews.watchAll();

  void _open(Interview i) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => i.report != null
            ? ReportScreen(report: InterviewReport.parse(i.report!), title: i.role)
            : InterviewSessionScreen(ctx: widget.ctx, interview: i),
      ));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mock interviews')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => InterviewSetupScreen(ctx: widget.ctx),
        )),
        icon: const Icon(Icons.add),
        label: const Text('New interview'),
      ),
      body: StreamBuilder<List<Interview>>(
        stream: _all,
        builder: (context, snap) {
          final all = snap.data ?? const <Interview>[];
          if (all.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('Practise a real interview by voice or typing, then get a scored report. '
                    'Weak answers become flashcards.', textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final i in all)
                ListTile(
                  leading: CircleAvatar(
                    child: i.report == null
                        ? const Icon(Icons.more_horiz)
                        : Text('${InterviewReport.parse(i.report!).score}'),
                  ),
                  title: Text('${i.level} ${i.role}'),
                  subtitle: Text([
                    interviewModes[i.mode] ?? i.mode,
                    if (i.company.isNotEmpty) i.company,
                    i.report == null ? 'not finished' : '${i.createdAt.day}/${i.createdAt.month}/${i.createdAt.year}',
                  ].join(' · ')),
                  onTap: () => _open(i),
                  trailing: IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(i),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _delete(Interview i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this interview?'),
        content: const Text('Its transcript and report are removed. Flashcards made from it are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await widget.ctx.interviews.delete(i.id);
  }
}

class InterviewSetupScreen extends StatefulWidget {
  const InterviewSetupScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<InterviewSetupScreen> createState() => _InterviewSetupScreenState();
}

class _InterviewSetupScreenState extends State<InterviewSetupScreen> {
  static const _levels = ['intern', 'junior', 'mid-level', 'senior', 'lead'];

  final _role = TextEditingController();
  final _company = TextEditingController();
  final _job = TextEditingController();
  String _level = 'mid-level';
  String _mode = 'behavioral';
  double _minutes = 20;
  bool _pressure = false;
  String _resume = '';
  String? _resumeName;
  bool _busy = false;
  List<Interview> _past = const [];

  @override
  void initState() {
    super.initState();
    _loadPast();
  }

  /// Starts from the last interview's role and level, which rarely change.
  Future<void> _loadPast() async {
    final past = await widget.ctx.interviews.watchAll().first;
    if (!mounted || past.isEmpty) return;
    setState(() {
      _past = past;
      if (_role.text.isEmpty) {
        _role.text = past.first.role;
        if (_levels.contains(past.first.level)) _level = past.first.level;
      }
    });
  }

  @override
  void dispose() {
    _role.dispose();
    _company.dispose();
    _job.dispose();
    super.dispose();
  }

  void _say(Object message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$message')));

  Future<void> _pickResume() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      _resume = await widget.ctx.interviews.readResume(await file.readAsBytes());
      _resumeName = file.name;
    } catch (e) {
      if (mounted) _say(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    if (_role.text.trim().isEmpty) {
      _say('Which role is the interview for?');
      return;
    }
    setState(() => _busy = true);
    final interview = await widget.ctx.interviews.create(InterviewsCompanion.insert(
      role: _role.text.trim(),
      level: _level,
      mode: _mode,
      company: Value(_company.text.trim()),
      jobDescription: Value(_job.text.trim()),
      resume: Value(_resume),
      minutes: Value(_minutes.round()),
      pressure: Value(_pressure),
    ));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => InterviewSessionScreen(ctx: widget.ctx, interview: interview),
    ));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return Scaffold(
      appBar: AppBar(title: const Text('New interview')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PickField(controller: _role, options: [for (final i in _past) i.role, ...jobRoles], label: 'Role'),
          gap,
          PickField(
            controller: _company,
            options: [for (final i in _past) if (i.company.isNotEmpty) i.company, ...companies],
            label: 'Company (optional)',
          ),
          gap,
          DropdownButtonFormField<String>(
            key: ValueKey(_past.length),
            isExpanded: true,
            initialValue: _level,
            decoration: const InputDecoration(labelText: 'Level', border: OutlineInputBorder()),
            items: [
              for (final l in _levels)
                DropdownMenuItem(value: l, child: Text(l)),
            ],
            onChanged: (v) => setState(() => _level = v!),
          ),
          gap,
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _mode,
            decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
            items: [
              for (final m in interviewModes.entries) DropdownMenuItem(value: m.key, child: Text(m.value)),
            ],
            onChanged: (v) => setState(() => _mode = v!),
          ),
          gap,
          TextField(
            controller: _job,
            minLines: 2,
            maxLines: 6,
            decoration: const InputDecoration(
                labelText: 'Job description (optional)', border: OutlineInputBorder()),
          ),
          gap,
          OutlinedButton.icon(
            onPressed: _busy ? null : _pickResume,
            icon: const Icon(Icons.upload_file),
            label: Text(_resumeName ?? 'Add resume PDF (optional)'),
          ),
          gap,
          Text('Length: ${_minutes.round()} minutes'),
          Slider(
            value: _minutes,
            min: 5,
            max: 60,
            divisions: 11,
            onChanged: (v) => setState(() => _minutes = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pressure mode'),
            subtitle: const Text('A brisk, sceptical interviewer'),
            value: _pressure,
            onChanged: (v) => setState(() => _pressure = v),
          ),
          gap,
          if (_busy)
            const Center(child: CircularProgressIndicator())
          else
            FilledButton(onPressed: _start, child: const Text('Continue')),
        ],
      ),
    );
  }
}

class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.report, required this.title});

  final InterviewReport report;
  final String title;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget bullets(String heading, List<String> items) => items.isEmpty
        ? const SizedBox.shrink()
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 20),
              Text(heading, style: text.titleMedium),
              for (final s in items) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• $s')),
            ],
          );
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('${report.score} / 10', style: text.displayMedium),
          const SizedBox(height: 8),
          Text(report.summary),
          bullets('What went well', report.strengths),
          bullets('Work on', report.weakAreas),
          if (report.fillers.isNotEmpty)
            bullets('Filler words heard', [for (final f in report.fillers.entries) '"${f.key}" × ${f.value}']),
          const SizedBox(height: 20),
          Text('Answer by answer', style: text.titleMedium),
          for (final a in report.answers)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              leading: CircleAvatar(child: Text('${a.score}')),
              title: Text(a.question),
              children: [
                if (a.code != null) ...[CodeBlock(a.code!), const SizedBox(height: 12)],
                Text(a.feedback),
                const SizedBox(height: 12),
                Text(report.reference ? 'Reference answer' : 'A stronger answer', style: text.labelLarge),
                const SizedBox(height: 4),
                FencedText(a.betterAnswer),
              ],
            ),
        ],
      ),
    );
  }
}
