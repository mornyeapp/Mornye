import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';

import 'support/preview_ink.dart';

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  required double height,
  required Widget drawing,
}) async {
  tester.view.physicalSize = Size(width, 400);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: SettingsGroup(
            connected: true,
            children: [SettingsPreviewRow(height: height, child: drawing)],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<HomeSection> _order({bool radio = false}) => [
  for (final section in const HomeLayout().sections)
    if (section.availableIn(mornye: false, radio: radio)) section,
];

void main() {
  final drawings = <String, Widget>{
    'Home as shipped': HomePreview(
      order: _order(),
      shows: const HomeLayout().shows,
    ),
    'Home with the Radio shelves': HomePreview(
      order: _order(radio: true),
      shows: (_) => true,
    ),
    'Home with one section': HomePreview(
      order: _order(),
      shows: (section) => section == HomeSection.quickPlay,
    ),
    'Home with nothing': HomePreview(order: _order(), shows: (_) => false),
  };

  testWidgets('every drawing fits its box at 360 and 412 points', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final width in [360.0, 412.0]) {
      for (final MapEntry(key: name, value: drawing) in drawings.entries) {
        await _pump(tester, width: width, height: 128, drawing: drawing);
        expectPreviewFits(
          await previewInk(tester, find.byType(SettingsPreviewRow)),
          reason: '$name at $width',
        );
      }
    }
  });
}
