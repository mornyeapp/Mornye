import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/mornye_chrome.dart';

import 'support/tooltip_finder.dart';

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> pumpHeader(
    WidgetTester tester, {
    required List<String> log,
    required bool desktop,
    bool showTitle = false,
  }) async {
    debugDesktopPlatformOverride = desktop;
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                MornyeArtistHeader(
                  name: 'Artist',
                  showTitle: showTitle,
                  artwork: const ColoredBox(color: Colors.grey),
                  actions: const [],
                  toolbarActions: [
                    HeaderCircleButton(
                      icon: CupertinoIcons.square_arrow_up,
                      tooltip: 'Share',
                      onPressed: () => log.add('share'),
                    ),
                    HeaderMoreButton(
                      groups: () => [
                        [
                          ContextMenuAction(
                            icon: CupertinoIcons.star,
                            label: 'Favorite',
                            onSelected: () => log.add('favorite'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the glass over an artist reads the page once', (tester) async {
    debugDesktopPlatformOverride = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MornyeArtistSurface(
              imageSource: null,
              child: CustomScrollView(
                slivers: [
                  MornyeArtistHeader(
                    name: 'Artist',
                    showTitle: false,
                    artwork: const ColoredBox(color: Colors.grey),
                    actions: const [Text('Shuffle')],
                    toolbarActions: [
                      HeaderCircleButton(
                        icon: CupertinoIcons.square_arrow_up,
                        tooltip: 'Share',
                        onPressed: () {},
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    BackdropKey? keyOf(Finder glass) =>
        BackdropGroup.of(tester.element(glass))?.backdropKey;
    Object? groupOf(Finder glass) => tester
        .element(glass)
        .findAncestorWidgetOfExactType<GlassBackdropGroup>();
    final back = findByTooltip('Back');
    final share = find.byType(MornyeActionCapsule);
    expect(keyOf(back), isNotNull);
    expect(keyOf(back), same(keyOf(share)));
    expect(groupOf(back), isNotNull);
    expect(groupOf(back), same(groupOf(share)));
    // The toolbar scrolls over these and must see them.
    final action = find.text('Shuffle');
    expect(keyOf(action), isNot(same(keyOf(back))));
    expect(groupOf(action), isNot(same(groupOf(back))));
  });

  for (final desktop in [true, false]) {
    final platform = desktop ? 'desktop' : 'mobile';

    testWidgets('$platform toolbar title follows the platform', (tester) async {
      await pumpHeader(tester, log: [], desktop: desktop, showTitle: true);
      // The hero always names the artist; only the phone repeats it above.
      expect(find.text('Artist'), findsNWidgets(desktop ? 1 : 2));
    });

    testWidgets('$platform groups Share and More at the trailing edge', (
      tester,
    ) async {
      final log = <String>[];
      await pumpHeader(tester, log: log, desktop: desktop);

      final capsule = find.byType(MornyeActionCapsule);
      final bounds = tester.getRect(
        find.descendant(of: capsule, matching: find.byType(MornyeGlass)),
      );
      expect(bounds.right, 900 - (desktop ? 8 : 12));
      // Level with the round back button.
      final back = tester.getRect(findByTooltip('Back'));
      expect(bounds.center.dy, back.center.dy);
      expect(bounds.height, 44);
      if (desktop) expect(back.left, 8);
      final share = tester.getRect(findByTooltip('Share'));
      final more = tester.getRect(
        findByTooltip(
          MaterialLocalizations.of(tester.element(capsule)).showMenuTooltip,
        ),
      );
      expect(share.right, lessThanOrEqualTo(more.left));

      await tester.tap(findByTooltip('Share'));
      await tester.pumpAndSettle();
      expect(log, ['share']);

      await tester.tapAt(more.center);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorite'));
      await tester.pumpAndSettle();
      expect(log, ['share', 'favorite']);
    });
  }

  testWidgets('selection mode leaves the toolbar empty', (tester) async {
    debugDesktopPlatformOverride = false;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          home: const Scaffold(
            body: CustomScrollView(
              slivers: [
                MornyeArtistHeader(
                  name: 'Artist',
                  showTitle: false,
                  artwork: ColoredBox(color: Colors.grey),
                  actions: [],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byType(MornyeActionCapsule), findsNothing);
  });
}
