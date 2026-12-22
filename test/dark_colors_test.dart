import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The shared screen colours are the app's original light colours.
void main() {
  test('shared colours', () {
    expect(AppColors.surface, Colors.white);
    expect(AppColors.page, const Color(0xFFF8F9FA));
    expect(AppColors.text, Colors.black87);
    expect(AppColors.textMuted, Colors.black54);
    expect(AppColors.pale(const Color(0xFFFFF5E6)), const Color(0xFFFFF5E6));
    expect(AppColors.ink(Colors.grey.shade700), Colors.grey.shade700);
  });
}
