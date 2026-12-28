import 'dart:math';

import 'package:farmm/providers/user_provider.dart' show UserRole;
import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// How well [a] reads on [b]: 1 (the same) to 21 (black on white).
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

// The shared screen colours follow the role on screen and stay easy to read.
void main() {
  tearDown(() => RoleTone.current = RoleTone.farmer);

  test('shared colours follow the role', () {
    AppTheme.forRole(UserRole.bulkBuyer);
    expect(AppColors.page, const Color(0xFFFFF5E6));
    AppTheme.forRole(UserRole.farmer);
    expect(AppColors.page, RoleTone.farmer.page);
    expect(AppColors.surface, Colors.white);
    expect(AppColors.pale(const Color(0xFFFFF5E6)), const Color(0xFFFFF5E6));
    expect(AppColors.ink(Colors.black87), Colors.black87);
  });

  for (final (name, tone) in [('farmer', RoleTone.farmer), ('buyer', RoleTone.buyer), ('logistics', RoleTone.logistics)]) {
    test('$name: text is easy to read on its background', () {
      expect(contrast(tone.onHead, tone.head), greaterThan(4.5));
      expect(contrast(tone.onButton, tone.button), greaterThan(4.5));
      expect(contrast(tone.ink, tone.page), greaterThan(7));
      expect(contrast(tone.muted, tone.page), greaterThan(4.5));
      expect(contrast(tone.strong, tone.soft), greaterThan(4.5));
      expect(contrast(tone.strong, tone.mid), greaterThan(4.5));
    });
  }

  test('an accent colour finds its role', () {
    expect(RoleTone.forAccent(const Color(0xFF4CAF50)), RoleTone.farmer);
    expect(RoleTone.forAccent(const Color(0xFFF57C00)), RoleTone.buyer);
    expect(RoleTone.forAccent(const Color(0xFF0277BD)), RoleTone.logistics);
  });
}
