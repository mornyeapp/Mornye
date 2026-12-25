import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/profile/profile_edit_stage.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_goals.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_route.dart';
import 'package:mornye/screens/settings/profile/profile_songs.dart';
import 'package:mornye/screens/settings/profile/profile_stage.dart';
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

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
ProfileOverview _overview() {
  final days = {
    '2026-11-14': 70 * _hour,
    '2026-11-16': 5 * _hour,
    '2026-11-17': 5 * _hour,
    '2026-11-18': 10 * _hour,
    '2026-11-19': 10 * _hour,
  };
  final all = _rewind(_songs, days);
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

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

/// Opens the profile over a page and lets it arrive.
Future<_Profile> _open(
  WidgetTester tester, {
  Size size = _phone,
  bool records = true,
  bool heard = true,
  UserProfile stored = const UserProfile(name: 'Example Name'),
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
          (ref) async => heard ? _overview() : _nothing(),
        ),
        profileRhythmProvider.overrideWith(
          (ref) async => heard ? _rhythm : const ProfileRhythm(),
        ),
        listeningRewindPeriodsProvider.overrideWith(
          (ref) async => [ListeningRewindPeriod.year],
        ),
        libraryCountsProvider.overrideWith(
          (ref, request) async => const QueueLibraryCounts(
            allTrackCount: 1523,
            albumCount: 140,
            singleTrackCount: 12,
          ),
        ),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        libraryBrowsePageLoaderProvider.overrideWithValue(
          (request) async => const LibraryBrowsePage([]),
        ),
        libraryArtistPictureProvider.overrideWith((ref, artist) async => null),
        shownSongsInLibraryProvider.overrideWith((ref, shown) async => []),
      ],
      child: MaterialApp(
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
  await _run(tester, 2500);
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

  testWidgets('a new listener sees the first goals', (tester) async {
    await _open(tester, heard: false);
    expect(find.text('Nice to meet you'), findsOneWidget);
    expect(find.text('Your first steps'), findsOneWidget);
    expect(find.byType(ProfileSongs), findsNothing);
    expect(find.byTooltip('Share profile'), findsNothing);
  });

  testWidgets('the page rests once nobody touches it', (tester) async {
    await _open(tester);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await _run(tester, 24000);
    expect(tester.binding.hasScheduledFrame, isFalse);
    // A touch wakes it.
    await tester.tapAt(_firstSlice(tester));
    await _run(tester, 200);
    expect(tester.binding.hasScheduledFrame, isTrue);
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
      await tester.drag(
        find.byType(ProfileSongs),
        const Offset(0, -300),
        warnIfMissed: false,
      );
      await _run(tester, 600);
      expect(find.text('Night owl').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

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

  testWidgets('Share opens the card', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Share profile'));
    await _run(tester, 1500);
    expect(find.byType(ProfileShareScreen), findsOneWidget);
  });
}
