import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';

/// The header of a dashboard tab, the same for every role: a big title, a
/// small grey line under it, and a thin line below.
///
/// [titleWidget] replaces both lines. [showBack] adds a back arrow, for
/// screens opened on top of a tab.
PreferredSizeWidget tabAppBar({
  required String title,
  String? subtitle,
  Widget? titleWidget,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
  bool showBack = false,
}) {
  final sub = subtitle?.trim() ?? '';
  return AppBar(
    backgroundColor: AppColors.surface,
    surfaceTintColor: AppColors.surface,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    leading: showBack ? BackButton(color: AppColors.text) : null,
    toolbarHeight: (sub.isNotEmpty || titleWidget != null) ? 72 : 64,
    titleSpacing: showBack ? 0 : 16,
    shape: Border(bottom: BorderSide(color: Colors.grey.shade200)),
    title: titleWidget ??
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TrText(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w800, fontSize: 22, letterSpacing: -0.3),
            ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 2),
              TrText(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.ink(Colors.grey.shade600), fontSize: 12, fontWeight: FontWeight.w500),
              ),
            ],
          ],
        ),
    actions: [...actions, const SizedBox(width: 12)],
    bottom: bottom,
  );
}

/// The header of a page opened on top of a tab, the same for every role: a
/// back arrow and the page's name.
PreferredSizeWidget pageAppBar({
  required String title,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
  VoidCallback? onBack,
}) =>
    AppBar(
      backgroundColor: AppColors.surface,
      surfaceTintColor: AppColors.surface,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      titleSpacing: 0,
      shape: Border(bottom: BorderSide(color: Colors.grey.shade200)),
      title: TrText(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.bold),
      ),
      actions: actions,
      bottom: bottom,
    );
