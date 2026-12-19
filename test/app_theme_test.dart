import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The app is light only (dark mode was removed: harder to read for farmers).
void main() {
  test('the app theme is light', () {
    expect(AppTheme.light.brightness, Brightness.light);
    expect(AppTheme.light.scaffoldBackgroundColor, Colors.white);
  });
}
