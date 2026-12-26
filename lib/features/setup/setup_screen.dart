import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/llm/gemini_client.dart';
import '../../core/notifications/notifier.dart';
import '../../core/secure/secrets.dart';
import '../common/brand.dart';
import '../common/theme.dart';
import '../common/tide.dart';

/// Step 1 of the setup bot: API key + model choice. The rest of onboarding
/// happens as a conversation in Chat.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.onDone, this.current});

  final VoidCallback onDone;

  /// The models in use, kept when only the key changes.
  final ModelSettings? current;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _key = TextEditingController();
  List<String> _models = [];
  String? _chatModel;
  String? _fastModel;
  String? _error;
  bool _busy = false;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final models = await GeminiClient(_key.text.trim()).listTextModels();
      if (models.isEmpty) throw StateError('No text models available for this key.');
      String pick(String word, String? current) => models.contains(current)
          ? current!
          : models.firstWhere(
              (m) => m.contains(word) && !m.contains('lite'),
              orElse: () => models.first,
            );
      setState(() {
        _models = models;
        // Flash for both: Pro's free allowance is tiny and would run out in a day.
        _chatModel = pick('flash', widget.current?.chatModel);
        _fastModel = pick('flash', widget.current?.fastModel);
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  /// Use the app with ready-made questions and reminders; AI can be added later.
  Future<void> _skip() async {
    await Secrets.setFlag(Secrets.offlineMode, true);
    unawaited(Notifier.requestPermissions().catchError((Object e) => debugPrint('permissions: $e')));
    if (mounted) widget.onDone();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Secrets.save(
        apiKey: _key.text.trim(),
        chatModel: _chatModel!,
        fastModel: _fastModel!,
      ).timeout(const Duration(seconds: 15));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not save the key on this phone: $e';
        });
      }
      return;
    }
    // Not awaited: the app works without these, so they must not hold it up.
    unawaited(Notifier.requestPermissions().catchError((Object e) => debugPrint('permissions: $e')));
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return ImmersiveScaffold(
      world: Palette.worlds.first,
      level: _models.isEmpty ? 0.35 : 0.7,
      title: widget.current == null ? null : 'Change API key',
      builder: (context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            const Align(alignment: Alignment.centerLeft, child: BrandMark(size: 72)),
            const SizedBox(height: 16),
            Text(Brand.name, style: Theme.of(context).textTheme.displayMedium),
            const SizedBox(height: 8),
            Text(Brand.tagline, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('Your data is stored on this phone. What is needed for a reply goes to Google with your key.'),
            const SizedBox(height: 24),
            if (widget.current == null) ...[
              FilledButton(
                onPressed: _busy ? null : _skip,
                child: const Text('Start with ready-made questions'),
              ),
              const SizedBox(height: 8),
              const Text('No account or key needed. Add a Gemini key later to make cards on any topic and to chat.'),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _key,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Gemini API key (optional)',
                helperText: 'Get one at aistudio.google.com/apikey',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _check,
              child: Text(_busy ? 'Checking…' : 'Check key'),
            ),
            if (_models.isNotEmpty) ...[
              const SizedBox(height: 24),
              _modelPicker('Chat model (teaching, interviews)', _chatModel,
                  (v) => setState(() => _chatModel = v)),
              const SizedBox(height: 12),
              _modelPicker('Fast model (background jobs, memory)', _fastModel,
                  (v) => setState(() => _fastModel = v)),
              const SizedBox(height: 16),
              Text(
                'Privacy: on Google\'s free tier, prompts may be used to improve Google '
                'products. This app sends what it knows about you with each request, so a '
                'billing-enabled key is recommended.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('Save & start')),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _modelPicker(String label, String? value, ValueChanged<String?> onChanged) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          isDense: true,
          items: [for (final m in _models) DropdownMenuItem(value: m, child: Text(m))],
          onChanged: onChanged,
        ),
      ),
    );
  }
}
