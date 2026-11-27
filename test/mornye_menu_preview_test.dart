import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

/// Opens a menu with a preview from a held item at [held].
Future<void> _hold(
  WidgetTester tester, {
  required Rect held,
  Size size = const Size(390, 844),
  VoidCallback? onPreviewTap,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        lowEndDeviceProvider.overrideWithValue(false),
        backdropBlurEnabledProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMornyeContextMenu<void>(
                context: context,
                anchor: held,
                preview: MornyeMenuPreview(
                  cover: const ColoredBox(color: Colors.teal),
                  title: 'Held song',
                  subtitle: 'Its artist',
                  caption: 'Its album',
                  onTap: onPreviewTap,
                ),
                builder: (menuContext) => MornyeContextMenu(
                  groups: [
                    [
                      for (final label in ['One', 'Two', 'Three'])
                        MornyeMenuAction(
                          icon: null,
                          label: label,
                          onPressed: () => Navigator.pop(menuContext),
                        ),
                    ],
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'a held item at the bottom shows above its menu, both on screen',
    (tester) async {
      // Where a mini player sits.
      await _hold(tester, held: const Rect.fromLTWH(16, 730, 358, 56));

      final preview = tester.getRect(find.byType(MornyeMenuPreview));
      final menu = tester.getRect(find.byType(MornyeContextMenu));
      expect(preview.width, MornyeMenuPreview.width);
      expect(menu.width, mornyeMenuWidth);
      expect(menu.top, closeTo(preview.bottom + 10, 0.01));
      expect(preview.top, greaterThanOrEqualTo(16));
      expect(menu.bottom, lessThanOrEqualTo(844 - 16));
      // Under the middle of what was held.
      expect(menu.center.dx, closeTo(195, 0.01));
      expect(find.text('Its album'), findsOneWidget);
    },
  );

  testWidgets('the preview stays where the item is while the pair fits', (
    tester,
  ) async {
    const held = Rect.fromLTWH(16, 200, 160, 200);
    await _hold(tester, held: held);

    final preview = tester.getRect(find.byType(MornyeMenuPreview));
    final menu = tester.getRect(find.byType(MornyeContextMenu));
    expect(preview.center.dy, closeTo(held.center.dy, 0.01));
    // An item on the left keeps its menu on the left, inside the preview.
    expect(preview.left, 16);
    expect(menu.left, 16);
  });

  testWidgets('a tap on the preview is the caller\'s to answer', (
    tester,
  ) async {
    var taps = 0;
    await _hold(
      tester,
      held: const Rect.fromLTWH(16, 730, 358, 56),
      onPreviewTap: () => taps++,
    );
    await tester.tap(find.text('Held song'));
    expect(taps, 1);
  });

  testWidgets('a short window shows the menu alone', (tester) async {
    await _hold(
      tester,
      held: const Rect.fromLTWH(16, 300, 358, 56),
      size: const Size(844, 390),
    );
    expect(find.byType(MornyeMenuPreview), findsNothing);
    expect(find.byType(MornyeContextMenu), findsOneWidget);
  });
}
