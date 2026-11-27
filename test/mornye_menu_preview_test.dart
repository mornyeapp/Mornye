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

/// The card on screen; a second, unseen copy only sizes the pair.
Finder _card() => find.byType(MornyeMenuPreview).hitTestable();

/// Opens a menu with a preview from a held item at [held]. [lifts] hears
/// whether the item is to hide, as an item that can hide would ask.
Future<void> _hold(
  WidgetTester tester, {
  required Rect held,
  Size size = const Size(390, 844),
  VoidCallback? onPreviewTap,
  List<bool>? lifts,
  bool settle = true,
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
                onLift: lifts?.add,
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
  if (settle) await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'a held item at the bottom shows above its menu, both on screen',
    (tester) async {
      // Where a mini player sits.
      await _hold(tester, held: const Rect.fromLTWH(16, 730, 358, 56));

      final preview = tester.getRect(_card());
      final menu = tester.getRect(find.byType(MornyeContextMenu));
      expect(preview.width, MornyeMenuPreview.width);
      expect(menu.width, mornyeMenuWidth);
      expect(menu.top, closeTo(preview.bottom + 10, 0.01));
      expect(preview.top, greaterThanOrEqualTo(16));
      expect(menu.bottom, lessThanOrEqualTo(844 - 16));
      // Under the middle of what was held.
      expect(menu.center.dx, closeTo(195, 0.01));
      expect(find.text('Its album').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('the preview stays where the item is while the pair fits', (
    tester,
  ) async {
    const held = Rect.fromLTWH(16, 200, 160, 200);
    await _hold(tester, held: held);

    final preview = tester.getRect(_card());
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
    await tester.tap(find.text('Held song').hitTestable());
    expect(taps, 1);
  });

  testWidgets('a short window shows the menu alone', (tester) async {
    final lifts = <bool>[];
    await _hold(
      tester,
      held: const Rect.fromLTWH(16, 300, 358, 56),
      size: const Size(844, 390),
      lifts: lifts,
    );
    expect(find.byType(MornyeMenuPreview), findsNothing);
    expect(find.byType(MornyeContextMenu), findsOneWidget);
    // With no card to stand for it, the item is never asked to hide.
    expect(lifts, isEmpty);
  });

  testWidgets('a held bar lifts into the card and lands back on itself', (
    tester,
  ) async {
    const bar = Rect.fromLTWH(16, 730, 358, 56);
    final lifts = <bool>[];
    await _hold(tester, held: bar, lifts: lifts, settle: false);
    // Hidden before the first frame, in which the card stands on the bar.
    expect(lifts, [true]);
    await tester.pump();
    Rect card() => tester.getRect(
      find.ancestor(
        of: find.byType(MornyeMenuPreview),
        matching: find.byType(FittedBox),
      ),
    );
    Rect menu() => tester.getRect(find.byType(MornyeContextMenu));
    expect(card(), bar);
    final menuSize = menu().size;

    // The card rises and grows without a jump. The menu has its full size
    // from the first frame and rides under the card, never across it.
    var last = card();
    for (var frame = 0; frame < 60; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = card();
      expect((now.top - last.top).abs(), lessThan(40), reason: 'frame $frame');
      expect(now.top, lessThanOrEqualTo(bar.top + 0.01));
      expect(menu().size, menuSize, reason: 'frame $frame');
      expect(
        menu().top,
        closeTo(now.bottom + 10, 0.01),
        reason: 'frame $frame',
      );
      last = now;
    }
    await tester.pumpAndSettle();
    final resting = card();
    expect(resting.width, MornyeMenuPreview.width);
    expect(menu().bottom, lessThanOrEqualTo(844 - 16));
    expect(tester.getRect(_card()), resting);
    expect(lifts, [true]);

    // Closing takes it back down; the bar shows again under the landing.
    await tester.tapAt(const Offset(195, 40));
    await tester.pump();
    last = card();
    var landedAt = -1;
    // A closing route takes no touches, so the card is found by its box.
    final box = find.ancestor(
      of: find.byType(MornyeMenuPreview),
      matching: find.byType(FittedBox),
    );
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (box.evaluate().isEmpty) break;
      final now = card();
      expect(now.top, greaterThanOrEqualTo(last.top - 0.01));
      if (landedAt < 0 && lifts.contains(false)) {
        landedAt = frame;
        expect(now.top, greaterThan(bar.top - 12), reason: 'lands near it');
      }
      last = now;
    }
    await tester.pumpAndSettle();
    expect(find.byType(MornyeMenuPreview), findsNothing);
    expect(lifts.first, isTrue);
    expect(lifts.last, isFalse);
    expect(landedAt, greaterThanOrEqualTo(0));
  });

  testWidgets('a card over an item that stays fades in on the item', (
    tester,
  ) async {
    const tile = Rect.fromLTWH(16, 200, 160, 200);
    await _hold(tester, held: tile, settle: false);
    await tester.pump();
    final box = find.ancestor(
      of: find.byType(MornyeMenuPreview),
      matching: find.byType(FittedBox),
    );
    // A smaller card centred on the tile, not yet opaque.
    expect(tester.getRect(box).center, tile.center);
    expect(tester.getRect(box).width, MornyeMenuPreview.width * 0.86);
    final fade = tester.widget<Opacity>(
      find.ancestor(of: box, matching: find.byType(Opacity)).first,
    );
    expect(fade.opacity, 0);
    await tester.pumpAndSettle();
  });
}
