import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';

/// The round bottom corners of every coloured header.
const ShapeBorder headerShape =
    RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)));

/// Light or dark phone status bar icons, to match the header's colour.
SystemUiOverlayStyle headerOverlay(RoleTone tone) =>
    tone.onHead == Colors.white ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

/// The header of a dashboard tab, the same for every role: a big title and a
/// small line under it, on the role's colour with round bottom corners.
///
/// [titleWidget] replaces both lines. [showBack] adds a back arrow, for
/// screens opened on top of a tab. [flat] leaves the bottom straight, for a
/// page that starts with a [HeaderOverlap].
PreferredSizeWidget tabAppBar({
  required String title,
  String? subtitle,
  Widget? titleWidget,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
  bool showBack = false,
  bool flat = false,
}) {
  final tone = RoleTone.current;
  final sub = subtitle?.trim() ?? '';
  return AppBar(
    backgroundColor: tone.head,
    foregroundColor: tone.onHead,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: headerOverlay(tone),
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    leading: showBack ? const Padding(padding: EdgeInsets.only(left: 6), child: BackButton()) : null,
    leadingWidth: 66,
    toolbarHeight: (sub.isNotEmpty || titleWidget != null) ? 84 : 72,
    titleSpacing: showBack ? 6 : 20,
    shape: flat ? null : headerShape,
    title: titleWidget ?? HeaderTitle(title, subtitle: sub),
    actions: [...actions, const SizedBox(width: 16)],
    bottom: bottom,
  );
}

/// The title and the line under it, in a coloured header.
class HeaderTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const HeaderTitle(this.title, {super.key, this.subtitle = ''});

  @override
  Widget build(BuildContext context) {
    final tone = RoleTone.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TrText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: tone.onHead, fontWeight: FontWeight.bold, fontSize: 23, height: 1.2),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 3),
          TrText(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: tone.onHead, fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ],
      ],
    );
  }
}

/// The header of a page opened on top of a tab, the same for every role: a
/// back arrow and the page's name.
PreferredSizeWidget pageAppBar({
  required String title,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
  VoidCallback? onBack,
}) {
  final tone = RoleTone.current;
  return AppBar(
    backgroundColor: tone.head,
    surfaceTintColor: Colors.transparent,
    foregroundColor: tone.onHead,
    systemOverlayStyle: headerOverlay(tone),
    elevation: 0,
    scrolledUnderElevation: 0,
    leading: onBack == null ? null : BackButton(onPressed: onBack),
    leadingWidth: 68,
    toolbarHeight: 72,
    titleSpacing: 4,
    shape: headerShape,
    title: TrText(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: tone.onHead, fontSize: 21, fontWeight: FontWeight.bold),
    ),
    actions: actions == null ? null : [...actions, const SizedBox(width: 12)],
    bottom: bottom,
  );
}

/// A round button on a coloured header (cart, bell, messages, refresh), with
/// an optional red count. The same for every role.
class HeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Shown as a small red count on the button when above 0.
  final int count;

  const HeaderButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.count = 0,
  });

  @override
  Widget build(BuildContext context) {
    final tone = RoleTone.current;
    final enabled = onPressed != null;
    final name = context.tr(tooltip);
    final label = count > 0 ? '$name ($count)' : name;
    final ink = tone.headSoft == Colors.white ? tone.strong : Colors.white;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        // 48 px to touch, 44 px to see.
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: const EdgeInsets.all(2),
                child: Material(
                  color: tone.headSoft,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onPressed,
                    child: Center(
                      child: Icon(icon, size: 22, color: enabled ? ink : ink.withValues(alpha: 0.45)),
                    ),
                  ),
                ),
              ),
              if (count > 0)
                Positioned(
                  top: -1,
                  right: -1,
                  child: IgnorePointer(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFC62828),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: tone.head, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        // Never scaled, so it always fits on the button.
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold, height: 1),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A white button with a word on a coloured header, e.g. "+ Crop".
class HeaderPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  const HeaderPill({super.key, required this.icon, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => Center(
        child: ElevatedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 19),
          label: TrText(label),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: RoleTone.current.strong,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: const StadiumBorder(),
          ),
        ),
      );
}

/// One tab of [RoleNavBar].
class RoleNavItem {
  final IconData icon;
  final IconData activeIcon;

  /// English; translated here.
  final String label;

  /// A red count on the icon when above 0.
  final int count;

  /// A small red dot, when there is no number to show.
  final bool dot;

  const RoleNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.count = 0,
    this.dot = false,
  });
}

/// The bottom menu, the same for every role: the open tab has a pale pill
/// behind its icon. [centerAction] puts a `+` button in the middle.
class RoleNavBar extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelected;
  final List<RoleNavItem> items;
  final Widget? centerAction;

  const RoleNavBar({super.key, required this.index, required this.onSelected, required this.items, this.centerAction});

  @override
  Widget build(BuildContext context) {
    final tone = RoleTone.current;
    final middle = items.length ~/ 2;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [BoxShadow(color: tone.ink.withValues(alpha: 0.10), blurRadius: 16, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 76,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (centerAction != null && i == middle) Expanded(child: Center(child: centerAction)),
                Expanded(child: _item(context, tone, i)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(BuildContext context, RoleTone tone, int i) {
    final item = items[i];
    final on = i == index;
    final color = on ? tone.strong : tone.muted;
    final icon = Icon(on ? item.activeIcon : item.icon, size: 23, color: color);
    return Semantics(
      container: true,
      button: true,
      selected: on,
      child: InkResponse(
        onTap: () => onSelected(i),
        radius: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 54,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? tone.mid : null, borderRadius: BorderRadius.circular(16)),
              child: Badge(
                isLabelVisible: item.count > 0 || item.dot,
                label: item.count > 0 ? Text(item.count > 99 ? '99+' : '${item.count}') : null,
                backgroundColor: const Color(0xFFC62828),
                textColor: Colors.white,
                child: icon,
              ),
            ),
            const SizedBox(height: 3),
            // Shrinks the label to fit the bar when the Font Size is large.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  // "Mga Magsasaka" -> "Magsasaka": short words stay readable.
                  context.tr(item.label).replaceFirst(RegExp(r'^(Mga|Deng|Ding|Reng) '), ''),
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                  style: TextStyle(fontSize: 12, fontWeight: on ? FontWeight.bold : FontWeight.w500, color: color),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The title of a part of a page, with an optional count and a button.
class SectionTitle extends StatelessWidget {
  final String title;
  final Map<String, Object?>? values;
  final int? count;
  final String? subtitle;
  final Widget? trailing;

  const SectionTitle(this.title, {super.key, this.values, this.count, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final tone = RoleTone.current;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: values == null ? context.tr(title) : context.trf(title, values!)),
                  if (count != null) TextSpan(text: '  $count', style: TextStyle(fontSize: 14, color: tone.strong)),
                ]),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: tone.ink),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                TrText(subtitle!, style: TextStyle(fontSize: 13, color: tone.muted, height: 1.35)),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// "Good morning · Mon, Dec 28" and the user's name, on a Home header.
/// Tapping it opens the Profile tab when [onTap] is set.
class HeaderGreeting extends StatelessWidget {
  final String line;
  final String name;
  final RoleTone tone;
  final VoidCallback? onTap;

  const HeaderGreeting({super.key, required this.line, required this.name, required this.tone, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: tone.onHead, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 2),
            // A very long name shrinks to fit instead of being cut off.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                name,
                maxLines: 1,
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold, color: tone.onHead, height: 1.2),
              ),
            ),
          ],
        ),
      );
}
