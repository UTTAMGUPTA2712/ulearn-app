import 'package:flutter/material.dart';

import '../../core/suggestions.dart';

/// A text box with a list to pick from. Typing narrows the list; anything not
/// on the list can still be typed in.
class PickField extends StatefulWidget {
  const PickField({
    super.key,
    required this.controller,
    required this.options,
    required this.label,
    this.hint,
    this.onPicked,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final List<String> options;
  final String label;
  final String? hint;

  /// An option was tapped.
  final ValueChanged<String>? onPicked;

  /// Enter was pressed on typed text.
  final ValueChanged<String>? onSubmitted;

  @override
  State<PickField> createState() => _PickFieldState();
}

class _PickFieldState extends State<PickField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => RawAutocomplete<String>(
          textEditingController: widget.controller,
          focusNode: _focus,
          optionsViewOpenDirection: OptionsViewOpenDirection.mostSpace,
          optionsBuilder: (value) => matchOptions(widget.options, value.text),
          onSelected: (option) {
            if (widget.onPicked == null) _focus.unfocus();
            widget.onPicked?.call(option);
          },
          fieldViewBuilder: (context, controller, focus, _) => TextField(
            controller: controller,
            focusNode: focus,
            // Not RawAutocomplete's own submit: that would replace typed text with the first match.
            onSubmitted: widget.onSubmitted,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint ?? 'Pick or type',
              border: const OutlineInputBorder(),
              suffixIcon: ValueListenableBuilder(
                valueListenable: controller,
                builder: (_, value, _) => value.text.isEmpty
                    ? IconButton(
                        tooltip: 'Show list',
                        icon: const Icon(Icons.arrow_drop_down),
                        onPressed: focus.requestFocus,
                      )
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          controller.clear();
                          focus.requestFocus();
                        },
                      ),
              ),
            ),
          ),
          optionsViewBuilder: (context, select, options) => Align(
            alignment: AlignmentDirectional.topStart,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(8),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: 260, maxWidth: box.maxWidth),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (_, i) {
                    final option = options.elementAt(i);
                    return ListTile(dense: true, title: Text(option), onTap: () => select(option));
                  },
                ),
              ),
            ),
          ),
        ),
      );
}
