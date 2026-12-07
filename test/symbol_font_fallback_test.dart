import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/theme/app_theme.dart';

void main() {
  test('the bundled font falls back to Inter for symbols', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      expect(theme.textTheme.bodyMedium?.fontFamilyFallback, ['Inter']);
      expect(theme.textTheme.titleLarge?.fontFamilyFallback, ['Inter']);
    }
  });

  test('system and imported fonts keep their own fallback', () {
    for (final theme in [
      AppTheme.light(useSystemFont: true),
      AppTheme.dark(useSystemFont: true),
      AppTheme.light(fontFamily: 'Imported Font'),
    ]) {
      expect(theme.textTheme.bodyMedium?.fontFamilyFallback, isNull);
    }
  });
}
