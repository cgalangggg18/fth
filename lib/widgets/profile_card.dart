import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';

/// Continues the coloured header behind the first card of a page, so the
/// card stands half on it. Use it first in the page's list, under a header
/// made with `flat: true`.
class HeaderOverlap extends StatelessWidget {
  final Widget child;

  const HeaderOverlap({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 58,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: RoleTone.current.head,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(color: AppColors.text.withValues(alpha: 0.10), blurRadius: 20, offset: const Offset(0, 6)),
                ],
              ),
              child: Material(color: Colors.transparent, child: child),
            ),
          ),
        ],
      );
}

/// One number of a [StatStrip].
typedef StatItem = ({String value, String label, VoidCallback? onTap});

/// Two to four numbers side by side in a pale box, e.g. "2 Vehicles".
class StatStrip extends StatelessWidget {
  final List<StatItem> items;

  /// False puts them straight on the card, without the pale box.
  final bool boxed;

  const StatStrip({super.key, required this.items, this.boxed = true});

  @override
  Widget build(BuildContext context) => Container(
        decoration: boxed ? BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(16)) : null,
        child: Row(
          children: [
            for (final item in items)
              Expanded(
                child: InkWell(
                  onTap: item.onTap,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item.value,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: boxed ? AppColors.text : AppColors.strong,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        TrText(
                          item.label,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Who the user is: initials or an icon, the name, contact lines, their
/// numbers and "Edit profile". The same for every role.
class ProfileCard extends StatelessWidget {
  final String name;

  /// Shown in the round square; [icon] when there is no name yet.
  final String initials;
  final IconData? icon;

  /// Under the name: contact person, "Verified farmer", ...
  final List<Widget> underName;

  /// Icon and text, one line each.
  final List<(IconData, String)> lines;
  final List<StatItem> stats;
  final VoidCallback onEdit;

  /// Loading or an error, above the numbers.
  final Widget? notice;

  const ProfileCard({
    super.key,
    required this.name,
    required this.initials,
    this.icon,
    this.underName = const [],
    this.lines = const [],
    required this.stats,
    required this.onEdit,
    this.notice,
  });

  @override
  Widget build(BuildContext context) {
    final tone = RoleTone.current;
    return HeaderOverlap(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: tone.mid, borderRadius: BorderRadius.circular(20)),
                  child: icon != null
                      ? Icon(icon, size: 30, color: tone.strong)
                      : Text(
                          initials,
                          // Never scaled: the initials must stay inside.
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: tone.strong),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: tone.ink, height: 1.25),
                      ),
                      ...underName,
                    ],
                  ),
                ),
              ],
            ),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final (lineIcon, text) in lines)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Row(
                    children: [
                      Icon(lineIcon, size: 17, color: tone.strong),
                      const SizedBox(width: 9),
                      Expanded(child: TrText(text, style: TextStyle(fontSize: 14, color: tone.ink))),
                    ],
                  ),
                ),
            ],
            if (notice != null) ...[const SizedBox(height: 12), notice!],
            const SizedBox(height: 16),
            StatStrip(items: stats),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 19),
              label: const TrText('Edit profile'),
              style: ElevatedButton.styleFrom(
                backgroundColor: tone.button,
                foregroundColor: tone.onButton,
                minimumSize: const Size(48, 50),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
