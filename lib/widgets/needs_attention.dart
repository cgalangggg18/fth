import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../localization/app_phrases.dart';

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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TrText(
              'Needs attention',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.text),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: AppColors.pale(Colors.orange.shade50), borderRadius: BorderRadius.circular(20)),
              child: TrText(
                '${items.length}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.ink(Colors.orange.shade800)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) Divider(height: 1, color: Colors.grey.shade200),
                _buildRow(shown[i]),
              ],
              if (hidden > 0) ...[
                Divider(height: 1, color: Colors.grey.shade200),
                TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: TrText(
                    _expanded ? 'Show less' : 'Show $hidden more',
                    style: TextStyle(color: widget.accent, fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRow(AttentionItem item) {
    final busy = _busy.contains(item.key);
    // With a large Font Size the button moves under the text, so the crop
    // name in the title is not squeezed to "Sold out: Yel...".
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;

    final icon = Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: item.color.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(item.icon, size: 18, color: item.color),
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TrText(
          item.title,
          values: item.values,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.text),
        ),
        const SizedBox(height: 2),
        TrText(item.subtitle, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade700), height: 1.25)),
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
          : OutlinedButton(
              onPressed: () => _run(item),
              style: OutlinedButton.styleFrom(
                foregroundColor: item.color,
                side: BorderSide(color: item.color.withValues(alpha: 0.6)),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: const Size(64, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [icon, const SizedBox(width: 10), Expanded(child: text)],
            ),
            const SizedBox(height: 8),
            action,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(child: text),
          const SizedBox(width: 6),
          // The button never takes more than about a third of the row.
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 124), child: action),
        ],
      ),
    );
  }
}

