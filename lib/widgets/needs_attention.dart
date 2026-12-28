import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';
import 'app_header.dart';

// --- Needs attention -------------------------------------------------------

class AttentionItem {
  /// Unique per item; used to show a spinner on the right row.
  final String key;
  final IconData icon;
  final Color color;
  final String title;

  /// {placeholders} in [title], e.g. {'n': 3} for '{n} unread messages'.
  final Map<String, Object?>? values;
  final String subtitle;
  final String actionLabel;

  /// The button's work. The row shows a spinner until it completes.
  final Future<void> Function() onAction;

  const AttentionItem({
    required this.key,
    required this.icon,
    required this.color,
    required this.title,
    this.values,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });
}

/// Things the user should act on, at the top of each role's Home: one row
/// each, with one button that goes straight to it. The caller hides it
/// when [items] is empty.
class NeedsAttentionSection extends StatefulWidget {
  final List<AttentionItem> items;

  /// Rows shown before "Show more".
  final int collapsedCount;

  /// The role's colour for "Show more" and the spinner (farmer green).
  final Color accent;

  const NeedsAttentionSection({
    super.key,
    required this.items,
    this.collapsedCount = 4,
    this.accent = const Color(0xFF2E7D32),
  });

  @override
  State<NeedsAttentionSection> createState() => _NeedsAttentionSectionState();
}

class _NeedsAttentionSectionState extends State<NeedsAttentionSection> {
  final Set<String> _busy = {};
  bool _expanded = false;

  Future<void> _run(AttentionItem item) async {
    if (_busy.contains(item.key)) return;
    setState(() => _busy.add(item.key));
    try {
      await item.onAction();
    } finally {
      if (mounted) setState(() => _busy.remove(item.key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final hidden = items.length - widget.collapsedCount;
    final shown = _expanded || hidden <= 0 ? items : items.take(widget.collapsedCount).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('To do now', count: items.length),
        const SizedBox(height: 10),
        _buildFirst(shown.first),
        if (shown.length > 1 || hidden > 0) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(20)),
            child: Column(
              children: [
                for (var i = 1; i < shown.length; i++) ...[
                  if (i > 1) Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
                  _buildRow(shown[i]),
                ],
                if (hidden > 0) ...[
                  if (shown.length > 1) Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.line),
                  TextButton(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    child: TrText(
                      _expanded ? 'Show less' : 'Show $hidden more',
                      style: TextStyle(color: AppColors.strong, fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// The first thing to do, larger, with a full-width button.
  Widget _buildFirst(AttentionItem item) {
    final busy = _busy.contains(item.key);
    final tone = RoleTone.current;
    // The farmer's green has nothing that stands out, so the box is orange;
    // the other roles use their own colour.
    final farmer = identical(tone, RoleTone.farmer);
    final button = farmer ? const Color(0xFFC24A00) : tone.button;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: farmer ? const Color(0xFFFFF1E6) : AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: farmer ? null : Border.all(color: tone.button, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TrText(
            item.title,
            values: item.values,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.text),
          ),
          const SizedBox(height: 3),
          TrText(
            item.subtitle,
            style: TextStyle(fontSize: 14, height: 1.35, color: farmer ? const Color(0xFF5B4636) : AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: busy ? null : () => _run(item),
            style: ElevatedButton.styleFrom(
              backgroundColor: button,
              foregroundColor: farmer ? Colors.white : tone.onButton,
            ),
            child: busy
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: widget.accent),
                  )
                : TrText(item.actionLabel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(AttentionItem item) {
    final busy = _busy.contains(item.key);
    // With a large Font Size the button moves under the text, so the crop
    // name in the title is not squeezed to "Sold out: Yel...".
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TrText(
          item.title,
          values: item.values,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
        ),
        const SizedBox(height: 2),
        TrText(item.subtitle, style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.3)),
      ],
    );
    // At least 48 px tall, so it is easy to hit with a thumb.
    final action = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: busy
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Center(
                widthFactor: 1,
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: widget.accent),
                ),
              ),
            )
          : ElevatedButton(
              onPressed: () => _run(item),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.soft,
                foregroundColor: AppColors.strong,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                minimumSize: const Size(64, 46),
              ),
              child: TrText(
                item.actionLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
    );

    if (largeText) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            text,
            const SizedBox(height: 8),
            action,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 9, 12, 9),
      child: Row(
        children: [
          Expanded(child: text),
          const SizedBox(width: 6),
          // The button never takes more than about a third of the row.
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 124), child: action),
        ],
      ),
    );
  }
}

