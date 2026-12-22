import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';

/// After a dropdown opened (and another one above it closed), scrolls back
/// to its top if that moved it off the screen.
void keepDropdownInView(BuildContext context) {
  Future<void>.delayed(const Duration(milliseconds: 260), () {
    if (!context.mounted || Scrollable.maybeOf(context) == null) return;
    Scrollable.ensureVisible(
      context,
      duration: const Duration(milliseconds: 200),
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
  });
}

/// The ▾ of a dropdown; turns when [open].
class DropArrow extends StatelessWidget {
  final bool open;
  final Color color;

  const DropArrow({super.key, required this.open, required this.color});

  @override
  Widget build(BuildContext context) => AnimatedRotation(
        turns: open ? 0.5 : 0,
        duration: const Duration(milliseconds: 200),
        child: Icon(Icons.expand_more, color: color),
      );
}

/// Makes a whole card a dropdown: a tap anywhere outside its buttons opens
/// or closes it. The list keeps which card is open.
class DropCard extends StatelessWidget {
  final bool open;
  final VoidCallback onToggle;
  final Widget child;

  const DropCard({super.key, required this.open, required this.onToggle, required this.child});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        expanded: open,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            onToggle();
            if (!open) keepDropdownInView(context);
          },
          child: child,
        ),
      );
}

/// Makes the [DropSection]s under it take turns: opening one closes the
/// others. Sections are told apart by their title.
class DropGroup extends StatefulWidget {
  /// Title of the section open at first, or null for none.
  final String? initiallyOpen;
  final Widget child;

  const DropGroup({super.key, this.initiallyOpen, required this.child});

  @override
  State<DropGroup> createState() => _DropGroupState();
}

class _DropGroupState extends State<DropGroup> {
  late String? _open = widget.initiallyOpen;

  void _toggle(String title) => setState(() => _open = _open == title ? null : title);

  @override
  Widget build(BuildContext context) => _DropScope(open: _open, toggle: _toggle, child: widget.child);
}

class _DropScope extends InheritedWidget {
  final String? open;
  final void Function(String title) toggle;

  const _DropScope({required this.open, required this.toggle, required super.child});

  @override
  bool updateShouldNotify(_DropScope old) => open != old.open;
}

/// A titled section that opens and closes: an icon, a name, a short summary
/// while closed and ▾. Shared by the farmer's crop screens. Inside a
/// [DropGroup] only one is open at a time.
class DropSection extends StatefulWidget {
  final IconData icon;
  final String title;

  /// Values for {placeholders} in [title].
  final Map<String, Object?>? titleValues;

  /// Shown under the title while closed, e.g. "2 orders".
  final String? summary;

  /// Values for {placeholders} in [summary].
  final Map<String, Object?>? summaryValues;
  final Widget child;

  /// Used only outside a [DropGroup].
  final bool initiallyOpen;
  final Color color;

  /// Shown at the right of the title, before the ▾.
  final Widget? trailing;
  final EdgeInsetsGeometry margin;

  const DropSection({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.titleValues,
    this.summary,
    this.summaryValues,
    this.initiallyOpen = false,
    this.color = const Color(0xFF2E7D32),
    this.trailing,
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  @override
  State<DropSection> createState() => _DropSectionState();
}

class _DropSectionState extends State<DropSection> with AutomaticKeepAliveClientMixin {
  late bool _openAlone = widget.initiallyOpen;

  /// Stays open when scrolled out of a list.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final summary = widget.summary;
    final group = context.dependOnInheritedWidgetOfExactType<_DropScope>();
    final open = group == null ? _openAlone : group.open == widget.title;
    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: open ? widget.color.withValues(alpha: 0.4) : Colors.grey.shade200),
      ),
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: open,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  if (group == null) {
                    setState(() => _openAlone = !_openAlone);
                  } else {
                    group.toggle(widget.title);
                  }
                  if (!open) keepDropdownInView(context);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                  child: Row(
                    children: [
                      Icon(widget.icon, size: 20, color: widget.color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TrText(
                              widget.title,
                              values: widget.titleValues,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: widget.color),
                            ),
                            if (!open && summary != null)
                              TrText(
                                summary,
                                values: widget.summaryValues,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                              ),
                          ],
                        ),
                      ),
                      if (widget.trailing != null)
                        Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: widget.trailing)),
                      DropArrow(open: open, color: widget.color),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              child: !open
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: widget.child),
            ),
          ],
        ),
      ),
    );
  }
}
