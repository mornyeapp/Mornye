import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/screens/favorite_artists_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/tooltip_finder.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      Extension.fromJson({
        'id': 'example-provider',
        'name': 'example-provider',
        'display_name': 'Example Provider',
        'enabled': true,
      }),
    ],
  );
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    favoriteArtists: [
      CollectionArtistEntry(
        key: 'example-provider:installed',
        artistId: 'installed',
        providerId: 'example-provider',
        name: 'Installed Artist',
        addedAt: DateTime(2026),
      ),
      CollectionArtistEntry(
        key: 'removed-provider:missing',
        artistId: 'missing',
        providerId: 'removed-provider',
        name: 'Missing Artist',
        addedAt: DateTime(2026),
      ),
    ],
  );
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets('favorite artists name their extension '
        '(Mornye=$mornye)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            extensionProvider.overrideWith(_Extensions.new),
            libraryCollectionsProvider.overrideWith(_Collections.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const FavoriteArtistsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Example Provider'), findsOneWidget);
      expect(find.text('example-provider'), findsNothing);
      // An extension no longer installed keeps its id.
      expect(find.text('removed-provider'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material phone boxes the artists as one run under New '
      'releases', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(_Extensions.new),
          libraryCollectionsProvider.overrideWith(_Collections.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FavoriteArtistsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ListTile), findsNothing);
    final rows = tester.widgetList<TrackCard>(find.byType(TrackCard)).toList();
    expect(rows, hasLength(2));
    expect(rows.map((row) => row.style), everyElement(TrackCardStyle.filled));
    // New releases is one short row above the run.
    expect(find.text('New releases'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('New releases')).dy,
      lessThan(tester.getTopLeft(find.text('Installed Artist')).dy),
    );
    expect(findByTooltip('Remove from Favorite Artists'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye computer sets favorites as round photos in a grid', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(_Extensions.new),
          libraryCollectionsProvider.overrideWith(_Collections.new),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FavoriteArtistsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(ClipOval), findsNWidgets(2));
    final name = tester.widget<Text>(find.text('Installed Artist'));
    expect(name.style?.fontSize, 13);
    expect(find.text('Example Provider'), findsOneWidget);
    expect(find.text('removed-provider'), findsOneWidget);
    expect(find.text('New releases'), findsOneWidget);
    // Removing stays reachable from the pointer's star.
    expect(find.byTooltip('Remove from Favorite Artists'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(ClipOval).first));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove from Favorite Artists'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
