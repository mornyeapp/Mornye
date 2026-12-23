import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:mornye/widgets/settings_previews_library.dart';
import 'package:mornye/widgets/settings_previews_window.dart';

import 'support/preview_ink.dart';

List<HomeSection> _order() => [
  for (final section in const HomeLayout().sections)
    if (section.availableIn(mornye: false, radio: false)) section,
];

/// The drawings that show a screen of the app, in each state they rest in,
/// at the height their pages give them.
final _drawings = <(String, double, Widget)>[
  for (final view in [...libraryPreviewPages, 'singles'])
    (
      'opening view $view',
      LibraryOpenViewPreview.height,
      LibraryOpenViewPreview(view: view),
    ),
  for (final plays in [false, true])
    (
      'song tap plays $plays',
      SongTapPreview.height,
      SongTapPreview(plays: plays),
    ),
  for (final grid in [false, true])
    ('library grid $grid', 128, LibraryViewPreview(grid: grid)),
  (
    'home as shipped',
    128,
    HomePreview(order: _order(), shows: const HomeLayout().shows),
  ),
  ('home with nothing', 128, HomePreview(order: _order(), shows: (_) => false)),
  for (final frosted in [false, true])
    ('blur $frosted', 112, BlurPreview(frosted: frosted)),
];

Future<void> _pump(
  WidgetTester tester,
  String name,
  double height,
  Widget drawing,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SettingsGroup(
          connected: true,
          children: [
            SettingsPreviewRow(
              key: ValueKey(name),
              height: height,
              child: drawing,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A computer window as the app fills one: the page's colour from edge to
/// edge, the navigation in a round panel of its own over it, and the
/// player's island over the foot of the page.
PaintPattern _window(ColorScheme scheme) {
  bool box(Symbol method, List<dynamic> arguments, Color color, Size size) {
    if (method != #drawRRect) return false;
    final shape = arguments[0] as RRect;
    return (shape.width / shape.height - size.width / size.height).abs() <
            0.01 &&
        (size == settingsWindowSize || shape.outerRect.size == size) &&
        (arguments[1] as Paint).color.toARGB32() == color.toARGB32();
  }

  return paints
    ..something(
      (method, arguments) =>
          box(method, arguments, scheme.surface, settingsWindowSize) &&
          (arguments[0] as RRect).width > 150,
    )
    ..something(
      (method, arguments) =>
          box(method, arguments, scheme.surfaceContainer, const Size(196, 776)),
    )
    ..something(
      (method, arguments) => box(
        method,
        arguments,
        scheme.surfaceContainerHigh,
        const Size(460, 64),
      ),
    );
}

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  for (final computer in [true, false]) {
    testWidgets(
      computer
          ? 'a computer draws its own window in every screen drawing'
          : 'a phone or tablet keeps drawing phones',
      (tester) async {
        debugDesktopPlatformOverride = computer;
        tester.view.physicalSize = const Size(412, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final scheme = AppTheme.dark().colorScheme;
        for (final (name, height, drawing) in _drawings) {
          await _pump(tester, name, height, drawing);
          final paint = tester.renderObject(
            find
                .descendant(
                  of: find.byWidget(drawing),
                  matching: find.byType(CustomPaint),
                )
                .first,
          );
          expect(
            paint,
            computer ? _window(scheme) : isNot(_window(scheme)),
            reason: name,
          );
          expectPreviewFits(
            await previewInk(tester, find.byType(SettingsPreviewRow)),
            reason: name,
          );
        }
      },
    );
  }

  test('a window keeps its shape in any box and stands in its middle', () {
    for (final size in const [Size(360, 136), Size(120, 128), Size(800, 40)]) {
      final window = settingsWindowIn(size);
      expect(
        window.width / window.height,
        moreOrLessEquals(1.6),
        reason: '$size',
      );
      expect(window.width, lessThanOrEqualTo(size.width + 0.01));
      expect(window.height, lessThanOrEqualTo(size.height + 0.01));
      expect(window.center, size.center(Offset.zero));
    }
  });
}
