import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';

/// A short line that opens to the full explanation ("▾ More"), so screens
/// aren't walls of text. The short line says what it is about; the details
/// show only when tapped. Use it for explanations, never for errors or for
/// a warning that must be read before acting.
class MoreInfo extends StatefulWidget {
  /// Always shown: a few words saying what the details are about.
  final String summary;

  /// Shown when opened. A list shows as separate lines.
  final List<String> details;

  /// Values for {placeholders} in [summary] and [details].
  final Map<String, Object?>? values;

  final IconData icon;
  final Color color;

  /// Draws the line inside a tinted box (default) or plain.
  final bool boxed;
  final bool initiallyOpen;

  const MoreInfo({
    super.key,
    required this.summary,
    required this.details,
    this.values,
    this.icon = Icons.info_outline,
    this.color = const Color(0xFF2E7D32),
    this.boxed = true,
    this.initiallyOpen = false,
  });

  /// One block of details.
  MoreInfo.text({
    Key? key,
    required String summary,
    required String details,
    Map<String, Object?>? values,
    IconData icon = Icons.info_outline,
    Color color = const Color(0xFF2E7D32),
    bool boxed = true,
  }) : this(key: key, summary: summary, details: [details], values: values, icon: icon, color: color, boxed: boxed);

  @override
  State<MoreInfo> createState() => _MoreInfoState();
}

class _MoreInfoState extends State<MoreInfo> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    final textColor = AppColors.ink(color);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _open = !_open),
          child: Semantics(
            button: true,
            expanded: _open,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(widget.icon, size: 18, color: textColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TrText(
                      widget.summary,
                      values: widget.values,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textColor),
                    ),
                  ),
                  const SizedBox(width: 6),
                  TrText(_open ? 'Less' : 'More', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: textColor)),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(Icons.expand_more, size: 20, color: textColor),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(26, 4, 4, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final line in widget.details)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (widget.details.length > 1)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6, right: 8),
                                  child: Icon(Icons.circle, size: 5, color: textColor),
                                ),
                              Expanded(
                                child: TrText(
                                  line,
                                  values: widget.values,
                                  style: TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.text),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
    if (!widget.boxed) return content;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        color: AppColors.pale(color.withValues(alpha: 0.08)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: content,
    );
  }
}
