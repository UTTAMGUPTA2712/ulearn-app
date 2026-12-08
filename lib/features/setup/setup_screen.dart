import 'package:flutter/material.dart';

import '../../core/llm/gemini_client.dart';
import '../../core/notifications/notifier.dart';
import '../../core/secure/secrets.dart';

/// Step 1 of the setup bot: API key + model choice. The rest of onboarding
/// happens as a conversation in Chat.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.onDone});

  final VoidCallback onDone;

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

  static const _excluded = ['tts', 'image', 'embedding', 'audio', 'live', 'aqa', 'imagen', 'veo', 'learnlm'];

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final all = await GeminiClient(_key.text.trim()).listModels();
      final models = all.where((m) => !_excluded.any(m.contains)).toList()
        ..sort((a, b) => b.compareTo(a)); // newer versions first
      if (models.isEmpty) throw StateError('No text models available for this key.');
      String pick(String word) => models.firstWhere(
            (m) => m.contains(word) && !m.contains('lite'),
            orElse: () => models.first,
          );
      setState(() {
        _models = models;
        _chatModel = pick('pro');
        _fastModel = pick('flash');
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    await Secrets.save(
      apiKey: _key.text.trim(),
      chatModel: _chatModel!,
      fastModel: _fastModel!,
    );
    await Notifier.requestPermissions();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 24),
            Text('Ulearn', style: theme.textTheme.displaySmall),
            const SizedBox(height: 8),
            Text('Your assistant, scheduler, teacher and coach. '
                'Everything stays on this phone; it only talks to Google with your key.'),
            const SizedBox(height: 32),
            TextField(
              controller: _key,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Gemini API key',
                helperText: 'Get one at aistudio.google.com/apikey',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _busy ? null : _check,
              child: Text(_busy ? 'Checking…' : 'Check key'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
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
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _save, child: const Text('Save & start')),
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
