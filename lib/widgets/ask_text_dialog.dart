import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';
import '../utils/capitalize_input.dart';

/// Asks for a short text (at most 500 characters, as the server allows).
/// Null when cancelled. Used to ask Staff to look again at a Rating or a
/// Violation, and to rewrite a rating comment.
Future<String?> askTextDialog(
  BuildContext context, {
  required String title,
  required String hint,
  required Color accent,
  String initial = '',
  bool allowEmpty = false,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: TrText(title),
      content: TextField(
        inputFormatters: [CapitalizeInput.sentences],
        textCapitalization: TextCapitalization.sentences,
        controller: controller,
        autofocus: true,
        maxLength: 500,
        maxLines: 4,
        minLines: 2,
        decoration: InputDecoration(hintText: context.tr(hint), border: const OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const TrText('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: accent),
          onPressed: () {
            final text = controller.text.trim();
            if (text.isEmpty && !allowEmpty) return;
            Navigator.pop(ctx, text);
          },
          child: const TrText('Send'),
        ),
      ],
    ),
  );
}
