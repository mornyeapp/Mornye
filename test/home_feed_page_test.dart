import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/home_feed/feed_button.dart';
import 'package:mornye/widgets/home_feed/feed_mosaic.dart';
import 'package:mornye/widgets/home_feed/feed_opening.dart';
import 'package:mornye/widgets/home_feed/feed_page.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_sections.dart';
import 'package:mornye/widgets/home_feed/feed_shelves.dart';
import 'package:mornye/widgets/home_feed/feed_skeleton.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';
import 'package:mornye/widgets/home_feed/feed_wall.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/search_results_fixture.dart';
import 'support/tooltip_finder.dart';

Map<String, dynamic> _entry(String type, String name, {String? color}) => {
  'id': '$type-$name',
  'uri': '',
  'type': type,
  'name': name,
  'artists': type == 'artist' ? '' : 'By $name',
  'provider_id': 'example-a',
  'color': ?color,
};

Map<String, dynamic> _section(
  String title,
  String type,
  int count, {
  Map<String, dynamic> more = const {},
}) => {
  'uri': title,
  'title': title,
  'items': [for (var i = 1; i <= count; i++) _entry(type, '$title $i')],
  ...more,
};

ExploreSection _read(Map<String, dynamic> json) =>
    ExploreSection.fromJson(json);

ExploreSection _pictured(String title, String type, int count) {
  final json = _section(title, type, count);
  for (final item in json['items'] as List) {
    (item as Map)['cover_url'] = 'https://example.com/${item['id']}.jpg';
  }
  return _read(json);
}

final _songs = _section('Songs', 'track', 12, more: {'layout': 'quick-picks'});
final _chart = _section(
  'Chart',
  'track',
  9,
  more: {'layout': 'quick-picks', 'ranked': true, 'more': 'chart-page'},
);
final _moods = {
  'uri': 'moods',
  'title': 'Moods',
  'layout': 'moods',
  'items': [
    for (var i = 1; i <= 12; i++)
      _entry('category', 'Mood $i', color: '#3060a0'),
  ],
};

class _Feed extends ExploreNotifier {
  _Feed(this.sections);

  final List<ExploreSection> sections;
  static int reads = 0;

  @override
  ExploreState build() => ExploreState(
    sections: sections,
    providerId: 'example-a',
    lastFetched: sections.isEmpty ? null : DateTime(2026),
    isLoading: sections.isEmpty,
  );

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async => reads++;
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<DownloadHistoryItem?> findExistingTrackAsync(
    HistoryLookupRequest request,
  ) async => null;
}

class _Recents extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Queue extends DownloadQueueNotifier {
  final added = <Track>[];

  @override
  DownloadQueueState build() => DownloadQueueState();

  @override
  String addToQueue(
    Track track,
    String service, {
    String? qualityOverride,
    String? playlistName,
    int? playlistPosition,
    bool keepBoth = false,
  }) {
    added.add(track);
    return track.id;
  }

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) => added.addAll(tracks);

  void put(Track track, DownloadStatus status, double progress) =>
      state = state.copyWith(
        items: [
          DownloadItem(
            id: 'download-${track.id}',
            track: track,
            service: 'example-a',
            createdAt: DateTime(2026),
            status: status,
            progress: progress,
          ),
        ],
      );
}

class _Extensions extends ExtensionNotifier {
  _Extensions(this.count);

  final int count;

  @override
  ExtensionState build() => ExtensionState(
    isInitialized: true,
    extensions: [
      for (final (id, name) in const [
        ('example-a', 'Example A'),
        ('example-b', 'Example B'),
      ].take(count))
        Extension(
          id: id,
          name: id,
          displayName: name,
          version: '1.0.0',
          description: '',
          enabled: true,
          status: 'loaded',
          hasMetadataProvider: true,
          hasDownloadProvider: true,
          capabilities: const {'homeFeed': true},
          searchBehavior: const SearchBehavior(enabled: true),
        ),
    ],
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  List<ExploreSection> sections, {
  Size size = const Size(393, 852),
  bool mornye = false,
  bool directional = false,
  int extensions = 1,
  bool covers = false,
  _Queue? queue,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  _Feed.reads = 0;
  const home = Scaffold(body: HomeTab(mode: HomeTabMode.search));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            AppSettings(
              searchProvider: 'example-a',
              defaultService: 'example-a',
              askQualityBeforeDownload: false,
              hasSearchedBefore: true,
              coverSearch: covers,
            ),
          ),
        ),
        extensionProvider.overrideWith(() => _Extensions(extensions)),
        exploreProvider.overrideWith(() => _Feed(sections)),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => <String>{},
        ),
        downloadQueueProvider.overrideWith(() => queue ?? _Queue()),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        recentAccessProvider.overrideWith(_Recents.new),
        trackProvider.overrideWith(SearchFixtureResults.new),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: directional
            ? Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(navigationMode: NavigationMode.directional),
                  child: home,
                ),
              )
            : home,
      ),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byType(HomeTab)));
}

/// Lets the isolate that reads a feed answer, and everything move into place.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// Waits until the covers that never came are given up.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 12));
}

/// Answers the extension's home feed and keeps the options it was sent.
List<Map<String, dynamic>> _answerFeed(
  WidgetTester tester,
  Map<String, dynamic> Function(String? section) answer,
) {
  const channel = MethodChannel('com.zarz.mornye/backend');
  final sent = <Map<String, dynamic>>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method != 'getExtensionHomeFeed') return null;
    final options =
        jsonDecode((call.arguments as Map)['options'] as String)
            as Map<String, dynamic>;
    sent.add(options);
    return jsonEncode(answer(options['section'] as String?));
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return sent;
}

/// Scrolls the page behind a heading until [target] is built.
Future<void> _reach(WidgetTester tester, Finder target) =>
    tester.scrollUntilVisible(
      target,
      300,
      maxScrolls: 80,
      scrollable: find
          .descendant(
            of: find.byType(FeedPage),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    );

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  test('what an extension says of a section survives the cache', () {
    final chart = ExploreSection.fromJson(
      jsonDecode(jsonEncode(_read({..._chart, 'total': 50}).toJson()))
          as Map<String, dynamic>,
    );
    expect((chart.isRanked, chart.more, chart.total), (true, 'chart-page', 50));
    final moods = ExploreSection.fromJson(
      jsonDecode(jsonEncode(_read(_moods).toJson())) as Map<String, dynamic>,
    );
    expect(moods.isMoods, isTrue);
    expect(moods.items.first.color, 0xff3060a0);
    expect(
      ExploreItem.fromJson(_entry('album', 'Odd', color: 'red')).color,
      isNull,
    );
  });

  test('each kind of section takes its form', () {
    final plan = FeedPlan.of([
      _read(_songs),
      _read(_section('People', 'artist', 4)),
      _read(_section('Records', 'album', 6)),
      _read(_section('More records', 'album', 6)),
      _read(_section('Lists', 'playlist', 6)),
      _read(_moods),
      _read(_section('Nothing', 'album', 0)),
    ]);
    // Nothing has a picture, so nothing opens the page.
    expect(plan.opening, isEmpty);
    expect(
      [for (final block in plan.blocks) block.form],
      [
        FeedForm.songs,
        FeedForm.artists,
        FeedForm.records,
        FeedForm.covers,
        FeedForm.lists,
        FeedForm.moods,
      ],
    );
  });

  test('a page opens with its featured pictures, else one of each section', () {
    final songs = _pictured('Songs', 'track', 5);
    final albums = _pictured('Albums', 'album', 5);
    final own = FeedPlan.of([songs, albums, _read(_moods)]);
    expect(
      [for (final picture in own.opening) (picture.heading, picture.item.name)],
      [('Songs', 'Songs 1'), ('Albums', 'Albums 1')],
    );
    expect(own.blocks, hasLength(3));

    final featured = ExploreSection(
      uri: 'featured',
      title: 'New',
      items: albums.items,
      isFeatured: true,
    );
    final led = FeedPlan.of([songs, featured]);
    expect(led.opening, hasLength(5));
    expect(led.blocks.single.section, songs);
  });

  test('an entry that is sent twice shows once', () {
    final song = ExploreItem.fromJson(_entry('track', 'Twice'));
    final block = FeedBlock(
      ExploreSection(uri: '', title: 'Songs', items: [song, song]),
      FeedForm.songs,
    );
    expect(block.items, [song]);
  });

  test('a mosaic holds every entry once', () {
    for (var columns = 3; columns <= 9; columns++) {
      for (var count = 0; count <= 60; count++) {
        final bands = MosaicBand.layOut(count, columns);
        var next = 0;
        for (final band in bands) {
          expect(band.start, next);
          expect(band.count, greaterThan(0));
          final large = band.large;
          expect(
            band.count,
            lessThanOrEqualTo(large == null ? columns : columns * 2 - 3),
          );
          if (large != null) {
            expect(large, inInclusiveRange(0, columns - 2));
          }
          next += band.count;
        }
        expect(next, count, reason: '$count in $columns columns');
      }
    }
    // The large ones change sides, with a quiet row between them on a phone.
    expect(MosaicBand.layOut(12, 3), const [
      MosaicBand(0, 3, large: 0),
      MosaicBand(3, 3),
      MosaicBand(6, 3, large: 1),
      MosaicBand(9, 3),
    ]);
  });

  test('words read on the colour of any picture', () {
    for (final color in const [
      Color(0xffffffff),
      Color(0xff000000),
      Color(0xff808080),
      Color(0xffc800ff),
      Color(0xff10e040),
      Color(0xfff0d000),
      Color(0xffb02030),
      Color(0xff2060ff),
    ]) {
      final tone = FeedTone.of(color);
      expect(
        _contrast(Color.alphaBlend(tone.quiet, tone.fill), tone.fill),
        greaterThan(4.5),
        reason: 'words on $color',
      );
      expect(
        _contrast(tone.onButton, tone.button),
        greaterThan(4.5),
        reason: 'the button on $color',
      );
    }
  });

  testWidgets('a song downloads in its row, and its number is a chart', (
    tester,
  ) async {
    final queue = _Queue();
    await _pump(tester, [_read(_chart)], queue: queue);
    expect(find.byType(FeedLeadSong), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    final row = find.ancestor(
      of: find.text('Chart 2'),
      matching: find.byType(FeedSongRow),
    );
    await tester.tap(
      find.descendant(of: row, matching: findByTooltip('Download')),
    );
    await _settle(tester);
    expect(queue.added.single.name, 'Chart 2');
    // The row says so itself.
    expect(find.byType(SnackBar), findsNothing);

    queue.put(queue.added.single, DownloadStatus.downloading, 0.4);
    await _settle(tester);
    final fill = find.descendant(of: row, matching: find.byType(SleeveFill));
    expect(tester.widget<SleeveFill>(fill).value, 0.4);
    expect(
      find.descendant(of: row, matching: findByTooltip('Cancel download')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a section opens as one page and gets its whole list', (
    tester,
  ) async {
    final sent = _answerFeed(
      tester,
      (section) => {
        'success': true,
        'sections': [_section('Chart', 'track', 30)],
      },
    );
    await _pump(tester, [_read(_chart)]);
    await tester.tap(findByTooltip('Show all: Chart'));
    await _settle(tester);
    expect(find.byType(FeedPage), findsOneWidget);
    expect(sent.single, {
      'layouts': ['moods'],
      'section': 'chart-page',
    });
    await tester.scrollUntilVisible(
      find.text('Chart 30'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(FeedPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('30'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a list that cannot be read keeps what there was', (
    tester,
  ) async {
    var works = false;
    _answerFeed(
      tester,
      (section) => works
          ? {
              'success': true,
              'sections': [_section('Chart', 'track', 30)],
            }
          : {'success': false, 'error': 'gone', 'sections': <Object>[]},
    );
    await _pump(tester, [_read(_chart)], size: const Size(393, 1400));
    await tester.tap(findByTooltip('Show all: Chart'));
    await _settle(tester);
    final page = find.byType(FeedPage);
    expect(
      find.descendant(of: page, matching: find.text('Chart 9')),
      findsOneWidget,
    );
    works = true;
    await tester.tap(find.descendant(of: page, matching: find.text('Retry')));
    await _settle(tester);
    expect(
      find.descendant(of: page, matching: find.text('Chart 10')),
      findsOneWidget,
    );
  });

  testWidgets('a mood opens the sections behind it', (tester) async {
    final sent = _answerFeed(
      tester,
      (section) => {
        'success': true,
        'sections': [
          _section('For a quiet hour', 'playlist', 6),
          _section('Slow songs', 'track', 6),
        ],
      },
    );
    await _pump(tester, [_read(_moods)]);
    // Eight tiles on a phone; the last leads to all of them.
    expect(find.text('Mood 7'), findsOneWidget);
    expect(find.text('Mood 8'), findsNothing);
    await tester.tap(find.text('Mood 3'));
    await tester.pump();
    await tester.pump();
    // Its page waits as the shelves it will have, not as an opening.
    expect(
      tester.widget<FeedSkeleton>(find.byType(FeedSkeleton)).opens,
      isFalse,
    );
    expect(tester.takeException(), isNull);
    await _settle(tester);
    expect(find.byType(FeedSkeleton), findsNothing);
    expect(sent.single['section'], 'category-Mood 3');
    // It has shapes in the mood's own colour before any cover is there.
    expect(find.byType(FeedWall), findsOneWidget);
    expect(find.byType(FeedOpening), findsNothing);
    expect(find.text('For a quiet hour'), findsOneWidget);
    expect(find.byType(FeedPoster), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final (name, section, first) in [
    ('songs', _read(_chart), 'Chart 1'),
    ('records', _pictured('Records', 'album', 9), 'Records 1'),
    ('playlists', _read(_section('Lists', 'playlist', 9)), 'Lists 1'),
    ('people', _pictured('People', 'artist', 9), 'People 1'),
  ]) {
    testWidgets('$name turn into their tiles on the way', (tester) async {
      await _pump(tester, [section]);
      final travel = find.ancestor(
        of: find.text(first),
        matching: find.byType(FittedBox),
      );
      Future<int> fly() async {
        var seen = 0;
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.takeException(), isNull);
          if (travel.evaluate().isNotEmpty) seen++;
        }
        await _settle(tester);
        expect(travel, findsNothing);
        return seen;
      }

      await tester.tap(findByTooltip('Show all: ${section.title}'));
      await tester.pump();
      final whole = section.items.first.type != 'artist';
      expect(await fly(), whole ? greaterThan(2) : 0);
      expect(find.byType(FeedPage), findsOneWidget);
      Navigator.of(tester.element(find.byType(FeedPage))).pop();
      await tester.pump();
      expect(await fly(), whole ? greaterThan(2) : 0);
      expect(find.byType(FeedPage), findsNothing);
      await _leave(tester);
    });
  }

  testWidgets('the rest of a list waits until its covers have landed', (
    tester,
  ) async {
    _answerFeed(
      tester,
      (section) => {
        'success': true,
        'sections': [
          {
            'uri': 'mixed',
            'title': 'Mixed',
            'items': [
              for (var i = 1; i <= 9; i++) _entry('album', 'Mixed $i'),
              for (var i = 1; i <= 9; i++) _entry('playlist', 'List $i'),
            ],
          },
        ],
      },
    );
    await _pump(tester, [
      _read(_section('Mixed', 'album', 6, more: {'more': 'mixed-page'})),
    ]);
    await tester.tap(findByTooltip('Show all: Mixed'));
    await tester.pump();
    final page = find.byType(FeedPage);
    final kinds = find.descendant(of: page, matching: find.text('Playlists'));
    final flight = find.ancestor(
      of: find.text('Mixed 1'),
      matching: find.byType(FittedBox),
    );
    var flew = 0;
    double? first;
    final tops = <double>[];
    for (var i = 0; i < 90; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      if (flight.evaluate().isNotEmpty) {
        flew++;
        expect(kinds, findsNothing);
      } else if (page.evaluate().isNotEmpty) {
        final tile = find.descendant(of: page, matching: find.text('Mixed 1'));
        final top = tester.getTopLeft(tile.first).dy;
        first ??= top;
        tops.add(top);
      }
    }
    expect(flew, greaterThan(2));
    expect(kinds, findsOneWidget);
    // The kinds push the covers down little by little.
    expect(tops.last, greaterThan(first! + 30));
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i] - tops[i - 1], lessThan(20));
    }
    await _leave(tester);
  });

  testWidgets('sections dissolve over the shelves that stood for them', (
    tester,
  ) async {
    _answerFeed(
      tester,
      (section) => {
        'success': true,
        'sections': [_section('For a quiet hour', 'playlist', 6)],
      },
    );
    await _pump(tester, [_read(_moods)]);
    await tester.tap(find.text('Mood 3'));
    var both = 0;
    for (var i = 0; i < 90; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(FeedPoster).evaluate().isNotEmpty &&
          find.byType(FeedSkeleton).evaluate().isNotEmpty) {
        both++;
      }
    }
    expect(both, greaterThan(2));
    expect(find.byType(FeedSkeleton), findsNothing);
  });

  testWidgets('a cover of the wall stays whole until the next covers it', (
    tester,
  ) async {
    Widget wall(String title) => MaterialApp(
      theme: AppTheme.dark(),
      home: CustomScrollView(
        slivers: [
          FeedWall(
            title: 'Wall',
            edge: 16,
            pieces: WallPiece.of(_pictured(title, 'album', 8).items),
          ),
        ],
      ),
    );
    await tester.pumpWidget(wall('Before'));
    await tester.pumpWidget(wall('After'));
    await tester.pump(const Duration(milliseconds: 200));
    final piece = find.byType(AnimatedSwitcher).first;
    final shown = tester
        .widgetList<FadeTransition>(
          find.descendant(of: piece, matching: find.byType(FadeTransition)),
        )
        .map((fade) => fade.opacity.value);
    expect(shown.first, 1);
    expect(shown.last, inExclusiveRange(0, 1));
    await _leave(tester);
  });

  testWidgets('a page of covers can be narrowed to one kind', (tester) async {
    final mixed = _pictured('Mixed', 'album', 8);
    await _pump(tester, [
      ExploreSection(
        uri: 'mixed',
        title: 'Mixed',
        items: [...mixed.items, ..._pictured('Lists', 'playlist', 4).items],
      ),
    ]);
    await tester.tap(findByTooltip('Show all: Mixed'));
    await _settle(tester);
    final page = find.byType(FeedPage);
    expect(find.byType(FeedWall), findsOneWidget);
    expect(find.text('8 albums · 4 playlists'), findsOneWidget);
    await _reach(tester, find.text('Lists 4'));

    await _reach(tester, find.text('Lists 1'));
    await tester.drag(page, const Offset(0, 3000));
    await _settle(tester);
    await tester.tap(
      find.descendant(of: page, matching: find.text('Playlists')),
    );
    await _settle(tester);
    expect(
      find.descendant(of: page, matching: find.text('Mixed 1')),
      findsNothing,
    );
    for (var i = 1; i <= 4; i++) {
      await _reach(
        tester,
        find.descendant(of: page, matching: find.text('Lists $i')),
      );
    }
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('a whole chart starts with its first three', (tester) async {
    final queue = _Queue();
    final chart = _pictured('Chart', 'track', 9);
    await _pump(tester, [
      ExploreSection(
        uri: 'chart',
        title: 'Chart',
        items: chart.items,
        isRanked: true,
      ),
    ], queue: queue);
    await tester.tap(findByTooltip('Show all: Chart'));
    await _settle(tester);
    final page = find.byType(FeedPage);
    Finder inPage(Finder finder) => find.descendant(of: page, matching: finder);
    expect(
      [
        for (final song in tester.widgetList<FeedLeadSong>(
          inPage(find.byType(FeedLeadSong)),
        ))
          (song.place, song.song.name),
      ],
      [(1, 'Chart 1'), (2, 'Chart 2'), (3, 'Chart 3')],
    );
    await _reach(tester, inPage(find.text('Chart 4')));
    expect(inPage(find.text('4')), findsOneWidget);

    // The one button of the page takes them all, once asked.
    await tester.tap(inPage(find.byType(HeroMainButton)));
    await _settle(tester);
    expect(queue.added, isEmpty);
    await tester.tap(find.text('Download'));
    await _settle(tester);
    expect(
      [for (final track in queue.added) track.name],
      [for (final song in chart.items) song.name],
    );
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('scrolling the whole section keeps the same visible rows', (
    tester,
  ) async {
    await _pump(tester, [_pictured('Songs', 'track', 30)]);
    await tester.tap(findByTooltip('Show all: Songs'));
    await _settle(tester);
    final rows = find.descendant(
      of: find.byType(FeedPage),
      matching: find.byType(FeedSongRow),
    );
    final scroll = Scrollable.of(tester.element(rows.first)).position;
    scroll.jumpTo(500);
    await tester.pump();
    final row = tester.widget<FeedSongRow>(rows.at(3));
    for (var i = 0; i < 6; i++) {
      scroll.jumpTo(scroll.pixels + 4);
      await tester.pump();
    }
    expect(scroll.pixels, 524);
    expect(find.byWidget(row), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('the download flower turns only while its work is in view', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var pressed = 0;
    Future<void> show({
      double? progress = .4,
      bool enabled = true,
      bool still = false,
      MaterialMotionTier tier = MaterialMotionTier.high,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: MaterialMotionScope(
          tier: tier,
          child: TickerMode(
            enabled: enabled,
            child: SingleChildScrollView(
              controller: controller,
              child: Column(
                children: [
                  FeedFlowerButton(
                    icon: Icons.downloading,
                    label: 'Download',
                    color: Colors.teal,
                    ink: Colors.white,
                    onPressed: () => pressed++,
                    progress: progress,
                  ),
                  const SizedBox(height: 1400),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await show();
    expect(DecorativePhase.debugClockRunning, isTrue);
    controller.jumpTo(500);
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    controller.jumpTo(0);
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isTrue);
    await show(enabled: false);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(tier: MaterialMotionTier.mid);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await tester.tap(find.bySemanticsLabel('Download'));
    expect(pressed, 1);
    await show(still: true);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(progress: 0);
    expect(DecorativePhase.debugClockRunning, isTrue);
    await show(progress: 1);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(progress: null);
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  testWidgets('a covered or still feed wall does not keep a clock', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Future<void> mount(MaterialMotionTier tier) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: MaterialMotionScope(
          tier: tier,
          child: CustomScrollView(
            controller: controller,
            slivers: const [
              FeedWall(
                title: 'Songs',
                edge: 16,
                turning: true,
                pieces: [WallPiece(shape: SoftShape.clover)],
              ),
              SliverToBoxAdapter(child: SizedBox(height: 1800)),
            ],
          ),
        ),
      ),
    );
    await mount(MaterialMotionTier.high);
    expect(DecorativePhase.debugClockRunning, isTrue);
    controller.jumpTo(560);
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isFalse);
    controller.jumpTo(0);
    await tester.pump();
    expect(DecorativePhase.debugClockRunning, isTrue);
    await mount(MaterialMotionTier.mid);
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  testWidgets('the head folds into a bar that keeps its title', (tester) async {
    await _pump(tester, [_pictured('Records', 'album', 24)]);
    await tester.tap(findByTooltip('Show all: Records'));
    await _settle(tester);
    final title = find.descendant(
      of: find.byType(FeedWall),
      matching: find.text('Records'),
    );
    final open = tester.getRect(title);
    await _reach(tester, find.text('Records 24'));
    final folded = tester.getRect(title);
    expect(folded.height, lessThan(open.height * 0.6));
    expect(folded.bottom, lessThan(kToolbarHeight));
    expect(folded.left, greaterThan(open.left));
    await _leave(tester);
  });

  testWidgets('a few covers keep the plain title', (tester) async {
    await _pump(tester, [
      ExploreSection(
        uri: 'few',
        title: 'Few',
        items: _pictured('Few', 'album', 3).items,
        more: 'few-page',
      ),
    ]);
    await tester.tap(findByTooltip('Show all: Few'));
    await _settle(tester);
    expect(find.byType(FeedPage), findsOneWidget);
    expect(find.byType(FeedWall), findsNothing);
    await _leave(tester);
  });

  testWidgets('the pictures turn and their button does what they are', (
    tester,
  ) async {
    final queue = _Queue();
    await _pump(tester, [
      _pictured('Songs', 'track', 5),
      _pictured('Albums', 'album', 5),
    ], queue: queue);
    final stage = find.byType(HomeStage);
    expect(find.byType(FeedOpening), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: stage,
        matching: find.bySemanticsLabel(RegExp('^Download')),
      ),
    );
    await _settle(tester);
    expect(queue.added.single.name, 'Songs 1');
    await tester.fling(stage, const Offset(-240, 0), 1200);
    await _settle(tester);
    expect(
      find.descendant(
        of: stage,
        matching: find.bySemanticsLabel(RegExp('^Open')),
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  for (final covers in [false, true]) {
    final search = covers ? 'Search as covers' : 'Search as a list';
    testWidgets('the field of $search changes the extension of the page', (
      tester,
    ) async {
      final container = await _pump(
        tester,
        [_read(_songs)],
        extensions: 2,
        covers: covers,
      );
      await tester.tap(findByTooltip('Search Feed Provider'));
      await _settle(tester);
      await tester.tap(find.text('Example B').last);
      await _settle(tester);
      expect(container.read(settingsProvider).homeFeedProvider, 'example-b');
      expect(_Feed.reads, greaterThan(0));
    });
  }

  testWidgets('one extension leaves nothing to choose', (tester) async {
    await _pump(tester, [_read(_songs)]);
    expect(findByTooltip('Search Feed Provider'), findsNothing);
  });

  testWidgets('the page shows its shape while it is read', (tester) async {
    await _pump(tester, const []);
    expect(find.byType(FeedSkeleton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (name, mornye, directional) in [
    ('Mornye', true, false),
    ('a remote control', false, true),
  ]) {
    testWidgets('$name keeps its own feed, without moods', (tester) async {
      await _pump(
        tester,
        [_read(_section('Records', 'album', 6)), _read(_moods)],
        mornye: mornye,
        directional: directional,
      );
      expect(find.byType(FeedSectionsSliver), findsNothing);
      expect(find.text('Records'), findsOneWidget);
      expect(find.text('Moods'), findsNothing);
    });
  }

  for (final (name, size, desktop) in [
    ('a small phone with large text', const Size(320, 640), false),
    ('a tablet', const Size(1180, 820), false),
    ('a computer', const Size(1440, 900), true),
  ]) {
    testWidgets('every form fits $name', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      if (size.width < 400) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      await _pump(tester, [
        _pictured('Songs', 'track', 12),
        _pictured('People', 'artist', 12),
        _read(_chart),
        _pictured('Records', 'album', 12),
        _pictured('Lists', 'playlist', 12),
        _read(_moods),
        _pictured('Mixed', 'station', 8),
      ], size: size);
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 8; i++) {
        await tester.drag(list, Offset(0, -size.height * 0.6));
        await _settle(tester);
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Mixed'), findsOneWidget);
      await _leave(tester);
    });

    testWidgets('every whole page fits $name', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      if (size.width < 400) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      for (final section in [
        ExploreSection(
          uri: '',
          title: 'A chart with a name that needs two lines',
          items: _pictured('Song', 'track', 12).items,
          isRanked: true,
        ),
        _pictured('People', 'artist', 24),
        _pictured('Records', 'album', 24),
        _pictured('Lists', 'playlist', 12),
      ]) {
        await _pump(tester, [section], size: size);
        await tester.tap(findByTooltip('Show all: ${section.title}'));
        await _settle(tester);
        expect(find.byType(FeedWall), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _reach(tester, find.text(section.items.last.name));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        await _leave(tester);
      }
    });
  }
}
