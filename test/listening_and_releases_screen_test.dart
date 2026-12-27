import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/listening_rewind/rewind_card.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/screens/weekly_releases_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/fixed_settings.dart';

void main() {
  for (final mornye in [false, true]) {
    Widget app(Widget page) => MaterialApp(
      theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: page,
    );
    // Material phones and tablets have a page of their own.
    void onComputer() {
      if (mornye) return;
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
    }

    testWidgets(
      'listening recap shows totals and supports annual view ($mornye)',
      (tester) async {
        onComputer();
        final requested = <({int days, int year})>[];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              listeningSummaryProvider.overrideWith((ref, period) async {
                requested.add(period);
                return ListeningSummary.fromRows([
                  {
                    'day': '2026-10-01',
                    'track_key': 'one',
                    'title': 'One',
                    'artist': 'Artist',
                    'album': 'Album',
                    'milliseconds': 120000,
                    'plays': 1,
                    'artwork': '/covers/album.jpg',
                  },
                ]);
              }),
            ],
            child: app(const ListeningStatisticsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('1 play · 1 song · 1 active day'), findsOneWidget);
        // The expressive segmented group also lays out a measuring copy.
        await tester.tap(find.text('${DateTime.now().year}').first);
        await tester.pumpAndSettle();
        expect(requested.last.days, 0);
        expect(requested.last.year, DateTime.now().year);
        final artistTile = find.byWidgetPredicate(
          (widget) =>
              widget is ListTile &&
              widget.title is Text &&
              (widget.title! as Text).data == 'Artist',
        );
        // The page's own list, past a wide pane's period pills.
        await tester.scrollUntilVisible(
          artistTile,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final artistArtwork = find.descendant(
          of: artistTile,
          matching: find.byType(PlayerArtwork),
        );
        expect(artistArtwork, findsOneWidget);
        expect(
          tester.widget<PlayerArtwork>(artistArtwork).artUri,
          '/covers/album.jpg',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a period with no listening shows no empty top lists ($mornye)',
      (tester) async {
        onComputer();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              listeningSummaryProvider.overrideWith(
                (ref, period) async => const ListeningSummary(),
              ),
            ],
            child: app(const ListeningStatisticsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Play music with the built-in player'),
          findsOneWidget,
        );
        expect(find.text('Top artists'), findsNothing);
        expect(find.text('Top songs'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a period with no listening says when recording is off ($mornye)',
      (tester) async {
        onComputer();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(
                () => FixedSettingsNotifier(
                  const AppSettings(listeningStatisticsEnabled: false),
                ),
              ),
              listeningSummaryProvider.overrideWith(
                (ref, period) async => const ListeningSummary(),
              ),
            ],
            child: app(const ListeningStatisticsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Record listening is off'), findsOneWidget);
        expect(
          find.textContaining('Play music with the built-in player'),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'listening recap shows network covers and none for broken ones ($mornye)',
      (tester) async {
        onComputer();
        const cover = 'network://nas/Album/cover.jpg';
        Map<String, Object?> row(String key, String artwork, int minutes) => {
          'day': '2026-10-01',
          'track_key': key,
          'title': key,
          'artist': key,
          'album': 'Album',
          'milliseconds': minutes * 60000,
          'plays': 1,
          'artwork': artwork,
        };
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              listeningSummaryProvider.overrideWith(
                (ref, period) async => ListeningSummary.fromRows([
                  row('Network', cover, 3),
                  row('Old', 'http://127.0.0.1:41234/7f3a', 2),
                ]),
              ),
            ],
            child: app(const ListeningStatisticsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        Finder tile(String title, {required bool artist}) =>
            find.byWidgetPredicate(
              (widget) =>
                  widget is ListTile &&
                  widget.title is Text &&
                  (widget.title! as Text).data == title &&
                  (widget.trailing == null) == artist,
            );
        Finder artwork(Finder tile) =>
            find.descendant(of: tile, matching: find.byType(PlayerArtwork));
        for (final (title, artist, expected) in [
          ('Network', true, cover),
          ('Old', true, null),
          ('Network', false, cover),
          ('Old', false, null),
        ]) {
          final row = tile(title, artist: artist);
          await tester.scrollUntilVisible(
            row,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          if (artist && expected == null) {
            expect(artwork(row), findsNothing);
          } else {
            expect(tester.widget<PlayerArtwork>(artwork(row)).artUri, expected);
          }
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'new releases supports week/month and explains incomplete providers ($mornye)',
      (tester) async {
        final now = DateTime.now();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              weeklyReleasesProvider.overrideWith(
                (ref, refresh) async => WeeklyReleaseFeed(
                  [
                    for (final days in [1, 10])
                      WeeklyRelease(
                        id: '$days',
                        name: 'Release $days',
                        artist: 'Artist',
                        providerId: 'provider-a',
                        date: now.subtract(Duration(days: days)),
                      ),
                  ],
                  unavailableArtists: ['Other Artist'],
                ),
              ),
            ],
            child: app(const WeeklyReleasesScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Release 1'), findsOneWidget);
        expect(find.text('Release 10'), findsNothing);
        // The expressive segmented group also lays out a measuring copy.
        await tester.tap(find.text('30 days').first);
        await tester.pumpAndSettle();
        expect(find.text('Release 10'), findsOneWidget);
        expect(find.textContaining('Other Artist'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'new releases without favorite artists says how to add one ($mornye)',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              weeklyReleasesProvider.overrideWith(
                (ref, refresh) async => const WeeklyReleaseFeed([]),
              ),
              libraryCollectionsProvider.overrideWith(_NoFavorites.new),
            ],
            child: app(const WeeklyReleasesScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('No favorite artists yet'), findsOneWidget);
        expect(find.textContaining('Tap the heart'), findsOneWidget);
        expect(find.textContaining('try a longer period'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('new releases stay on the page through a refresh ($mornye)', (
      tester,
    ) async {
      var fail = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            weeklyReleasesProvider.overrideWith((ref, refresh) async {
              await Future<void>.delayed(const Duration(milliseconds: 100));
              if (refresh && fail) throw StateError('offline');
              return WeeklyReleaseFeed([
                WeeklyRelease(
                  id: 'one',
                  name: 'Example Release',
                  artist: 'Example Artist',
                  providerId: 'provider-a',
                  date: DateTime.now(),
                ),
              ]);
            }),
          ],
          child: app(const WeeklyReleasesScreen()),
        ),
      );
      await tester.pump();
      // A load this short shows no mark in the Material style.
      if (!mornye) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          tester
              .widget<SliverFadeTransition>(
                find
                    .ancestor(
                      of: find.byType(AppLoadingIndicator),
                      matching: find.byType(SliverFadeTransition),
                    )
                    .first,
              )
              .opacity
              .value,
          0,
        );
      }
      await tester.pumpAndSettle();
      final release = find.text('Example Release');
      expect(release, findsOneWidget);
      for (fail in [false, true]) {
        final done = tester
            .widget<AppRefreshIndicator>(find.byType(AppRefreshIndicator))
            .onRefresh();
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(release, findsOneWidget);
          expect(find.byType(AppLoadingIndicator), findsNothing);
        }
        await done;
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a failed check on desktop asks for Retry, not a pull', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          weeklyReleasesProvider.overrideWith(
            (ref, refresh) async => throw StateError('offline'),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WeeklyReleasesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Said as the failure row's plain title.
    expect(find.text('Could not check new releases'), findsOneWidget);
    expect(find.textContaining('Pull to refresh'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a Material computer shows the totals, pills and the two '
      'ranked lists side by side', (tester) async {
    const size = Size(1200, 900);
    debugDesktopPlatformOverride = true;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      debugDesktopPlatformOverride = null;
      tester.view.reset();
    });
    final days = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          listeningSummaryProvider.overrideWith((ref, period) async {
            days.add(period.days);
            return ListeningSummary.fromRows([
              {
                'day': '2026-10-01',
                'track_key': 'one',
                'title': 'One',
                'artist': 'Artist',
                'album': 'Album',
                'milliseconds': 120000,
                'plays': 1,
              },
            ]);
          }),
        ],
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ListeningStatisticsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Without a story there is no Rewind.
    expect(find.text('Rewind'), findsNothing);
    // The total leads on the quiet fill; the rows below repeat the minutes.
    final total = find.text('2 min').first;
    final colors = Theme.of(tester.element(total)).colorScheme;
    expect(
      find.ancestor(
        of: total,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AppContentCard &&
              widget.color == colors.primaryContainer,
        ),
      ),
      findsNothing,
    );
    expect(tester.widget<Text>(total).style?.color, colors.primary);
    // The period is pills sized to their labels, at the start.
    expect(find.byType(LibraryPill), findsNWidgets(3));
    final week = find.byKey(const ValueKey('listening-period-7'));
    final month = find.byKey(const ValueKey('listening-period-30'));
    expect(tester.widget<LibraryPill>(week).selected, isTrue);
    expect(tester.getSize(week).width, lessThan(size.width / 3));
    await tester.tap(month);
    await tester.pumpAndSettle();
    expect(tester.widget<LibraryPill>(month).selected, isTrue);
    expect(days.last, 30);
    // Top artists and Top songs stand side by side.
    final artists = tester.getTopLeft(find.text('Top artists'));
    final tracks = tester.getTopLeft(find.text('Top songs'));
    expect(tracks.dy, artists.dy);
    expect(tracks.dx, greaterThan(artists.dx + 300));
    expect(tester.takeException(), isNull);
  });

  for (final state in ['loading', 'failed', 'empty', 'loaded']) {
    testWidgets('a wide Material window keeps the $state statistics on the '
        'edges of the switch group', (tester) async {
      debugDesktopPlatformOverride = true;
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        tester.view.reset();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            listeningRewindPeriodsProvider.overrideWith(
              (ref) async => ListeningRewindPeriod.values,
            ),
            listeningRewindCoversProvider.overrideWith(
              (ref, period) async => [],
            ),
            listeningSummaryProvider.overrideWith((ref, period) async {
              switch (state) {
                case 'loading':
                  return Completer<ListeningSummary>().future;
                case 'failed':
                  throw StateError('offline');
                case 'empty':
                  return ListeningSummary.fromRows(const []);
              }
              return ListeningSummary.fromRows([
                {
                  'day': '2026-10-01',
                  'track_key': 'one',
                  'title': 'One',
                  'artist': 'Artist',
                  'album': 'Album',
                  'milliseconds': 120000,
                  'plays': 1,
                },
              ]);
            }),
          ],
          child: MaterialApp(
            theme: ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ListeningStatisticsScreen(),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      Rect surface(Finder of, Type type) => tester.getRect(
        find.ancestor(of: of, matching: find.byType(type)).first,
      );
      // The page already centers its content, so the group sits on the
      // same edges as the cards, pills and rows below it.
      final group = surface(find.text('Record listening'), Material);
      void spans(Rect rect) =>
          expect((rect.left, rect.right), (group.left, group.right));
      expect(group.left, 96);
      expect(find.text('Rewind'), findsOneWidget);
      spans(
        tester
            .getRect(find.byType(RewindCard).first)
            .expandToInclude(tester.getRect(find.byType(RewindCard).last)),
      );
      expect(
        tester
            .getRect(
              find.descendant(
                of: find.byKey(const ValueKey('listening-period-7')),
                matching: find.byType(ExpressivePressable),
              ),
            )
            .left,
        group.left,
      );
      switch (state) {
        case 'loading':
          spans(surface(find.byType(SkeletonBox).first, DecoratedBox));
        case 'failed':
          spans(
            tester.getRect(
              find
                  .descendant(
                    of: find.byType(ErrorCard),
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            ),
          );
        case 'empty':
          spans(surface(find.text('0 min'), DecoratedBox));
        case 'loaded':
          spans(surface(find.text('2 min').first, DecoratedBox));
          spans(surface(find.text('Oct 1'), Material));
          expect(
            tester.getTopLeft(find.text('Recent listening days · minutes')).dx,
            group.left + 16,
          );
          // The two ranked lists share the group's width.
          expect(surface(find.text('Artist').first, Material).left, group.left);
          expect(surface(find.text('One'), Material).right, group.right);
          expect(
            tester.getTopLeft(find.text('Top artists')).dx,
            group.left + 16,
          );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Mornye phone starts the loading headings where the figures '
      'put them', (tester) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final summary = Completer<ListeningSummary>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          listeningSummaryProvider.overrideWith(
            (ref, period) => summary.future,
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ListeningStatisticsScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // Short enough to show where it sits in a phone's width.
    final heading = find.text('Top artists');
    expect(find.byType(SkeletonBox), findsWidgets);
    final loading = tester.getTopLeft(heading).dx;
    summary.complete(
      ListeningSummary.fromRows([
        {
          'day': '2026-10-01',
          'track_key': 'one',
          'title': 'One',
          'artist': 'Artist',
          'album': 'Album',
          'milliseconds': 120000,
          'plays': 1,
        },
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SkeletonBox), findsNothing);
    await tester.scrollUntilVisible(
      heading,
      300,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
    expect(loading, tester.getTopLeft(heading).dx);
    expect(loading, 32);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material tablet keeps the failure row on the switch '
      'group\'s edges', (tester) async {
    tester.view.physicalSize = const Size(800, 1280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          listeningChartProvider.overrideWith(
            (ref, window) async => throw StateError('offline'),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ListeningStatisticsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The tonal row has no margin of its own, so it lines up with the
    // group below it; a margin on it would pull it inside.
    final group = tester.getRect(
      find
          .ancestor(
            of: find.text('Record listening'),
            matching: find.byType(Material),
          )
          .first,
    );
    final row = tester.getRect(
      find
          .descendant(
            of: find.byType(ErrorCard),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(row.bottom, lessThan(group.top));
    expect((row.left, row.right), (group.left, group.right));
    expect(tester.takeException(), isNull);
  });

  _desktopReleaseTests();
}

void _desktopReleaseTests() {
  Future<void> pump(
    WidgetTester tester, {
    required bool mornye,
    required FutureOr<WeeklyReleaseFeed> Function() feed,
    int days = 30,
  }) async {
    debugDesktopPlatformOverride = true;
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      debugDesktopPlatformOverride = null;
      tester.view.reset();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          weeklyReleasesProvider.overrideWith((ref, refresh) async => feed()),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WeeklyReleasesScreen(days: days),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  WeeklyReleaseFeed feed() {
    final now = DateTime.now();
    // English weeks start on Sunday; two releases share last week.
    final sunday = DateTime(now.year, now.month, now.day - now.weekday % 7);
    return WeeklyReleaseFeed([
      for (final (name, days) in [('a', 0), ('b', 6), ('c', 7), ('d', 14)])
        WeeklyRelease(
          id: name,
          name: 'Release $name',
          artist: 'Artist',
          providerId: 'provider-a',
          date: DateTime(sunday.year, sunday.month, sunday.day - days),
        ),
    ]);
  }

  testWidgets('desktop releases are Library album tiles grouped by week', (
    tester,
  ) async {
    await pump(tester, mornye: true, feed: feed);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(DesktopAlbumTile), findsNWidgets(4));
    // Three different weeks, each under its own 15 pt heading.
    expect(find.byType(RadioSectionHeading), findsNWidgets(3));
    final tile = tester.getSize(
      find.ancestor(
        of: find.text('Release a'),
        matching: find.byType(DesktopAlbumTile),
      ),
    );
    expect(tile.width, inInclusiveRange(195, 215));
    final title = tester.widget<Text>(find.text('Release a'));
    expect(title.style?.fontSize, 13);
    expect(find.byType(Card), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop releases keep the week and month switch', (
    tester,
  ) async {
    await pump(tester, mornye: true, feed: feed, days: 7);
    expect(find.text('Release a'), findsOneWidget);
    expect(find.text('Release d'), findsNothing);
    await tester.tap(find.text('30 days'));
    await tester.pumpAndSettle();
    expect(find.text('Release d'), findsOneWidget);
  });

  testWidgets('desktop releases say a failure in a gray line with Retry', (
    tester,
  ) async {
    await pump(tester, mornye: true, feed: () => throw StateError('offline'));
    expect(find.byType(ErrorCard), findsNothing);
    expect(find.text('Could not check new releases.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Material on a computer keeps the release list', (tester) async {
    await pump(tester, mornye: false, feed: feed);
    expect(find.byType(DesktopAlbumTile), findsNothing);
    expect(find.byType(ListTile), findsWidgets);
  });

  testWidgets('a Material phone boxes releases with the artist and date on '
      'one line', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final date = DateTime.now().subtract(const Duration(days: 1));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          weeklyReleasesProvider.overrideWith(
            (ref, refresh) async => WeeklyReleaseFeed([
              for (final n in [1, 2])
                WeeklyRelease(
                  id: '$n',
                  name: 'Release $n',
                  artist: 'Artist',
                  providerId: 'provider-a',
                  date: date,
                ),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WeeklyReleasesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    final rows = tester.widgetList<TrackCard>(find.byType(TrackCard));
    expect(rows, hasLength(2));
    expect(rows.map((row) => row.style), everyElement(TrackCardStyle.filled));
    expect(find.textContaining('Artist · '), findsNWidgets(2));
    // The note sits under the title's 24.
    expect(tester.getTopLeft(find.textContaining('Recent albums')).dx, 24);
    expect(tester.takeException(), isNull);
  });
}

class _NoFavorites extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}
