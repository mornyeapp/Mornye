import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/models/settings.dart';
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
  final drawings = <String, (double, Widget)>{
    'Library as rows': (128, const LibraryViewPreview(grid: false)),
    'Library as a grid': (128, const LibraryViewPreview(grid: true)),
    'Home as shipped': (
      128,
      HomePreview(order: _order(), shows: const HomeLayout().shows),
    ),
    'Home with the Radio shelves': (
      128,
      HomePreview(order: _order(radio: true), shows: (_) => true),
    ),
    'Home with one section': (
      128,
      HomePreview(
        order: _order(),
        shows: (section) => section == HomeSection.quickPlay,
      ),
    ),
    'Home with nothing': (
      128,
      HomePreview(order: _order(), shows: (_) => false),
    ),
    for (final tab in StartupTab.values)
      for (final repo in [true, false])
        'opening on ${tab.name}, Repo ${repo ? 'shown' : 'hidden'}': (
          128,
          StartupTabPreview(
            tab: tab,
            radio: tab == StartupTab.radio,
            repo: repo,
          ),
        ),
    'blur off': (112, const BlurPreview(frosted: false)),
    'blur on': (112, const BlurPreview(frosted: true)),
    'animation speed at rest': (24, const AnimationSpeedPreview(speed: 1)),
  };

  testWidgets('every drawing fits its box at 360 and 412 points', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final width in [360.0, 412.0]) {
      for (final MapEntry(key: name, value: (height, drawing))
          in drawings.entries) {
        await _pump(tester, width: width, height: height, drawing: drawing);
        expectPreviewFits(
          await previewInk(tester, find.byType(SettingsPreviewRow)),
          reason: '$name at $width',
        );
      }
      // The cover's other resting place, after one trip.
      await _pump(
        tester,
        width: width,
        height: 24,
        drawing: const AnimationSpeedPreview(speed: 1),
      );
      await _pump(
        tester,
        width: width,
        height: 24,
        drawing: const AnimationSpeedPreview(speed: 2),
      );
      expectPreviewFits(
        await previewInk(tester, find.byType(SettingsPreviewRow)),
        reason: 'animation speed after a trip at $width',
      );
    }
  });
}
