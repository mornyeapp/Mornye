import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/profile/profile_artists.dart';
import 'package:mornye/screens/settings/profile/profile_edit_stage.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_goals.dart';
import 'package:mornye/screens/settings/profile/profile_head.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_route.dart';
import 'package:mornye/screens/settings/profile/profile_songs.dart';
import 'package:mornye/screens/settings/profile/profile_stage.dart';
import 'package:mornye/screens/settings/profile/profile_ways.dart';
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/counting_list.dart';
import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _hour = Duration.millisecondsPerHour;
const _phone = Size(412, 892);

ListeningTotal _song(String title, String artist, int hours, int plays) =>
    ListeningTotal(
      ListeningTrack(
        key: '/music/$title.flac',
        title: title,
        artist: artist,
        album: '$title Album',
      ),
      hours * _hour,
      plays,
    );

final _songs = [
  _song('First', 'Artist A', 40, 12),
  _song('Second', 'Artist B', 30, 80),
  _song('Third', 'Artist C', 20, 7),
  _song('Fourth', 'Artist D', 10, 5),
];

ListeningRewind _rewind(List<ListeningTotal> songs, Map<String, int> days) =>
    ListeningRewind.compute(
      range: ListeningRewindRange(
        start: DateTime(2000),
        end: DateTime(2026, 11, 20),
        previousStart: DateTime(1999),
        previousEnd: DateTime(2000),
      ),
      summary: ListeningSummary(
        milliseconds: songs.fold(0, (sum, song) => sum + song.milliseconds),
        plays: songs.fold(0, (sum, song) => sum + song.plays),
        tracks: songs,
        artists: {
          for (final song in songs) song.track.artist: song.milliseconds,
        },
        days: days,
      ),
      previousMilliseconds: 0,
      newArtistNames: const {},
    );

/// Heard on five days up to a Thursday, most of it on the Saturday.
ProfileOverview _overview([List<ListeningTotal>? tracks]) {
  final days = {
    '2026-11-14': 70 * _hour,
    '2026-11-16': 5 * _hour,
    '2026-11-17': 5 * _hour,
    '2026-11-18': 10 * _hour,
    '2026-11-19': 10 * _hour,
  };
  final all = _rewind(tracks ?? _songs, days);
  return ProfileOverview(
    allTime: all,
    month: all,
    genres: const [
      (name: 'Jazz', milliseconds: 50 * _hour),
      (name: 'Folk', milliseconds: 20 * _hour),
    ],
    genreMilliseconds: 80 * _hour,
    habits: ProfileHabits.of(days, DateTime(2026, 11, 19, 15)),
    sound: const ProfileSound(
      decades: [
        (decade: 1990, milliseconds: 10 * _hour),
        (decade: 2010, milliseconds: 60 * _hour),
      ],
      decadeMilliseconds: 70 * _hour,
      quality: {ProfileQuality.hiRes: 50 * _hour},
      qualityMilliseconds: 50 * _hour,
      formats: [(name: 'FLAC', milliseconds: 50 * _hour)],
    ),
  );
}

ProfileOverview _withoutGenres(ProfileOverview data) => ProfileOverview(
  allTime: data.allTime,
  month: data.month,
  habits: data.habits,
  sound: data.sound,
);

ProfileOverview _nothing() {
  final none = _rewind(const [], const {});
  return ProfileOverview(allTime: none, month: none);
}

/// Three quarters of it late at night, and most of that at midnight.
final _rhythm = ProfileRhythm(
  hours: [
    for (var hour = 0; hour < 24; hour++)
      switch (hour) {
        0 => 20,
        23 => 10,
        14 => 10,
        _ => 0,
      },
  ],
  playedThrough: 40,
);

class _Profile extends UserProfileNotifier {
  _Profile(this._stored);

  UserProfile _stored;

  @override
  Future<UserProfile> build() async => _stored;

  @override
  Future<void> save({
    required String name,
    Uint8List? photo,
    bool removePhoto = false,
    String? shape,
    int? nameEditedMs,
    int? photoEditedMs,
    int? shapeEditedMs,
  }) async {
    _stored = UserProfile(name: name.trim(), shape: shape ?? _stored.shape);
    state = AsyncData(_stored);
  }
}

class _Settings extends FixedSettingsNotifier {
  _Settings(super.initial);

  @override
  void setListeningStatisticsEnabled(bool enabled) =>
      state = state.copyWith(listeningStatisticsEnabled: enabled);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _Playback extends PlaybackController {
  final played = <int>[];

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async => played.add(startIndex);
}

/// Opens the profile over a page and lets it arrive.
Future<_Profile> _open(
  WidgetTester tester, {
  Size size = _phone,
  bool records = true,
  bool heard = true,
  ProfileOverview Function()? overview,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  int settleMs = 2500,
  UserProfile stored = const UserProfile(name: 'Example Name'),
  Future<List<ListeningRewindPeriod>>? periods,
  List<int>? albumReads,
  List<String>? portraitReads,
  _Playback? playback,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final profile = _Profile(stored);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => _Settings(AppSettings(listeningStatisticsEnabled: records)),
        ),
        userProfileProvider.overrideWith(() => profile),
        profileOverviewProvider.overrideWith(
          (ref) async => overview?.call() ?? (heard ? _overview() : _nothing()),
        ),
        profileRhythmProvider.overrideWith(
          (ref) async => heard ? _rhythm : const ProfileRhythm(),
        ),
        listeningRewindPeriodsProvider.overrideWith(
          (ref) async => await periods ?? [ListeningRewindPeriod.year],
        ),
        libraryCountsProvider.overrideWith(
          (ref, request) async => const QueueLibraryCounts(
            allTrackCount: 1523,
            albumCount: 140,
            singleTrackCount: 12,
          ),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        libraryBrowsePageLoaderProvider.overrideWithValue((request) async {
          if (albumReads == null) return const LibraryBrowsePage([]);
          albumReads.add(request.browse.limit);
          return LibraryBrowsePage([
            for (var i = 0; i < request.browse.limit; i++)
              LibraryBrowseEntry(
                source: 'local',
                key: '$i',
                name: 'Album $i',
                artist: 'Artist $i',
                cover: 'album-$i',
                samplePath: '',
                trackCount: 1,
              ),
          ]);
        }),
        libraryArtistPictureProvider.overrideWith((ref, artist) async {
          portraitReads?.add(artist);
          return null;
        }),
        if (playback != null) playbackProvider.overrideWith(() => playback),
        shownSongsInLibraryProvider.overrideWith(
          (ref, shown) async => [
            if (playback != null)
              for (final track in shown.totals.map((total) => total.track))
                (
                  track: track,
                  item: UnifiedLibraryItem(
                    id: track.key,
                    trackName: track.title,
                    artistName: track.artist,
                    albumName: track.album,
                    filePath: track.key,
                    addedAt: DateTime.utc(2026),
                    source: LibraryItemSource.local,
                  ),
                ),
          ],
        ),
      ],
      child: MaterialApp(
        builder: (context, child) =>
            MaterialMotionScope(tier: tier, child: child!),
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openProfile(context, stored),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await _run(tester, settleMs);
  return profile;
}

/// The page drifts for a while after a touch, so it never settles at once.
Future<void> _run(WidgetTester tester, int milliseconds) async {
  for (var time = 0; time < milliseconds; time += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

ProfileStage _stage(WidgetTester tester) =>
    tester.widget(find.byType(ProfileStage));

/// Where the ring has midnight, or the first slice of another face.
Offset _firstSlice(WidgetTester tester) {
  final ring = _stage(tester).plan.ring;
  return _stage(tester).plan.middle - Offset(0, ring.inner + ring.reach * .3);
}

void main() {
  test('the ring has a face for everything there is to tell', () {
    final figures = ProfileFigures.of(_overview(), _rhythm);
    expect(figures.faces, ProfileFace.values);
    List<int> leads(ProfileFace face) => [
      for (final (i, slice) in figures.slices[face]!.indexed)
        if (slice.leads) i,
    ];
    // The night, the weekend and the running streak stand out.
    expect(leads(ProfileFace.day), [0, 1, 2, 3, 4, 21, 22, 23]);
    expect(leads(ProfileFace.week), [5, 6]);
    expect(leads(ProfileFace.month), [26, 27, 28, 29]);
    expect(leads(ProfileFace.decades), [1]);

    // Without sessions and tags those faces are not there.
    final bare = ProfileFigures.of(
      ProfileOverview(
        allTime: _overview().allTime,
        month: _overview().month,
        habits: _overview().habits,
      ),
      null,
    );
    expect(bare.faces, [ProfileFace.week, ProfileFace.month]);
    expect(ProfileFigures.of(_nothing(), null).isEmpty, isTrue);
  });

  test('a goal is the next round number, also past the last one', () {
    expect(ProfileGoal.songs.after(0), 10);
    expect(ProfileGoal.songs.after(10), 50);
    expect(ProfileGoal.listening.after(99.5), 100);
    expect(ProfileGoal.streak.after(400), 730);
    expect(ProfileGoalFact.at(ProfileGoal.songs, 1250).share, 1250 / 1500);
    expect(
      [for (final fact in ProfileGoalFact.of(_overview())) fact.value],
      [100, 4, 4, 5, 4, 4],
    );
  });

  test('a crowd of artists stands in the middle and close together', () {
    for (final amounts in const [
      [141, 60, 45],
      [100, 90, 80, 40, 30, 20, 10],
    ]) {
      final crowd = ProfileCrowd()..gather(amounts, const Size(380, 232));
      final shapes = [
        for (final (i, place) in crowd.places.indexed)
          Rect.fromCircle(center: place, radius: crowd.radius(i)),
      ];
      final bounds = shapes.reduce((a, b) => a.expandToInclude(b));
      expect(bounds.center.distance, lessThan(4));
      expect(bounds.width, lessThanOrEqualTo(380));
      expect(bounds.height, lessThanOrEqualTo(232));
      // Pointing at another one moves them, and they rest again.
      crowd.selected = 1;
      for (var i = 0; i < 240 && crowd.isSettling; i++) {
        crowd.step(1 / 60);
      }
      expect(crowd.isSettling, isFalse);
    }
  });

  testWidgets('the ring says who the listener is, face by face', (
    tester,
  ) async {
    await _open(tester);
    expect(find.bySemanticsLabel('Example Name'), findsOneWidget);
    expect(find.text('Night owl'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Week'));
    await _run(tester, 1200);
    expect(find.text('Weekend listener'), findsOneWidget);
    expect(find.text('Night owl'), findsNothing);

    // A swipe over the ring turns to the next face and back.
    await tester.flingFrom(
      _stage(tester).plan.middle,
      const Offset(-160, 0),
      900,
    );
    await _run(tester, 1200);
    expect(find.text('4 days in a row'), findsOneWidget);
    await tester.flingFrom(
      _stage(tester).plan.middle,
      const Offset(160, 0),
      900,
    );
    await _run(tester, 1200);
    expect(find.text('Weekend listener'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reading slices leaves the face controls in place', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.mid);
    final stage = _stage(tester);
    final week = find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == 'Week',
    );
    final control = tester.widget(week);
    final lines = [
      for (var i = -1; i < 5; i++)
        stage.lineOf((face: ProfileFace.day, slice: i)),
    ];
    for (var i = 0; i < 5; i++) {
      stage.motion.look((ring) => ring.select(i));
      await tester.pump();
      expect(stage.motion.ring.selected, i);
      expect(tester.widget(week), same(control));
      expect(
        _stage(tester).lineOf((face: ProfileFace.day, slice: i)),
        same(lines[i + 1]),
      );
    }
    stage.motion.look((ring) => ring.select(-1));
    await tester.pumpAndSettle();
    expect(find.text(lines.first!.title), findsOneWidget);
    await tester.tap(week);
    await tester.pumpAndSettle();
    expect(stage.motion.ring.face, ProfileFace.week);
    expect(find.text('Weekend listener'), findsOneWidget);
  });

  testWidgets('a slice of the ring says what it is', (tester) async {
    await _open(tester);
    await tester.tapAt(_firstSlice(tester));
    await _run(tester, 800);
    expect(find.textContaining('50% of your listening'), findsOneWidget);
    expect(find.text('Night owl'), findsNothing);
    await tester.tapAt(_firstSlice(tester));
    await _run(tester, 800);
    expect(find.text('Night owl'), findsOneWidget);

    // A tap after a swipe asks too, and does not turn the ring again.
    final middle = _stage(tester).plan.middle;
    await tester.flingFrom(middle, const Offset(-160, 0), 900);
    await _run(tester, 1200);
    await tester.flingFrom(middle, const Offset(160, 0), 900);
    await _run(tester, 1200);
    await tester.tapAt(_firstSlice(tester));
    await _run(tester, 800);
    expect(find.textContaining('50% of your listening'), findsOneWidget);
  });

  testWidgets('the page holds the songs played most often', (tester) async {
    await _open(tester);
    await tester.scrollUntilVisible(
      find.text('Listening statistics'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await _run(tester, 400);
    final songs = find.byType(ProfileSongs);
    expect(
      find.descendant(of: songs, matching: find.text('80 plays')),
      findsOne,
    );
    // By plays, not by time.
    expect(
      tester.getTopLeft(find.text('Second')).dy,
      lessThan(tester.getTopLeft(find.text('First')).dy),
    );
    expect(find.text('1,523 songs, 140 albums'), findsOneWidget);
    expect(find.text('Rewind'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('distant profile pictures wait for the viewport cache', (
    tester,
  ) async {
    final albums = <int>[];
    final portraits = <String>[];
    final tracks = [
      for (var i = 0; i < 16; i++) _song('Song $i', 'Artist $i', 1, i + 1),
    ];
    await _open(
      tester,
      size: const Size(412, 520),
      overview: () => _overview(tracks),
      albumReads: albums,
      portraitReads: portraits,
    );
    // Inspect the mounted parts even outside the viewport and its cache.
    final artists = find.byType(ProfileArtists, skipOffstage: false);
    final songs = find.byType(ProfileSongs, skipOffstage: false);
    final ways = find.byType(ProfileWays, skipOffstage: false);
    final position = Scrollable.of(tester.element(songs)).position;
    final extent = position.maxScrollExtent;
    int covers(Finder part) => find
        .descendant(
          of: part,
          matching: find.byType(PlayerArtwork, skipOffstage: false),
          skipOffstage: false,
        )
        .evaluate()
        .length;
    final title = find.text('Song 15', skipOffstage: false);
    final label = tester.widget<Text>(title);
    expect(
      find.text('1,523 songs, 140 albums', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      (portraits.length, covers(songs), albums.length, covers(ways)),
      (0, 0, 0, 0),
    );

    Future<void> approach(Finder part) async {
      final box = tester.renderObject(part);
      final top = RenderAbstractViewport.of(
        box,
      ).getOffsetToReveal(box, 0).offset;
      position.jumpTo(top - position.viewportDimension - 100);
      await tester.pump();
      await tester.pump();
      expect(part.hitTestable(), findsNothing);
      expect(position.maxScrollExtent, extent);
    }

    await approach(artists);
    expect(portraits, hasLength(8));
    expect(covers(songs), 0);
    await approach(songs);
    expect(covers(songs), 5);
    expect(tester.widget<Text>(title), same(label));
    expect(albums, isEmpty);
    await approach(ways);
    expect(albums, [24]);
    expect(covers(ways), 12);
    position.jumpTo(0);
    await _run(tester, 200);
    await approach(ways);
    expect(albums, [24]);
    expect(portraits, hasLength(8));
  });

  testWidgets('a jump past the artists skips portraits outside the cache', (
    tester,
  ) async {
    final portraits = <String>[];
    final tracks = [
      for (var i = 0; i < 16; i++) _song('Song $i', 'Artist $i', 1, i + 1),
    ];
    await _open(
      tester,
      size: const Size(412, 390),
      overview: () => _overview(tracks),
      portraitReads: portraits,
      tier: MaterialMotionTier.low,
    );
    final artists = find.byType(ProfileArtists, skipOffstage: false);
    final position = Scrollable.of(tester.element(artists)).position;
    final box = tester.renderObject<RenderBox>(artists);
    final start = RenderAbstractViewport.of(
      box,
    ).getOffsetToReveal(box, 0).offset;
    final end = start + box.size.height;
    expect(portraits, isEmpty);
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(position.pixels - end, greaterThan(250));
    expect(portraits, isEmpty);
    position.jumpTo(end + 100);
    await tester.pump();
    expect(portraits, hasLength(8));
  });

  testWidgets('a jump starts the last profile pictures in the same frame', (
    tester,
  ) async {
    final albums = <int>[];
    await _open(tester, albumReads: albums, tier: MaterialMotionTier.low);
    final songs = find.byType(ProfileSongs, skipOffstage: false);
    final position = Scrollable.of(tester.element(songs)).position;
    final covers = find.descendant(
      of: songs,
      matching: find.byType(PlayerArtwork, skipOffstage: false),
      skipOffstage: false,
    );
    expect(covers, findsNothing);
    expect(albums, isEmpty);
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(covers, findsNWidgets(_songs.length));
    expect(albums, [24]);
    await tester.pumpAndSettle();
    expect(find.text('Listening statistics').hitTestable(), findsOneWidget);
    var rebuilt = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      final widget = element.widget;
      if (widget is ProfileArtists ||
          widget is ProfileSongs ||
          widget is ProfileWays ||
          widget is PlayerArtwork) {
        rebuilt++;
      }
    };
    try {
      for (var i = 1; i <= 10; i++) {
        position.jumpTo(position.maxScrollExtent - i * 4);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(rebuilt, 0);
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
  });

  testWidgets('resizing reuses the top five of a long listening history', (
    tester,
  ) async {
    final tracks = CountingList([
      for (var i = 0; i < 8000; i++) _song('Song $i', 'Artist', 1, i + 1),
      _song('Longer', 'Artist', 2, 7999),
    ]);
    await _open(tester, overview: () => _overview(tracks));
    final songs = find.byType(ProfileSongs, skipOffstage: false);
    List<String> titles() => [
      for (final total in tester.widget<ProfileSongs>(songs).songs.shown)
        total.track.title,
    ];
    final expected = [
      'Song 7999',
      'Longer',
      'Song 7998',
      'Song 7997',
      'Song 7996',
    ];
    expect(titles(), expected);
    tracks.reads = 0;
    tester.view.physicalSize = const Size(1280, 800);
    await _run(tester, 400);
    expect(titles(), expected);
    expect(tracks.reads, 0);
  });

  testWidgets('the profile is edited where it stands', (tester) async {
    final profile = await _open(tester);
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 1200);
    expect(find.byTooltip('Share profile').hitTestable(), findsNothing);
    await tester.enterText(find.byType(TextField), 'New Name');
    await tester.tap(find.bySemanticsLabel('Shape 3'));
    await _run(tester, 600);
    await tester.tap(find.byTooltip('Save'));
    await _run(tester, 1500);
    expect(profile._stored.name, 'New Name');
    expect(profile._stored.shape, 'clover');
    expect(find.bySemanticsLabel('New Name'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Night owl'), findsOneWidget);

    // Cancel takes everything back.
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 1200);
    await tester.enterText(find.byType(TextField), 'Unwanted');
    await tester.tap(find.byTooltip('Cancel'));
    await _run(tester, 1500);
    expect(find.bySemanticsLabel('New Name'), findsOneWidget);
    expect(profile._stored.name, 'New Name');

    // Back asks first, and stays on the profile.
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 1200);
    await tester.enterText(find.byType(TextField), 'Unwanted');
    await tester.binding.handlePopRoute();
    await _run(tester, 600);
    await tester.tap(find.text('Discard'));
    await _run(tester, 1500);
    expect(find.bySemanticsLabel('New Name'), findsOneWidget);
    expect(find.byType(ProfileSettingsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interrupting Edit keeps each shape at its own scale', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.mid);
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 200);
    double width(int shape) {
      final mark = find.bySemanticsLabel('Shape $shape');
      return (tester.getTopRight(mark) - tester.getTopLeft(mark)).distance;
    }

    final first = width(1);
    expect(first, greaterThan(1));
    expect(width(8), 0);
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pump();
    expect(width(1), closeTo(first, .01));
    expect(width(8), 0);
    await tester.pump(const Duration(milliseconds: 16));
    final returning = width(1);
    expect(returning, greaterThan(0));
    expect(width(8), 0);
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pump();
    expect(width(1), closeTo(returning, .01));
    expect(width(8), 0);
    await tester.pumpAndSettle();
    expect(width(1), closeTo(52, .01));
    expect(width(8), closeTo(52, .01));
  });

  testWidgets('the profile paints the eight shapes without per-frame builds', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.mid);
    final motion = _stage(tester).motion;
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 150);
    final shape = find.bySemanticsLabel('Shape 1');
    final start = tester.getTopLeft(shape);
    var rebuilt = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget case AnimatedBuilder(:final animation)
          when animation == motion &&
              element.findAncestorWidgetOfExactType<ProfileEditStage>() !=
                  null) {
        rebuilt++;
      }
    };
    try {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getTopLeft(shape), isNot(start));
    expect(rebuilt, 0);
  });

  testWidgets('an interrupted profile arrival keeps a single live control', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, value, child) =>
                ProfileArrival(child: value ? child : null),
            child: const Text('Share'),
          ),
        ),
      ),
    );
    final label = find.text('Share');
    double opacity() => tester
        .widget<FadeTransition>(
          find.ancestor(of: label, matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;
    shown.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final leaving = opacity();
    expect(leaving, inExclusiveRange(0, 1));
    shown.value = true;
    await tester.pump();
    expect(label, findsOneWidget);
    expect(opacity(), closeTo(leaving, .001));
    await tester.pumpAndSettle();
    expect(opacity(), 1);
  });

  testWidgets('a fading profile action loses input before it leaves', (
    tester,
  ) async {
    final state = ValueNotifier((show: true, still: false));
    addTearDown(state.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ValueListenableBuilder(
            valueListenable: state,
            builder: (context, value, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: value.still),
              child: ProfileArrival(child: value.show ? child : null),
            ),
            child: TextButton(
              focusNode: focus,
              onPressed: () => taps++,
              child: const Text('Share'),
            ),
          ),
        ),
      ),
    );
    final action = find.text('Share');
    await tester.tap(action);
    expect(taps, 1);
    final held = await tester.startGesture(tester.getCenter(action));
    state.value = (show: false, still: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    await held.up();
    expect(taps, 1);
    await tester.tapAt(tester.getCenter(action));
    expect(taps, 1);
    expect(focus.canRequestFocus, isFalse);
    expect(find.semantics.byLabel('Share'), findsNothing);
    state.value = (show: false, still: true);
    await tester.pump();
    expect(action, findsNothing);
  });

  testWidgets('a held Save cannot undo Cancel', (tester) async {
    final profile = await _open(tester, tier: MaterialMotionTier.low);
    for (final sameFrame in [true, false]) {
      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Discarded name');
      final save = await tester.startGesture(
        tester.getCenter(find.byTooltip('Save')),
      );
      await tester.tap(find.byTooltip('Cancel'));
      // The release can reach Save or its replacement, Edit.
      if (!sameFrame) await tester.pump();
      await save.up();
      await tester.pumpAndSettle();
      expect(profile._stored.name, 'Example Name');
      expect(find.byType(TextField), findsNothing);
    }
  });

  testWidgets('a listener without a name is asked for one', (tester) async {
    await _open(tester, stored: const UserProfile());
    await tester.tap(find.bySemanticsLabel('Set up your profile'));
    await _run(tester, 1200);
    expect(find.byType(ProfileEditStage), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets('recording is turned on from the profile', (tester) async {
    await _open(tester, records: false);
    expect(find.text('Recording is off'), findsOneWidget);
    expect(find.byType(ProfileGoals), findsNothing);
    expect(find.byTooltip('Share profile'), findsNothing);
    await tester.tap(find.text('Turn on recording'));
    await _run(tester, 1500);
    expect(find.text('Night owl'), findsOneWidget);
    expect(find.byType(ProfileGoals), findsOneWidget);
  });

  testWidgets(
    'a held recording action cannot enable statistics while editing',
    (tester) async {
      await _open(tester, records: false, tier: MaterialMotionTier.low);
      final providers = ProviderScope.containerOf(
        tester.element(find.byType(ProfileStage)),
        listen: false,
      );
      final recording = find.text('Turn on recording');
      for (final sameFrame in [false, true]) {
        final finger = await tester.startGesture(tester.getCenter(recording));
        await tester.tap(find.byTooltip('Edit profile'));
        if (!sameFrame) await tester.pump();
        await finger.up();
        await tester.pumpAndSettle();
        expect(
          providers.read(settingsProvider).listeningStatisticsEnabled,
          isFalse,
        );
        expect(find.byType(TextField), findsOneWidget);
        // A button kept for the fade must also leave keyboard traversal.
        for (final label in recording.evaluate()) {
          final focus = Focus.maybeOf(label, createDependency: false);
          expect(focus?.canRequestFocus, isNot(true));
        }
        await tester.tap(find.byTooltip('Cancel'));
        await tester.pumpAndSettle();
      }
      await tester.tap(recording);
      await tester.pumpAndSettle();
      expect(
        providers.read(settingsProvider).listeningStatisticsEnabled,
        isTrue,
      );
    },
  );

  testWidgets('a new listener sees the first goals', (tester) async {
    await _open(tester, heard: false);
    expect(find.text('Nice to meet you'), findsOneWidget);
    expect(find.text('Your first steps'), findsOneWidget);
    expect(find.byType(ProfileSongs), findsNothing);
    expect(find.byTooltip('Share profile'), findsNothing);
  });

  testWidgets('the profile rises without rebuilding each part every frame', (
    tester,
  ) async {
    final opening = AnimationController(vsync: tester, value: .5);
    final edited = ProfileEditProgress();
    addTearDown(opening.dispose);
    addTearDown(edited.dispose);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            for (var i = 0; i < 8; i++)
              ProfileRise(
                order: i % 4,
                dimmed: .35,
                opening: opening,
                edited: edited,
                child: GestureDetector(
                  onTap: () => taps++,
                  child: SizedBox(
                    key: ValueKey(i),
                    width: 320,
                    height: 48,
                    child: const ColoredBox(color: Colors.blue),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    final first = find.byKey(const ValueKey(0));
    final last = find.byKey(const ValueKey(7));
    final top = tester.getTopLeft(first).dy;
    final bottom = tester.getTopLeft(last).dy;
    var rebuilt = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.findAncestorWidgetOfExactType<ProfileRise>() != null) {
        rebuilt++;
      }
    };
    try {
      for (var i = 1; i <= 12; i++) {
        opening.value = .5 + i / 24;
        await tester.pump();
        if (i == 6) {
          expect(tester.getTopLeft(first).dy, closeTo(top - 21, .01));
        }
      }
      expect(rebuilt, 0);
      await tester.tap(first);
      // Editing changes interactivity once, then only dims the parts.
      edited.value = .2;
      await tester.pump();
      rebuilt = 0;
      double opacity() => tester
          .widget<FadeTransition>(
            find
                .ancestor(of: first, matching: find.byType(FadeTransition))
                .first,
          )
          .opacity
          .value;
      final before = opacity();
      for (var i = 1; i <= 12; i++) {
        edited.value = .2 + i / 40;
        await tester.pump();
      }
      expect(opacity(), lessThan(before));
      expect(rebuilt, 0);
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getTopLeft(first).dy, closeTo(top - 24, .01));
    expect(tester.getTopLeft(last).dy, closeTo(bottom - 39, .01));
    edited.value = 1;
    await tester.pump();
    await tester.tapAt(tester.getCenter(first));
    expect(taps, 1);
  });

  testWidgets('idle drift leaves the photo and settled dial alone', (
    tester,
  ) async {
    await _open(tester);
    final motion = _stage(tester).motion;
    final transform = find
        .descendant(
          of: find.byType(ProfileHead),
          matching: find.byType(Transform),
        )
        .first;
    final start = motion.time;
    var updates = 0;
    motion.addListener(() => updates++);
    var scheduled = 0;
    var photos = 0;
    var layouts = 0;
    for (var i = 0; i < 120; i++) {
      if (tester.binding.hasScheduledFrame) scheduled++;
      final before = tester.widget<Transform>(transform);
      final beads = motion.ring.beads;
      await tester.pump(const Duration(microseconds: 8333));
      if (before != tester.widget<Transform>(transform)) photos++;
      if (beads != motion.ring.beads) layouts++;
    }
    expect(motion.time, greaterThan(start));
    expect(updates, inInclusiveRange(27, 30));
    // A timer can request a frame when due. No per-refresh callback remains.
    expect(scheduled, lessThanOrEqualTo(1));
    expect(photos, 0);
    expect(layouts, 0);
  });

  testWidgets('the page rests once nobody touches it', (tester) async {
    await _open(tester);
    final motion = _stage(tester).motion;
    expect(motion.isMoving, isTrue);
    await _run(tester, 24000);
    expect(motion.isMoving, isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    // A touch wakes it.
    await tester.tapAt(_firstSlice(tester));
    await _run(tester, 200);
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('the selected artist follows changes in the listening order', (
    tester,
  ) async {
    var data = _overview();
    await _open(
      tester,
      size: const Size(1280, 900),
      tier: MaterialMotionTier.low,
      overview: () => data,
    );
    final crowd = _stage(tester).motion.crowd;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Artist B,')));
    await tester.pumpAndSettle();
    expect(crowd.selected, 1);
    expect(find.byTooltip('Artist B'), findsOneWidget);

    Future<void> update(
      List<ListeningTotal> tracks,
      int index,
      String name,
    ) async {
      data = _overview(tracks);
      container.invalidate(profileOverviewProvider);
      await tester.pumpAndSettle();
      expect(crowd.selected, index);
      final label = find.ancestor(
        of: find.byTooltip(name),
        matching: find.byType(Row),
      );
      expect(
        find.descendant(of: label.first, matching: find.text(name)),
        findsOneWidget,
      );
      final picture = find.bySemanticsLabel(RegExp('^$name,'));
      final flow = find.ancestor(of: picture, matching: find.byType(Flow));
      final at = tester.getCenter(picture) - tester.getCenter(flow.first);
      expect((at - crowd.places[index]).distance, lessThan(.01));
    }

    List<ListeningTotal> swapped(int hours) => [
      _songs.first,
      _song('Third', 'Artist C', hours, 7),
      _song('Second', 'Artist B', 50 - hours, 80),
    ];

    await update(_songs.take(3).toList(), 1, 'Artist B');
    await update(swapped(30), 2, 'Artist B');
    // New shares also need a repaint when the profile clock has stopped.
    await update(swapped(26), 2, 'Artist B');
    await update([_songs.first, _songs[2], _songs.last], 0, 'Artist A');
  });

  testWidgets('a deep scroll leaves the dock and unseen goals at rest', (
    tester,
  ) async {
    await _open(tester);
    final motion = _stage(tester).motion;
    final position = Scrollable.of(
      tester.element(find.byType(ProfileGoals)),
    ).position;
    final transform = find
        .descendant(
          of: find.byType(ProfileHead),
          matching: find.byType(Transform),
        )
        .first;
    var goals = 0;
    var ways = 0;
    var bars = 0;
    motion.framesFor(ProfilePart.goals).addListener(() => goals++);
    motion.framesFor(ProfilePart.ways).addListener(() => ways++);
    motion.barsIn.addListener(() => bars++);
    await _run(tester, 300);
    expect(goals, greaterThan(0));
    expect(ways, 0);
    position.jumpTo(position.maxScrollExtent);
    await _run(tester, 2000);
    expect(ways, greaterThan(0));
    expect(bars, greaterThan(0));
    expect(motion.ring.visible, isFalse);
    final photo = tester.widget<Transform>(transform);
    goals = ways = bars = 0;
    for (var i = 1; i <= 10; i++) {
      position.jumpTo(position.maxScrollExtent - i * 4);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ways, greaterThan(0));
    expect(goals, 0);
    expect(bars, 0);
    expect(tester.widget<Transform>(transform), same(photo));
    position.jumpTo(0);
    await _run(tester, 500);
    expect(goals, greaterThan(0));
    expect(motion.ring.visible, isTrue);
    await tester.tapAt(_firstSlice(tester));
    await _run(tester, 800);
    expect(find.textContaining('50% of your listening'), findsOneWidget);
  });

  testWidgets('a hidden ring cannot read slices of the previous face', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.low);
    final stage = _stage(tester);
    final ring = stage.motion.ring;
    final slider = find.semantics.byPredicate(
      (node) => node.getSemanticsData().flagsCollection.isSlider,
    );
    final position = Scrollable.of(
      tester.element(find.byType(ProfileGoals)),
    ).position;
    expect(slider, findsOne);
    expect(ring.face, ProfileFace.day);
    position.jumpTo(155);
    await tester.pumpAndSettle();
    expect(ring.visible, isFalse);
    await tester.tap(find.bySemanticsLabel('Week'));
    await tester.pumpAndSettle();
    expect(ring.face, ProfileFace.week);

    // The bottom of the old dial would read noon, outside the seven days.
    final docked = stage.plan.portrait(position.pixels, 0);
    await tester.tapAt(docked.at + Offset(0, docked.radius * 1.4));
    await tester.pumpAndSettle();
    expect(ring.selected, -1);
    expect(slider, findsNothing);

    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(slider, findsOne);
    await tester.tapAt(stage.plan.middle + Offset(0, stage.plan.photo * 1.4));
    await tester.pumpAndSettle();
    expect(ring.selected, 3);

    // A shorter window can hide the same dial without any scroll event.
    position.jumpTo(130);
    await tester.pumpAndSettle();
    expect(slider, findsOne);
    tester.view.physicalSize = const Size(412, 520);
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
    tester.view.physicalSize = _phone;
    await tester.pumpAndSettle();
    expect(slider, findsOne);
    expect(ring.selected, 3);
  });

  testWidgets('a returning ring resumes drift before any charts appear', (
    tester,
  ) async {
    await _open(
      tester,
      size: const Size(412, 400),
      tier: MaterialMotionTier.high,
    );
    final motion = _stage(tester).motion;
    final position = Scrollable.of(
      tester.element(find.byType(ProfileStage)),
    ).position;
    motion.look((ring) => ring.show(ProfileFace.sound));
    await _run(tester, 2000);
    expect(motion.isMoving, isTrue);
    position.jumpTo(120);
    await _run(tester, 300);
    expect(motion.ring.visible, isFalse);
    expect(motion.hasArrived(ProfilePart.goals), isFalse);
    expect(motion.isMoving, isFalse);

    final paused = motion.time;
    position.jumpTo(0);
    await _run(tester, 500);
    expect(motion.ring.visible, isTrue);
    expect(motion.time, greaterThan(paused));

    position.jumpTo(120);
    await _run(tester, 300);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    final still = motion.time;
    position.jumpTo(0);
    await _run(tester, 500);
    expect(motion.ring.visible, isTrue);
    expect(motion.isMoving, isFalse);
    expect(motion.time, still);
  });

  for (final tier in [MaterialMotionTier.low, MaterialMotionTier.mid]) {
    testWidgets('$tier keeps the ring interactive without idle drift', (
      tester,
    ) async {
      await _open(tester, tier: tier);
      final motion = _stage(tester).motion;
      expect(motion.isMoving, isFalse);
      expect(motion.time, 0);
      await tester.tapAt(_firstSlice(tester));
      await _run(tester, 800);
      expect(find.textContaining('50% of your listening'), findsOneWidget);
      await tester.flingFrom(
        _stage(tester).plan.middle,
        const Offset(-160, 0),
        900,
      );
      await _run(tester, 2000);
      expect(find.text('Weekend listener'), findsOneWidget);
      expect(motion.time, 0);
      expect(motion.isMoving, isFalse);
      await tester.tap(find.byTooltip('Edit profile'));
      await _run(tester, 1600);
      expect(find.byType(TextField), findsOneWidget);
      expect(motion.isMoving, isFalse);
    });
  }

  testWidgets('a stationary finger lets the ring rest until the next move', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.mid);
    final stage = _stage(tester);
    final motion = stage.motion;
    final finger = await tester.startGesture(stage.plan.middle);
    await finger.moveBy(const Offset(-50, 0));
    await tester.pump();
    await finger.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(motion.held, isTrue);
    final turn = motion.ring.turn.value;
    var paints = 0;
    motion.ring.addListener(() => paints++);
    await _run(tester, 1000);
    expect(paints, 0);
    expect(motion.isMoving, isFalse);
    expect(motion.ring.turn.value, turn);

    await finger.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(paints, greaterThan(0));
    expect(motion.ring.turn.value, lessThan(turn));
    await finger.up();
    await _run(tester, 2000);
    expect(find.text('Weekend listener'), findsOneWidget);
    expect(motion.held, isFalse);
    expect(motion.isMoving, isFalse);
  });

  for (final interruption in [
    'rotation',
    'pointer cancellation',
    'no data',
    'editing',
    'docking',
    'docking before the next frame',
  ]) {
    testWidgets('a drag interrupted by $interruption releases the ring', (
      tester,
    ) async {
      var data = _overview();
      await _open(tester, tier: MaterialMotionTier.mid, overview: () => data);
      final motion = _stage(tester).motion;
      final face = motion.ring.face;
      final finger = await tester.startGesture(_stage(tester).plan.middle);
      await finger.moveBy(const Offset(-55, 0));
      await tester.pump();
      await finger.moveBy(const Offset(-70, 0));
      await tester.pump();
      expect(motion.held, isTrue);
      if (interruption == 'rotation') {
        tester.view.physicalSize = const Size(1194, 834);
        await tester.pump();
        expect(_stage(tester).plan.beside, isTrue);
        await finger.up();
      } else if (interruption == 'no data') {
        data = _nothing();
        ProviderScope.containerOf(
          tester.element(find.byType(ProfileStage)),
          listen: false,
        ).invalidate(profileOverviewProvider);
        await _run(tester, 200);
        expect(motion.ring.face, isNull);
        await finger.up();
      } else if (interruption == 'editing') {
        await tester.tap(find.byTooltip('Edit profile'));
        await _run(tester, 500);
        await finger.up();
      } else if (interruption.startsWith('docking')) {
        Scrollable.of(
          tester.element(find.byType(ProfileStage)),
        ).position.jumpTo(155);
        expect(motion.ring.visible, isFalse);
        if (interruption == 'docking') {
          await tester.pump();
          expect(motion.held, isFalse);
        }
        await finger.up();
      } else {
        await finger.cancel();
      }
      await _run(tester, 2500);
      expect(motion.held, isFalse);
      expect(motion.isMoving, isFalse);
      expect(motion.ring.face, interruption == 'no data' ? null : face);
    });
  }

  testWidgets('editing does not leave a hidden ring under the photo', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.mid);
    final ring = _stage(tester).motion.ring;
    expect(ring.face, ProfileFace.day);
    expect(find.semantics.byLabel('Day'), findsWidgets);
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 1600);
    await tester.flingFrom(
      _stage(tester).plan.middle,
      const Offset(-110, 0),
      900,
    );
    await _run(tester, 1800);
    expect(ring.face, ProfileFace.day);
    expect(find.semantics.byLabel('Day'), findsNothing);
    await tester.tap(find.byTooltip('Cancel'));
    await _run(tester, 1500);
    expect(find.semantics.byLabel('Day'), findsWidgets);
  });

  for (final change in ['the history shrinks', 'the viewport grows']) {
    testWidgets('the photo follows a corrected offset when $change', (
      tester,
    ) async {
      var data = _overview();
      await _open(tester, tier: MaterialMotionTier.low, overview: () => data);
      final stage = _stage(tester);
      final providers = ProviderScope.containerOf(
        tester.element(find.byType(ProfileStage)),
        listen: false,
      );
      final position = Scrollable.of(
        tester.element(find.byType(ProfileGoals)),
      ).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final bottom = position.pixels;
      expect(stage.motion.ring.visible, isFalse);
      if (change == 'the history shrinks') {
        data = _nothing();
        providers.invalidate(profileOverviewProvider);
      } else {
        tester.view.physicalSize = const Size(412, 3200);
      }
      await tester.pumpAndSettle();
      expect(position.pixels, lessThan(bottom));
      expect(stage.scrolled.value, position.pixels);
      if (position.pixels == 0) {
        expect(stage.motion.ring.visible, isTrue);
      }
    });
  }

  testWidgets('editing from the bottom on low goes straight to the photo', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.low);
    final position = Scrollable.of(
      tester.element(find.byType(ProfileGoals)),
    ).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(position.pixels, greaterThan(0));
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pump();
    expect(position.pixels, 0);
    expect(_stage(tester).motion.isMoving, isFalse);
  });

  testWidgets('new progress wakes settled goals even with the same ring', (
    tester,
  ) async {
    var data = _overview();
    await _open(tester, tier: MaterialMotionTier.low, overview: () => data);
    final motion = _stage(tester).motion;
    final level = motion.goals.first.level;
    final previous = level.value;
    final ring = ProfileFigures.of(data, _rhythm);
    data = _overview([..._songs, _song('New', 'Artist A', 25, 8)]);
    expect(ProfileFigures.of(data, _rhythm), ring);
    ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    ).invalidate(profileOverviewProvider);
    await tester.pumpAndSettle();
    expect(level.value, greaterThan(previous));
    expect(level.value, level.target);
    expect(motion.isMoving, isFalse);
  });

  testWidgets('a held face cannot choose its replacement after a refresh', (
    tester,
  ) async {
    var data = _overview();
    await _open(tester, tier: MaterialMotionTier.low, overview: () => data);
    final ring = _stage(tester).motion.ring;
    final finger = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('Genres')),
    );
    // Decades takes the place where the finger went down on Genres.
    data = _withoutGenres(data);
    ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    ).invalidate(profileOverviewProvider);
    await _run(tester, 150);
    expect(ring.figures.faces, isNot(contains(ProfileFace.genres)));
    await finger.up();
    await tester.pumpAndSettle();
    expect(ring.face, ProfileFace.day);
    await tester.tap(find.bySemanticsLabel('Decades'));
    await tester.pumpAndSettle();
    expect(ring.face, ProfileFace.decades);
  });

  for (final action in ['tap', 'swipe', 'pending swipe', 'long press']) {
    testWidgets('choosing another face cancels the old ring $action', (
      tester,
    ) async {
      await _open(tester, tier: MaterialMotionTier.low);
      final motion = _stage(tester).motion;
      final finger = await tester.startGesture(_firstSlice(tester));
      if (action == 'swipe') {
        await finger.moveBy(const Offset(-50, 0));
        await tester.pump();
        await finger.moveBy(const Offset(-85, 0));
        await tester.pump();
        expect(motion.held, isTrue);
      } else if (action == 'long press') {
        await tester.pump(const Duration(milliseconds: 240));
        expect(motion.ring.selected, isNonNegative);
      }
      await tester.tap(find.bySemanticsLabel('Week'));
      await tester.pump();
      expect(motion.ring.face, ProfileFace.week);
      expect(motion.held, isFalse);
      if (action == 'pending swipe') {
        await finger.moveBy(const Offset(-50, 0));
        await finger.moveBy(const Offset(-85, 0));
        expect(motion.held, isFalse);
      } else if (action == 'long press') {
        await finger.moveBy(const Offset(12, 0));
      }
      await finger.up();
      await tester.pumpAndSettle();
      expect(motion.held, isFalse);
      expect(motion.ring.face, ProfileFace.week);
      expect(motion.ring.selected, -1);
      expect(find.text('Weekend listener'), findsOneWidget);
    });
  }

  testWidgets('a refresh keeps old Day labels off the settled Week face', (
    tester,
  ) async {
    var data = _overview();
    await _open(tester, tier: MaterialMotionTier.mid, overview: () => data);
    final ring = _stage(tester).motion.ring;
    await tester.tap(find.bySemanticsLabel('Week'));
    await tester.pumpAndSettle();
    expect(ring.face, ProfileFace.week);
    expect(ring.leaving, isNull);
    data = _withoutGenres(data);
    ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    ).invalidate(profileOverviewProvider);
    // Inspect the new figures before the outgoing labels have faded.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(ring.figures.faces, isNot(contains(ProfileFace.genres)));
    expect(ring.face, ProfileFace.week);
    expect(ring.leaving, isNot(ProfileFace.day));
    await tester.pumpAndSettle();
    expect(find.text('Weekend listener'), findsOneWidget);
  });

  testWidgets('losing a face replaces its labels before the next paint', (
    tester,
  ) async {
    var data = _overview();
    await _open(tester, tier: MaterialMotionTier.mid, overview: () => data);
    final motion = _stage(tester).motion;
    motion.look((ring) => ring.show(ProfileFace.decades));
    await tester.pumpAndSettle();
    expect(motion.ring.figures.decades, hasLength(2));
    data = ProfileOverview(
      allTime: data.allTime,
      month: data.month,
      habits: data.habits,
    );
    ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    ).invalidate(profileOverviewProvider);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(motion.ring.figures.decades, isEmpty);
    expect(motion.ring.face, ProfileFace.day);
    expect(find.text('Night owl'), findsOneWidget);
  });

  testWidgets('the edge swipe catches the visible part of a growing page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _open(tester, tier: MaterialMotionTier.mid, settleMs: 100);
      final opening = _stage(tester).opening;
      final before = opening.value;
      expect(before, inExclusiveRange(0, .8));
      final finger = await tester.startGesture(const Offset(2, 260));
      await finger.moveBy(const Offset(35, 0));
      await tester.pump();
      expect(opening.value, inExclusiveRange(0, before));
      await finger.moveBy(const Offset(-35, 0));
      await tester.pump();
      expect(opening.value, closeTo(before, .001));
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(opening.value, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('the edge swipe keeps its distance through a resize', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _open(tester, tier: MaterialMotionTier.mid);
      final opening = _stage(tester).opening;
      final cancelled = await tester.startGesture(const Offset(2, 260));
      await cancelled.moveBy(const Offset(115, 0));
      await tester.pump(const Duration(milliseconds: 80));
      expect(opening.value, lessThan(1));
      await cancelled.cancel();
      await tester.pumpAndSettle();
      expect(opening.value, 1);
      expect(find.byType(ProfileStage), findsOneWidget);

      final finger = await tester.startGesture(const Offset(2, 260));
      await finger.moveBy(const Offset(160, 0));
      await tester.pump(const Duration(milliseconds: 150));
      final before = opening.value;
      expect(before, lessThan(1));
      tester.view.physicalSize = const Size(580, 892);
      await tester.pump();
      await finger.moveBy(const Offset(1, 0));
      await tester.pump(const Duration(milliseconds: 150));
      expect(opening.value, closeTo(before, .01));
      expect(opening.value, lessThanOrEqualTo(before));
      await finger.up();
      await tester.pumpAndSettle();
      expect(find.byType(ProfileStage), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a removed page gives the navigator its gestures back', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.mid);
    final route =
        ModalRoute.of(tester.element(find.byType(ProfileStage)))!
            as ProfileRoute;
    final navigator = route.navigator!;
    route.holdAt(.8);
    await tester.pump();
    expect(navigator.userGestureInProgress, isTrue);
    navigator.removeRoute(route);
    await tester.pump();
    await route.completed;
    expect(navigator.userGestureInProgress, isFalse);
  });

  testWidgets('opening the editor while swiping releases the page', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await _open(tester, tier: MaterialMotionTier.mid);
      final opening = _stage(tester).opening;
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final edit = await tester.startGesture(
        tester.getCenter(find.byTooltip('Edit profile')),
      );
      final back = await tester.startGesture(const Offset(2, 260));
      await back.moveBy(const Offset(74, 0));
      await tester.pump();
      expect(navigator.userGestureInProgress, isTrue);
      await edit.up();
      await tester.pump();
      await back.up();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(navigator.userGestureInProgress, isFalse);
      expect(opening.value, 1);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('reduced motion settles a live entrance and applies to Back', (
    tester,
  ) async {
    await _open(tester, settleMs: 100);
    final opening = _stage(tester).opening;
    expect(opening.status, AnimationStatus.forward);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(opening.status, AnimationStatus.completed);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(ProfileStage), findsNothing);
  });

  testWidgets('a covered profile pauses and resumes its drift', (tester) async {
    await _open(tester, tier: MaterialMotionTier.high);
    final motion = _stage(tester).motion;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      PageRouteBuilder(
        opaque: false,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await _run(tester, 600);
    final paused = motion.time;
    expect(motion.isMoving, isFalse);
    await _run(tester, 500);
    expect(motion.time, paused);
    navigator.pop();
    await _run(tester, 600);
    expect(motion.isMoving, isTrue);
    expect(motion.time, greaterThan(paused));
  });

  testWidgets('turning reduced motion on stops even a moving ring', (
    tester,
  ) async {
    await _open(tester);
    final motion = _stage(tester).motion;
    await tester.tap(find.bySemanticsLabel('Week'));
    await _run(tester, 100);
    expect(motion.ring.isSettling(), isTrue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _run(tester, 600);
    expect(motion.ring.isSettling(), isFalse);
    expect(motion.isMoving, isFalse);
    expect(find.text('Weekend listener'), findsOneWidget);
    final paused = motion.time;
    await _run(tester, 1000);
    expect(motion.time, paused);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await _run(tester, 500);
    expect(motion.time, greaterThan(paused));
  });

  testWidgets('reduced motion changes all six headlines in place', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester);
    final motion = _stage(tester).motion;
    for (final face in ProfileFace.values) {
      motion.look((ring) => ring.show(face));
      await tester.pump();
      expect(motion.ring.face, face);
      expect(motion.isMoving, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('jumping to the last charts with motion off paints them once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester);
    final motion = _stage(tester).motion;
    final position = Scrollable.of(
      tester.element(find.byType(ProfileGoals)),
    ).position;
    expect(motion.hasArrived(ProfilePart.ways), isFalse);
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(motion.since(ProfilePart.songs), greaterThan(1));
    expect(motion.since(ProfilePart.ways), greaterThan(1));
    expect(motion.isMoving, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows it without a drift', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester);
    await tester.pumpAndSettle();
    expect(find.text('Night owl'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  for (final size in const [Size(1280, 800), Size(900, 600)]) {
    testWidgets('a wide page keeps the ring beside the rest ($size)', (
      tester,
    ) async {
      await _open(tester, size: size);
      final ring = _stage(tester).plan;
      expect(ring.beside, isTrue);
      expect(
        tester.getTopLeft(find.byType(ProfileGoals)).dx,
        greaterThan(ring.middle.dx + ring.sum),
      );
      // The parts scroll, the ring stays.
      await tester.dragFrom(
        tester.getCenter(find.byType(ProfileGoals)),
        const Offset(0, -300),
      );
      await _run(tester, 600);
      expect(_stage(tester).scrolled.value, greaterThan(0));
      expect(find.text('Night owl').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Rewind has its room before it is read', (tester) async {
    final periods = Completer<List<ListeningRewindPeriod>>();
    await _open(tester, size: const Size(1280, 1400), periods: periods.future);
    double statistics() => tester
        .getSize(
          find.ancestor(
            of: find.text('Listening statistics'),
            matching: find.byType(ExpressivePressable),
          ),
        )
        .width;
    final before = statistics();
    expect(find.text('Rewind'), findsNothing);
    periods.complete([ListeningRewindPeriod.year]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(statistics(), before);
    // It comes in with a fade.
    final fade = find.ancestor(
      of: find.text('Rewind'),
      matching: find.byType(FadeTransition),
    );
    expect(
      tester.widget<FadeTransition>(fade.first).opacity.value,
      lessThan(1),
    );
    await _run(tester, 600);
    expect(statistics(), before);
  });

  testWidgets('a turned tablet starts with the ring', (tester) async {
    await _open(tester, size: const Size(1280, 800));
    await tester.drag(
      find.byType(ProfileSongs),
      const Offset(0, -400),
      warnIfMissed: false,
    );
    await _run(tester, 600);
    expect(_stage(tester).scrolled.value, greaterThan(30));
    tester.view.physicalSize = const Size(800, 1280);
    await _run(tester, 600);
    expect(_stage(tester).plan.beside, isFalse);
    expect(_stage(tester).scrolled.value, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the profile keeps its scroll position across short heights', (
    tester,
  ) async {
    await _open(
      tester,
      size: const Size(412, 493),
      tier: MaterialMotionTier.mid,
    );
    ScrollableState scrollable() =>
        Scrollable.of(tester.element(find.byType(ProfileStage)));
    final current = scrollable();
    current.position.jumpTo(320);
    await tester.pump();
    expect(current.position.pixels, 320);
    for (final height in [492.0, 493.0]) {
      tester.view.physicalSize = Size(412, height);
      await tester.pumpAndSettle();
      expect(scrollable().position.pixels, 320);
      expect(scrollable(), same(current));
    }
  });

  testWidgets('the name stays focused across short heights', (tester) async {
    await _open(
      tester,
      size: const Size(412, 493),
      tier: MaterialMotionTier.low,
    );
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    final name = find.byType(TextField);
    await tester.enterText(name, 'In progress');
    final editor = tester.state(find.byType(EditableText));
    tester.view.viewInsets = const FakeViewPadding(bottom: 175);
    for (final height in [492.0, 493.0]) {
      tester.view.physicalSize = Size(412, height);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(EditableText)), same(editor));
      expect(tester.widget<TextField>(name).focusNode!.hasFocus, isTrue);
      expect(find.text('In progress'), findsOneWidget);
      expect(tester.getBottomLeft(name).dy, lessThan(height - 175));
    }
  });

  testWidgets('the profile photo action stays within a short window', (
    tester,
  ) async {
    await _open(tester, size: const Size(800, 360));
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 1200);
    expect(find.text('Choose photo').hitTestable(), findsOneWidget);
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    await tester.dragFrom(const Offset(160, 100), const Offset(0, 210));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp('Shape')).hitTestable(),
      findsNWidgets(8),
    );
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(_stage(tester).scrolled.value, 0);
    expect(find.byTooltip('Edit profile').hitTestable(), findsOneWidget);
  });

  testWidgets('wrapped photo actions on a small phone stay reachable', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(
      tester,
      size: const Size(320, 400),
      tier: MaterialMotionTier.low,
      stored: const UserProfile(name: 'Listener', photoPath: 'photo.png'),
    );
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.text('Choose photo').hitTestable(), findsOneWidget);
    expect(find.text('Remove photo').hitTestable(), findsOneWidget);
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 140);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    expect(tester.getBottomLeft(find.text('Remove photo')).dy, lessThan(260));
    expect(tester.takeException(), isNull);
  });

  testWidgets('over a keyboard no shape hides under the header', (
    tester,
  ) async {
    await _open(tester, size: const Size(1280, 800));
    await tester.tap(find.byTooltip('Edit profile'));
    await _run(tester, 1200);
    expect(find.bySemanticsLabel(RegExp('Shape')), findsNWidgets(8));
    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await _run(tester, 1200);
    final header = tester.getBottomLeft(find.byTooltip('Cancel')).dy;
    final shapes = find.bySemanticsLabel(RegExp('Shape')).hitTestable();
    expect(shapes.evaluate().length, inInclusiveRange(3, 5));
    for (final shape in shapes.evaluate()) {
      final box = shape.renderObject! as RenderBox;
      expect(box.localToGlobal(Offset.zero).dy, greaterThan(header));
    }
    expect(
      tester.getBottomLeft(find.text('Choose photo')).dy,
      lessThan(800 - 330),
    );
    tester.view.viewInsets = FakeViewPadding.zero;
    await _run(tester, 1200);
    expect(
      find.bySemanticsLabel(RegExp('Shape')).hitTestable(),
      findsNWidgets(8),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tab reaches only the photo shapes above the keyboard', (
    tester,
  ) async {
    await _open(
      tester,
      size: const Size(1280, 800),
      tier: MaterialMotionTier.low,
    );
    await tester.tap(findByTooltip('Edit profile'));
    await tester.pumpAndSettle();
    final shapes = <int, FocusNode>{
      for (var i = 1; i <= 8; i++)
        i: Focus.of(
          tester.element(
            find
                .descendant(
                  of: find.bySemanticsLabel('Shape $i'),
                  matching: find.byType(CustomPaint),
                )
                .last,
          ),
          createDependency: false,
        ),
    };
    expect(shapes.values.toSet(), hasLength(8));
    Future<Set<int>> reachable() async {
      final visited = <int>{};
      for (var step = 0; step < 16; step++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        for (final entry in shapes.entries) {
          if (entry.value.hasFocus) visited.add(entry.key);
        }
      }
      return visited;
    }

    tester.view.viewInsets = const FakeViewPadding(bottom: 330);
    await tester.pumpAndSettle();
    final visible = {
      for (final i in shapes.keys)
        if (find
            .bySemanticsLabel('Shape $i')
            .hitTestable()
            .evaluate()
            .isNotEmpty)
          i,
    };
    expect(visible.length, inInclusiveRange(3, 5));
    expect(await reachable(), visible);
    expect(
      find.semantics.byLabel(RegExp(r'^Shape [1-8]$')),
      findsNWidgets(visible.length),
    );
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(await reachable(), shapes.keys.toSet());
  });

  for (final action in ['Save as playlist', 'Play', 'First']) {
    testWidgets('Edit cancels a held song action ($action)', (tester) async {
      final playback = _Playback();
      await _open(
        tester,
        size: const Size(1280, 900),
        tier: MaterialMotionTier.low,
        playback: playback,
      );
      final route = ModalRoute.of(tester.element(find.byType(ProfileStage)))!;
      final button = action == 'First'
          ? find.text(action)
          : findByTooltip(action);
      for (final release in ['same frame', 'in Edit', 'after Cancel']) {
        expect(button.hitTestable(), findsOneWidget);
        final finger = await tester.startGesture(tester.getCenter(button));
        await tester.tap(findByTooltip('Edit profile'));
        if (release == 'same frame') await finger.up();
        await tester.pump();
        if (release == 'in Edit') await finger.up();
        expect(route.isCurrent, isTrue);
        expect(playback.played, isEmpty);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        await tester.tap(findByTooltip('Cancel'));
        await tester.pumpAndSettle();
        if (release == 'after Cancel') await finger.up();
        expect(route.isCurrent, isTrue);
        expect(playback.played, isEmpty);
      }
      await tester.tap(button);
      if (action == 'Save as playlist') {
        expect(route.isCurrent, isFalse);
        route.navigator!.pop();
      } else {
        expect(playback.played, [action == 'First' ? 1 : 0]);
      }
      await tester.pumpAndSettle();
    });
  }

  for (final action in ['ring', 'swipe', 'artist', 'goal']) {
    testWidgets('editing cancels a pending $action before the next frame', (
      tester,
    ) async {
      final wide = action == 'artist' || action == 'goal';
      await _open(
        tester,
        size: wide ? const Size(1280, 900) : _phone,
        tier: MaterialMotionTier.low,
      );
      final motion = _stage(tester).motion;
      final target = switch (action) {
        'artist' => tester.getCenter(
          find.bySemanticsLabel(RegExp('^Artist B,')).hitTestable(),
        ),
        'goal' => tester.getCenter(
          find
              .descendant(
                of: find.byType(ProfileGoals),
                matching: find.byType(GestureDetector),
              )
              .first
              .hitTestable(),
        ),
        _ => _firstSlice(tester),
      };
      final finger = await tester.startGesture(target);
      if (action == 'swipe') {
        await finger.moveBy(const Offset(-50, 0));
        await finger.moveBy(const Offset(-85, 0));
        expect(motion.held, isTrue);
      }
      await tester.tap(find.byTooltip('Edit profile'));
      await finger.up();
      expect(motion.held, isFalse);
      expect(motion.ring.face, ProfileFace.day);
      expect(motion.ring.selected, -1);
      expect(motion.crowd.selected, 0);
      expect(motion.goals.first.flip.target, 0);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
    });
  }

  testWidgets('a held statistics card cannot open over the profile editor', (
    tester,
  ) async {
    await _open(tester, tier: MaterialMotionTier.low);
    final route = ModalRoute.of(tester.element(find.byType(ProfileStage)))!;
    final card = find.text('Listening statistics').hitTestable();
    Future<void> showCard() async {
      final position = Scrollable.of(
        tester.element(find.byType(ProfileGoals)),
      ).position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
    }

    for (final sameFrame in [true, false]) {
      await showCard();
      final finger = await tester.startGesture(tester.getCenter(card));
      await tester.tap(find.byTooltip('Edit profile'));
      if (!sameFrame) await tester.pump();
      await finger.up();
      expect(route.isCurrent, isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
    }
    await showCard();
    await tester.tap(card);
    expect(route.isCurrent, isFalse);
    route.navigator!.pop();
    await tester.pumpAndSettle();
  });

  testWidgets('a held Share is cancelled when editing starts', (tester) async {
    await _open(tester, tier: MaterialMotionTier.low);
    final share = find.byTooltip('Share profile');
    for (final sameFrame in [false, true]) {
      final finger = await tester.startGesture(tester.getCenter(share));
      await tester.tap(find.byTooltip('Edit profile'));
      if (!sameFrame) await tester.pump();
      await finger.up();
      await _run(tester, 600);
      expect(find.byType(ProfileShareScreen), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
    }

    await tester.tap(share);
    await _run(tester, 1500);
    expect(find.byType(ProfileShareScreen), findsOneWidget);
  });

  testWidgets('a held Share loses its action when recording turns off', (
    tester,
  ) async {
    await _open(tester);
    final providers = ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    );
    final share = find.byTooltip('Share profile');
    final finger = await tester.startGesture(tester.getCenter(share));
    providers
        .read(settingsProvider.notifier)
        .setListeningStatisticsEnabled(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(share.hitTestable(), findsNothing);
    await finger.up();
    await _run(tester, 500);
    expect(find.byType(ProfileShareScreen), findsNothing);
    expect(find.text('Recording is off'), findsOneWidget);
  });

  testWidgets('a held Share loses its action when listening is cleared', (
    tester,
  ) async {
    var data = _overview();
    await _open(tester, overview: () => data);
    final providers = ProviderScope.containerOf(
      tester.element(find.byType(ProfileStage)),
      listen: false,
    );
    final share = find.byTooltip('Share profile');
    final finger = await tester.startGesture(tester.getCenter(share));
    data = _nothing();
    providers.invalidate(profileOverviewProvider);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(share.hitTestable(), findsNothing);
    await finger.up();
    await _run(tester, 500);
    expect(find.byType(ProfileShareScreen), findsNothing);
    expect(find.text('Your first steps'), findsOneWidget);
  });

  testWidgets('Share opens the card', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Share profile'));
    await _run(tester, 1500);
    expect(find.byType(ProfileShareScreen), findsOneWidget);
  });
}
