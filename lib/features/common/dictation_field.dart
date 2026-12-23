import 'package:flutter/material.dart';

import '../../core/voice/speech.dart';

/// A text box you can also speak into. The text stays editable, because code
/// terms are often misheard.
class DictationField extends StatefulWidget {
  const DictationField({super.key, required this.controller, required this.label, this.enabled = true});

  final TextEditingController controller;
  final String label;
  final bool enabled;

  @override
  State<DictationField> createState() => _DictationFieldState();
}

class _DictationFieldState extends State<DictationField> {
  String? _error;
  bool _started = false;

  @override
  void didUpdateWidget(DictationField old) {
    super.didUpdateWidget(old);
    if (old.enabled && !widget.enabled) _stop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _stop() {
    if (_started) Speech.instance.stopListening();
    _started = false;
  }

  Future<void> _listen() async {
    final before = widget.controller.text.trim();
    setState(() => _error = null);
    _started = true;
    final ok = await Speech.instance.listen((text, _) {
      if (mounted && _started) widget.controller.text = before.isEmpty ? text : '$before $text';
    });
    if (!ok && mounted) setState(() => _error = 'Speech recognition is not available. You can type instead.');
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        enabled: widget.enabled,
        minLines: 2,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: _error,
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
          suffixIcon: ValueListenableBuilder<bool>(
            valueListenable: Speech.instance.listening,
            builder: (_, on, _) => IconButton(
              tooltip: on ? 'Stop' : 'Speak',
              icon: Icon(on ? Icons.stop_circle_outlined : Icons.mic_none),
              onPressed: !widget.enabled ? null : (on ? Speech.instance.stopListening : _listen),
            ),
          ),
        ),
      );
}
