import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageByteFormat, PictureRecorder;

import 'package:audio_service/audio_service.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playing_playlist_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/backend/native_backend_transport.dart';
import 'package:mornye/services/backend/rust_ffi_backend.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/services/music_player_service.dart' show SleepTimerMode;
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart' show showAppDialog;
import 'package:mornye/widgets/app_bottom_sheet.dart' show showAppBottomSheet;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_mark.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenu;
import 'package:mornye/widgets/desktop/desktop_airplay_button.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_downloads_button.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show DesktopListScope;
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/settings_group.dart' show SettingsItem;
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/expressive_playback_transport.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeGlassPanel;
import 'package:mornye/widgets/overflow_marquee.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_next_artwork_prewarmer.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

class _FakeController implements MusicPlayerController {
  final calls = <String>[];
  VoidCallback? onDismiss;

  /// What [dismiss] still waits for once the song is gone.
  Future<void>? dismissed;

  @override
  Future<void> dismiss() async {
    calls.add('dismiss');
    onDismiss?.call();
    await dismissed;
  }

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> seek(Duration position) async => calls.add('seek');

  @override
  Future<void> setShuffle(bool enabled) async => calls.add('shuffle $enabled');

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async =>
      calls.add('repeat ${mode.name}');

  @override
  SleepTimerMode get sleepTimerMode => SleepTimerMode.off;

  @override
  bool get sleepAtEndOfSong => false;

  @override
  DateTime? get sleepTimerEndsAt => null;

  @override
  bool get canSleepAtItemEnd => true;

  @override
  void setSleepTimer(Duration duration) =>
      calls.add('sleep ${duration.inMinutes}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

/// Marks the playlist that [playing] names.
class _PlayingPlaylist extends PlayingPlaylist {
  _PlayingPlaylist(this.playing);

  final ValueNotifier<String?> playing;

  @override
  String? build() {
    void follow() => state = playing.value;
    playing.addListener(follow);
    ref.onDispose(() => playing.removeListener(follow));
    return playing.value;
  }
}

class _RemotePlayback implements RemotePlayback {
  final volumeWrites = <double>[];

  @override
  String get name => 'Phone';

  @override
  Stream<RemoteTransfer?> get transfers => const Stream.empty();

  @override
  Stream<double> get volumes => Stream.value(0.5);

  @override
  Future<void> setVolume(double value) async => volumeWrites.add(value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _track = MediaItem(
  id: 'track',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 3),
);

final _playlist = UserPlaylistCollection(
  id: 'mix',
  name: 'Road trip',
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  tracks: const [],
);

const _libraryLinks = [
  DesktopSidebarLink(
    id: 'recent',
    icon: Icons.schedule,
    label: 'Recently Added',
  ),
  DesktopSidebarLink(id: 'albums', icon: Icons.album, label: 'Albums'),
];

List<DesktopDestination> _destinations() => [
  for (final tab in desktopDestinationTabs(showStore: true, showRadio: false))
    DesktopDestination(
      tab: tab,
      icon: Icons.circle_outlined,
      selectedIcon: Icons.circle,
      label: tab.name,
      watchCount: tab == ShellTab.library ? (_) => 2 : null,
    ),
];

void main() {
  late _FakeController controller;
  late List<double> volumeWrites;
  late List<ShellTab> selections;

  setUp(() {
    // The rail's menu button saves its state.
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    debugDesktopTitleBarInContentOverride = false;
    desktopSidebarCollapsed.value = false;
    desktopSidebarIcons.value = false;
    desktopSidebarWidthChoice.value = null;
    desktopSidebarDrawerOpen.value = false;
    desktopSidebarLink.value = null;
    desktopPlayerDismissed.value = false;
    desktopPlayerTucked.value = false;
    controller = _FakeController();
    volumeWrites = [];
    selections = [];
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
    desktopSidebarCollapsed.value = false;
    desktopSidebarIcons.value = false;
    desktopSidebarWidthChoice.value = null;
    desktopSidebarDrawerOpen.value = false;
    desktopSidebarLink.value = null;
    desktopPlayerDismissed.value = false;
  });

  List<Override> overrides({
    Stream<PlaybackState>? playback,
    List<UserPlaylistCollection>? playlists,
    MediaItem? item = _track,
    Stream<MediaItem?>? mediaItems,
    bool playing = false,
    bool loading = false,
    bool linkAvailable = false,
    RemotePlayback? remote,
    String playerMode = 'internal',
    bool playerExpanded = false,
    UserProfile profile = const UserProfile(name: 'Ada Lovelace'),
  }) => [
    settingsProvider.overrideWith(
      () => FixedSettingsNotifier(
        AppSettings(
          playerMode: playerMode,
          desktopPlayerExpanded: playerExpanded,
        ),
      ),
    ),
    currentMediaItemProvider.overrideWithBuild(
      (ref, notifier) => mediaItems ?? Stream.value(item),
    ),
    playbackStateProvider.overrideWith(
      (ref) =>
          playback ??
          Stream.value(
            PlaybackState(
              playing: playing,
              processingState: loading
                  ? AudioProcessingState.buffering
                  : AudioProcessingState.ready,
            ),
          ),
    ),
    activeRemotePlaybackProvider.overrideWithValue(remote),
    linkDevicesAvailableProvider.overrideWithValue(linkAvailable),
    musicPlayerControllerProvider.overrideWithValue(controller),
    systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
    systemVolumeWriterProvider.overrideWithValue((value) async {
      volumeWrites.add(value);
    }),
    desktopSidebarPlaylistsProvider.overrideWithValue(playlists ?? [_playlist]),
    desktopSidebarProfileProvider.overrideWithValue(profile),
    playerCollectionTrackProvider.overrideWith(
      (ref, item) async => Track(
        id: item.id,
        name: item.title,
        artistName: item.artist ?? '',
        albumName: item.album ?? '',
        duration: item.duration?.inSeconds ?? 0,
      ),
    ),
    libraryCollectionsProvider.overrideWith(_Collections.new),
  ];

  /// The colors asked of a native title bar, as on Windows.
  List<int> titleBarColors(WidgetTester tester) {
    final sent = <int>[];
    const channel = MethodChannel('com.zarz.mornye/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    debugDesktopNativeTitleBarColoredOverride = true;
    DesktopTitleBarColor.debugReset();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setTitleBarColor') {
        sent.add((call.arguments as Map)['color'] as int);
      }
      return null;
    });
    addTearDown(() {
      debugDesktopNativeTitleBarColoredOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });
    return sent;
  }

  Future<void> pumpShell(
    WidgetTester tester, {
    required bool mornye,
    required double width,
    Stream<PlaybackState>? playback,
    ShellTab selected = ShellTab.home,
    MediaItem? item = _track,
    Stream<MediaItem?>? mediaItems,
    bool playing = false,
    bool loading = false,
    bool linkAvailable = false,
    RemotePlayback? remote,
    String playerMode = 'internal',
    bool playerExpanded = false,
    List<DesktopSidebarLink> libraryLinks = const [],
    List<UserPlaylistCollection>? playlists,
    ValueChanged<String>? onOpenLibraryLink,
    VoidCallback? onOpenProfile,
    UserProfile profile = const UserProfile(name: 'Ada Lovelace'),
    Widget? nowPlaying,
    bool? reducedMotion,
    double? interfaceSize,
    String? nextCover,
    int? downloads,
    bool settle = true,
    String? airPlayPlayerId,
    TextDirection? direction,
    Widget body = const Center(child: Text('content')),
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides(
            playback: playback,
            playlists: playlists,
            item: item,
            mediaItems: mediaItems,
            playing: playing,
            loading: loading,
            linkAvailable: linkAvailable,
            remote: remote,
            profile: profile,
            playerMode: playerMode,
            playerExpanded: playerExpanded,
          ),
          if (airPlayPlayerId != null)
            desktopAirPlayPlayerProvider.overrideWithValue(airPlayPlayerId),
          if (nextCover != null)
            nextQueueArtUriProvider.overrideWithValue(nextCover),
          if (downloads != null)
            downloadQueueLookupProvider.overrideWithValue(
              DownloadQueueLookup.fromItems([
                for (var i = 0; i < downloads; i++)
                  DownloadItem(
                    id: 'download $i',
                    track: Track(
                      id: 'download $i',
                      name: 'Download $i',
                      artistName: 'An artist',
                      albumName: 'An album',
                      duration: 180,
                    ),
                    service: 'example',
                    createdAt: DateTime(2026),
                  ),
              ]),
            ),
        ],
        child: MaterialApp(
          theme: mornye
              ? MornyeTheme.build(Brightness.light)
              : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) {
            Widget motion(BuildContext context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reducedMotion),
              child: Directionality(
                textDirection: direction ?? Directionality.of(context),
                child: AppScaffoldMessenger(child: child!),
              ),
            );
            final scale = interfaceSize;
            return scale == null
                ? motion(context)
                : AdaptiveUiScaler(
                    userScale: scale,
                    child: Builder(builder: motion),
                  );
          },
          home: Scaffold(
            body: DesktopShellLayout(
              destinations: _destinations(),
              selected: selected,
              onSelected: selections.add,
              libraryLinks: libraryLinks,
              onOpenLibraryLink: onOpenLibraryLink,
              onOpenProfile: onOpenProfile,
              nowPlaying: nowPlaying ?? const DesktopNowPlaying(),
              body: body,
            ),
          ),
        ),
      ),
    );
    if (loading) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    } else if (settle) {
      await tester.pumpAndSettle();
    }
  }

  /// The card of the Material player.
  final island = find.byKey(const ValueKey('desktop-player-island'));

  /// The system's AirPlay views: how many were made, what each was asked,
  /// and a way to have the newest one show or close its list.
  ({
    List<int> made,
    List<MethodCall> calls,
    Future<void> Function(bool) present,
  })
  mockAirPlay(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    final made = <int>[];
    final calls = <MethodCall>[];
    late MethodChannel picker;
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final args = call.arguments as Map;
        final channel = MethodChannel('${args['viewType']}/${args['id']}');
        made.add(args['id'] as int);
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        picker = channel;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    });
    return (
      made: made,
      calls: calls,
      present: (open) => messenger.handlePlatformMessage(
        picker.name,
        picker.codec.encodeMethodCall(MethodCall('presenting', open)),
        (_) {},
      ),
    );
  }

  /// Rests a mouse on the Material player's title, which opens it.
  Future<TestGesture> openIsland(
    WidgetTester tester, {
    bool settle = true,
  }) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getRect(island).centerLeft + const Offset(90, 0));
    await tester.pump(const Duration(milliseconds: 100));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    return mouse;
  }

  /// The Material rail's selection fill.
  final railIndicator = find.byKey(const ValueKey('desktop-rail-indicator'));
  final railPanel = find.byKey(const ValueKey('desktop-rail-panel'));

  /// The selection fills centred on [row], a rail destination or row.
  Finder fillOn(WidgetTester tester, Finder row) =>
      find.byElementPredicate((element) {
        if (!railIndicator.evaluate().contains(element)) return false;
        final box = element.renderObject! as RenderBox;
        final centre = box.localToGlobal(box.size.center(Offset.zero));
        return tester.getRect(row).contains(centre);
      });

  /// The selection fills over [tab]'s rail destination.
  Finder fillFinder(WidgetTester tester, ShellTab tab) =>
      fillOn(tester, find.byKey(ValueKey('desktop-rail:${tab.name}')));

  /// The colour of the one selection fill over [tab].
  Color fillOver(WidgetTester tester, ShellTab tab) =>
      (tester.widget<DecoratedBox>(fillFinder(tester, tab)).decoration
              as ShapeDecoration)
          .color!;

  /// The page shown in the content pane.
  Finder contentPage() => find
      .ancestor(of: find.text('content'), matching: find.byType(Center))
      .first;

  void expectNoTouchNavigation() {
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(FloatingNavigationBar), findsNothing);
    expect(find.byType(MornyeBottomBar), findsNothing);
    expect(find.byType(MiniPlayer), findsNothing);
  }

  testWidgets(
    'AirPlay keeps the Material player open while the pointer visits the native menu',
    (tester) async {
      final airPlay = mockAirPlay(tester);
      await pumpShell(
        tester,
        mornye: false,
        width: 1500,
        airPlayPlayerId: 'music-player',
      );
      final picker = find.byType(AppKitView);
      final rest = tester.getSize(island);
      expect(picker, findsNothing);
      final mouse = await openIsland(tester);
      final open = tester.getSize(island);
      expect(open.width, greaterThan(rest.width));
      expect(picker, findsOneWidget);
      await airPlay.present(true);
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.getSize(island), open);
      await airPlay.present(false);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.getSize(island), rest);
      // It fades with the controls beside it, so it cannot leave before them.
      expect(picker, findsOneWidget);
      expect(airPlay.made, hasLength(1));
    },
  );

  testWidgets('AirPlay is a button of the Material player in its colours', (
    tester,
  ) async {
    final airPlay = mockAirPlay(tester);
    Future<void> pump(String player) => pumpShell(
      tester,
      mornye: false,
      width: 1500,
      playerExpanded: true,
      airPlayPlayerId: player,
    );
    await pump('current-deck');
    final button = find.byKey(const ValueKey('desktop-player-airplay'));
    expect(findByTooltip('AirPlay'), findsOneWidget);
    expect(
      tester.getSize(button),
      tester.getSize(find.byKey(const ValueKey('desktop-player-more'))),
    );
    final scheme = Theme.of(tester.element(button)).colorScheme;
    expect(tester.widget<AppKitView>(find.byType(AppKitView)).creationParams, {
      'playerId': 'current-deck',
      'dark': false,
      'color': scheme.onSurfaceVariant.toARGB32(),
      'active': scheme.primary.toARGB32(),
    });

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(airPlay.calls.map((call) => call.method), ['open']);
    // The press that closes the list lands on the button too.
    await airPlay.present(true);
    final press = await tester.startGesture(tester.getCenter(button));
    await airPlay.present(false);
    await press.up();
    await tester.pumpAndSettle();
    expect(airPlay.calls, hasLength(1));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(airPlay.calls, hasLength(2));

    // The next song's player moves into the same view, which never blinks.
    airPlay.calls.clear();
    await pump('next-deck');
    expect(airPlay.made, hasLength(1));
    expect(airPlay.calls.single.method, 'update');
    expect(
      airPlay.calls.single.arguments,
      containsPair('playerId', 'next-deck'),
    );
  });

  testWidgets(
    'AirPlay leaves the Material player its volume and moves to More',
    (tester) async {
      final airPlay = mockAirPlay(tester);
      final button = find.byKey(const ValueKey('desktop-player-airplay'));
      Future<void> resize(double width) async {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
      }

      // The volume shows at the same widths as on a computer without AirPlay.
      const widths = [1500.0, 1280.0, 1150.0, 1000.0, 850.0, 700.0, 620.0];
      Future<List<bool>> volumes({String? player}) async {
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpShell(
          tester,
          mornye: false,
          width: widths.first,
          playerExpanded: true,
          airPlayPlayerId: player,
        );
        final shown = <bool>[];
        for (final width in widths) {
          await resize(width);
          shown.add(find.byType(PlayerVolumeControl).evaluate().isNotEmpty);
        }
        return shown;
      }

      final before = await volumes();
      expect(before, containsAll([true, false]));
      expect(await volumes(player: 'current-deck'), before);

      for (final width in widths) {
        await resize(width);
        final more = find.byKey(const ValueKey('desktop-player-more'));
        await tester.tap(more);
        await tester.pumpAndSettle();
        final row = find.text('AirPlay');
        final onIsland = button.evaluate().isNotEmpty;
        expect(row, onIsland ? findsNothing : findsOneWidget, reason: '$width');
        expect(find.byType(AppKitView), findsOneWidget);
        if (onIsland) {
          expect(find.byType(PlayerVolumeControl), findsOneWidget);
          await tester.tapAt(Offset.zero);
        } else {
          airPlay.calls.clear();
          await tester.tap(row);
          await tester.pumpAndSettle();
          expect(airPlay.calls.last.method, 'open');
          expect(
            tester.getRect(find.byType(AppKitView)).center,
            tester.getRect(more).center,
          );
        }
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final mornye in [false, true]) {
    testWidgets('paused desktop player dismisses and returns for a new song '
        '($mornye)', (tester) async {
      final items = StreamController<MediaItem?>();
      addTearDown(items.close);
      controller.onDismiss = () => items.add(null);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 900,
        mediaItems: items.stream,
      );
      items.add(_track);
      await tester.pumpAndSettle();
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await tester.pumpAndSettle();
      // Both offer it in their More.
      expect(findByTooltip('Dismiss'), findsNothing);
      if (!mornye) await openIsland(tester);
      await tester.tap(find.byKey(const ValueKey('desktop-player-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();

      expect(controller.calls, ['dismiss']);
      expect(find.byType(DesktopPlayerBar), findsNothing);
      expect(desktopInspectorPanel.value, isNull);
      expect(desktopNowPlayingOpen.value, isFalse);
      expect(tester.getSize(contentPage()).height, 800);
      expect(
        MediaQuery.paddingOf(tester.element(find.text('content'))).bottom,
        0,
      );

      items.add(_track.copyWith(id: 'next', title: 'Another song'));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopPlayerBar), findsOneWidget);
      expect(find.text('Another song'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    for (final state in ['playing', 'loading', 'remote', 'idle']) {
      testWidgets('desktop player cannot dismiss $state playback ($mornye)', (
        tester,
      ) async {
        await pumpShell(
          tester,
          mornye: mornye,
          width: 900,
          item: state == 'idle' ? null : _track,
          playing: state == 'playing',
          loading: state == 'loading',
          remote: state == 'remote' ? _RemotePlayback() : null,
        );
        // A loading spinner never settles, so these pump a set time.
        if (!mornye) await openIsland(tester, settle: false);
        if (!mornye || state != 'idle') {
          await tester.tap(find.byKey(const ValueKey('desktop-player-more')));
          await tester.pump(const Duration(milliseconds: 400));
          expect(find.text('Downloads'), findsOneWidget);
          expect(find.text('Dismiss'), findsNothing);
          await tester.tapAt(Offset.zero);
          await tester.pump(const Duration(milliseconds: 400));
        }
        expect(controller.calls, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('external mode removes desktop player surfaces ($mornye)', (
      tester,
    ) async {
      desktopNowPlayingOpen.value = true;
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      addTearDown(() {
        desktopNowPlayingOpen.value = false;
        desktopInspectorPanel.value = null;
      });
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        playerMode: 'external',
      );
      expect(find.byType(DesktopPlayerBar), findsNothing);
      expect(find.byKey(const ValueKey('desktop-now-playing')), findsNothing);
      expect(find.byType(DesktopInspector), findsNothing);
      expect(find.text('A song'), findsNothing);
      expect(tester.getSize(contentPage()).height, 800);
      expect(
        MediaQuery.paddingOf(tester.element(find.text('content'))).bottom,
        0,
      );
      expect(tester.takeException(), isNull);
    });

    double nowPlayingOpacity(WidgetTester tester) => tester
        .widget<Opacity>(find.byKey(const ValueKey('desktop-now-playing-fade')))
        .opacity;

    double nowPlayingRise(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(const ValueKey('desktop-now-playing'))).dy;

    testWidgets('Now Playing fades in over the shell and out again '
        '($mornye)', (tester) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        nowPlaying: const ColoredBox(color: Colors.black),
      );

      desktopNowPlayingOpen.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      if (mornye) {
        // Opaque, and still low in the window a fifth of the way in.
        expect(
          find.byKey(const ValueKey('desktop-now-playing-fade')),
          findsNothing,
        );
        expect(nowPlayingRise(tester), inExclusiveRange(600, 800));
      } else {
        expect(nowPlayingOpacity(tester), greaterThan(0));
        expect(nowPlayingOpacity(tester), lessThan(1));
        expect(nowPlayingRise(tester), greaterThan(0));
      }
      // The shell keeps painting under the entrance.
      expect(find.text('content'), findsOneWidget);

      if (mornye) {
        // Half way in time is half way up, eased over 300 ms.
        await tester.pump(const Duration(milliseconds: 100));
        expect(nowPlayingRise(tester), closeTo(400, 1));
      }
      await tester.pumpAndSettle();
      if (!mornye) expect(nowPlayingOpacity(tester), 1);
      expect(nowPlayingRise(tester), 0);
      expect(find.text('content'), findsNothing);

      desktopNowPlayingOpen.value = false;
      await tester.pump();
      expect(find.text('content'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 80));
      if (mornye) {
        expect(nowPlayingRise(tester), inExclusiveRange(0, 400));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const ValueKey('desktop-now-playing')), findsOne);
        await tester.pump(const Duration(milliseconds: 30));
      } else {
        expect(nowPlayingOpacity(tester), lessThan(1));
        // The exit is shorter than the entrance.
        await tester.pump(const Duration(milliseconds: 130));
      }
      expect(find.byKey(const ValueKey('desktop-now-playing')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    if (!mornye) {
      testWidgets('Now Playing opened again while it leaves goes on from '
          'what shows', (tester) async {
        addTearDown(() => desktopNowPlayingOpen.value = false);
        await pumpShell(
          tester,
          mornye: mornye,
          width: 1400,
          nowPlaying: const ColoredBox(color: Colors.black),
        );
        desktopNowPlayingOpen.value = true;
        await tester.pumpAndSettle();
        desktopNowPlayingOpen.value = false;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        final opacity = nowPlayingOpacity(tester);
        final rise = nowPlayingRise(tester);
        expect(opacity, inExclusiveRange(0, 0.9));
        desktopNowPlayingOpen.value = true;
        await tester.pump();
        expect(nowPlayingOpacity(tester), closeTo(opacity, 0.001));
        expect(nowPlayingRise(tester), closeTo(rise, 0.01));
        await tester.pump(const Duration(milliseconds: 60));
        expect(nowPlayingOpacity(tester), greaterThan(opacity));
        await tester.pumpAndSettle();
        expect(nowPlayingOpacity(tester), 1);
        expect(nowPlayingRise(tester), 0);
      });
    }

    testWidgets(
      'Now Playing keeps focus and visibility stable while moving ($mornye)',
      (tester) async {
        addTearDown(() => desktopNowPlayingOpen.value = false);
        await pumpShell(
          tester,
          mornye: mornye,
          width: 1400,
          nowPlaying: const ColoredBox(color: Colors.black),
        );
        desktopNowPlayingOpen.value = true;
        await tester.pump();
        final player = find.byKey(const ValueKey('desktop-now-playing'));
        final wrappers = {
          ...find
              .ancestor(of: player, matching: find.byType(ExcludeFocus))
              .evaluate(),
          ...find
              .ancestor(
                of: find.text('content'),
                matching: find.byType(Visibility),
              )
              .evaluate(),
        };
        expect(wrappers, isNotEmpty);
        var builds = 0;
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (wrappers.contains(element)) builds++;
        };
        addTearDown(() => debugOnRebuildDirtyWidget = previous);
        final rise = nowPlayingRise(tester);
        for (var frame = 0; frame < 24; frame++) {
          await tester.pump(const Duration(microseconds: 8333));
        }
        expect(nowPlayingRise(tester), lessThan(rise));
        expect(find.text('content'), findsOneWidget);
        expect(builds, 0);
        await tester.pumpAndSettle();
        expect(find.text('content'), findsNothing);
      },
    );

    testWidgets('Now Playing can follow how far it has opened ($mornye)', (
      tester,
    ) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      Animation<double>? progress;
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        nowPlaying: Builder(
          builder: (context) {
            progress = DesktopNowPlayingProgress.of(context);
            return const ColoredBox(color: Colors.black);
          },
        ),
      );

      desktopNowPlayingOpen.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(progress, isNotNull);
      expect(progress!.value, inExclusiveRange(0, 1));
      expect(progress!.status, AnimationStatus.forward);
      await tester.pumpAndSettle();
      expect(progress!.value, 1);

      desktopNowPlayingOpen.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(progress!.status, AnimationStatus.reverse);
      await tester.pumpAndSettle();
      expect(progress!.value, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Esc during the Now Playing entrance fades out from where it '
        'is ($mornye)', (tester) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        nowPlaying: const ColoredBox(color: Colors.black),
      );

      desktopNowPlayingOpen.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final opacity = mornye ? 1.0 : nowPlayingOpacity(tester);
      final rise = nowPlayingRise(tester);
      expect(dismissDesktopPlayerLayer(1400), isTrue);
      await tester.pump();
      if (!mornye) expect(nowPlayingOpacity(tester), closeTo(opacity, 0.01));
      expect(nowPlayingRise(tester), rise);
      await tester.pump(const Duration(milliseconds: 16));
      if (mornye) {
        // It turns back down from where it was.
        expect(nowPlayingRise(tester), greaterThan(rise));
      } else {
        expect(nowPlayingOpacity(tester), lessThan(opacity));
      }

      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop-now-playing')), findsNothing);
      expect(find.text('content'), findsOneWidget);
    });

    testWidgets('focus leaves the shell as soon as Now Playing opens '
        '($mornye)', (tester) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        nowPlaying: const ColoredBox(color: Colors.black),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final shellFocus = FocusManager.instance.primaryFocus!;
      expect(
        shellFocus.context!.findAncestorWidgetOfExactType<DesktopShellLayout>(),
        isNotNull,
      );

      desktopNowPlayingOpen.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // Still mid-entrance, with the shell painted underneath.
      expect(find.text('content'), findsOneWidget);
      expect(shellFocus.hasPrimaryFocus, isFalse);

      await tester.pumpAndSettle();
      desktopNowPlayingOpen.value = false;
      await tester.pump();
      // The shell takes focus again while Now Playing leaves.
      shellFocus.requestFocus();
      await tester.pump();
      expect(shellFocus.hasPrimaryFocus, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('the Downloads popover opens and closes at once ($mornye)', (
      tester,
    ) async {
      await pumpShell(tester, mornye: mornye, width: 1400, downloads: 2);
      final button = find.byKey(const ValueKey('desktop-downloads-button'));
      // The Mornye capsule keeps downloads in its More.
      if (mornye) {
        expect(button, findsNothing);
        return;
      }
      double popoverOpacity() => tester
          .widgetList<FadeTransition>(
            find.ancestor(
              of: find.byType(DesktopDownloadsPopover),
              matching: find.byType(FadeTransition),
            ),
          )
          .fold(1.0, (opacity, fade) => opacity * fade.opacity.value);

      await openIsland(tester);
      await tester.tap(button);
      await tester.pump();
      expect(find.byType(DesktopDownloadsPopover), findsOneWidget);
      expect(popoverOpacity(), 1);

      await tester.tap(button);
      await tester.pump();
      expect(find.byType(DesktopDownloadsPopover), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion swaps Now Playing at once ($mornye)', (
      tester,
    ) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        nowPlaying: const ColoredBox(color: Colors.black),
        reducedMotion: true,
      );

      desktopNowPlayingOpen.value = true;
      await tester.pump();
      expect(nowPlayingOpacity(tester), 1);
      expect(nowPlayingRise(tester), 0);
      expect(find.text('content'), findsNothing);

      desktopNowPlayingOpen.value = false;
      await tester.pump();
      expect(find.byKey(const ValueKey('desktop-now-playing')), findsNothing);
      expect(find.text('content'), findsOneWidget);
    });

    testWidgets('Reduce Motion settles Now Playing mid-entry and mid-exit '
        '($mornye)', (tester) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      addTearDown(() => desktopNowPlayingOpen.value = false);
      final shellFocus = FocusNode();
      addTearDown(shellFocus.dispose);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        body: Focus(focusNode: shellFocus, child: const Text('content')),
        nowPlaying: const ColoredBox(color: Colors.black),
      );
      shellFocus.requestFocus();
      await tester.pump();
      expect(shellFocus.hasPrimaryFocus, isTrue);
      final player = find.byKey(const ValueKey('desktop-now-playing'));

      desktopNowPlayingOpen.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final motion = tester
          .widget<DesktopNowPlayingProgress>(
            find.byType(DesktopNowPlayingProgress),
          )
          .progress;
      expect(motion.value, inExclusiveRange(0, 1));
      const reduce = FakeAccessibilityFeatures(disableAnimations: true);
      dispatcher.accessibilityFeaturesTestValue = reduce;
      await tester.pump();
      expect(motion.value, 1);
      expect(nowPlayingRise(tester), 0);
      expect(shellFocus.hasPrimaryFocus, isFalse);
      expect(find.text('content'), findsNothing);

      dispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      desktopNowPlayingOpen.value = false;
      await tester.pump();
      shellFocus.requestFocus();
      await tester.pump(const Duration(milliseconds: 50));
      expect(motion.value, inExclusiveRange(0, 1));
      dispatcher.accessibilityFeaturesTestValue = reduce;
      await tester.pump();
      expect(motion.value, 0);
      expect(player, findsNothing);
      expect(find.text('content'), findsOneWidget);
      expect(shellFocus.hasPrimaryFocus, isTrue);
    });

    testWidgets('AirPlay sits beside the volume control and follows the '
        'player bar on resize ($mornye)', (tester) async {
      mockAirPlay(tester);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1500,
        playerExpanded: true,
        airPlayPlayerId: 'current-deck',
      );
      await tester.pumpAndSettle();
      final picker = find.byType(AppKitView);
      final view = tester.widget<AppKitView>(picker);
      expect(view.viewType, 'com.zarz.mornye/airplay');
      expect(view.creationParams, containsPair('playerId', 'current-deck'));
      final volume = mornye
          ? find.byKey(const ValueKey('desktop-player-volume'))
          : find.byType(PlayerVolumeControl);
      final position = tester.getRect(picker);
      final speaker = tester.getRect(volume);
      expect(position.overlaps(speaker), isFalse);
      expect(position.center.dy, closeTo(speaker.center.dy, 3));
      for (final width in [1000.0, 800.0, 680.0, 615.0, 1500.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        if (mornye || width == 1500) expect(picker, findsOneWidget);
      }
    });

    testWidgets('a resize keeps the sidebar, inspector and player controls '
        '($mornye)', (tester) async {
      addTearDown(() => desktopInspectorPanel.value = null);
      await pumpShell(tester, mornye: mornye, width: 1500);
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await tester.pumpAndSettle();
      final kept = [
        find.byType(mornye ? DesktopSidebar : DesktopNavigationRail),
        find.byType(DesktopInspector),
        if (!mornye) find.byType(ExpressivePlaybackTransport),
      ];
      final before = [for (final finder in kept) tester.widget(finder)];
      for (var step = 1; step <= 5; step++) {
        tester.view.physicalSize = Size(1500 - step * 40.0, 800);
        await tester.pump();
      }
      expect([for (final finder in kept) tester.widget(finder)], before);
      expect(tester.takeException(), isNull);
      if (mornye) return;

      // The rail collapses below its breakpoint; the inspector floats once
      // the page beside it would be narrower than 560 dp.
      tester.view.physicalSize = const Size(900, 800);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('desktop-inspector-overlay')),
          matching: find.byType(DesktopInspector),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<DesktopNavigationRail>(find.byType(DesktopNavigationRail))
            .extended,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });
  }

  group('Material shell', () {
    testWidgets('Now Playing shows the held volume level inside the window', (
      tester,
    ) async {
      addTearDown(() => desktopNowPlayingOpen.value = false);
      await pumpShell(tester, mornye: false, width: 1080);
      desktopNowPlayingOpen.value = true;
      await tester.pumpAndSettle();

      final slider = find.descendant(
        of: find.byKey(const ValueKey('desktop-now-playing')),
        matching: find.byType(AppSlider),
      );
      final center = tester.getCenter(slider);
      final finger = await tester.startGesture(center);
      await finger.moveBy(const Offset(20, 0));
      await tester.pump();
      final value = tester.widget<AppSlider>(slider).value;
      final level = find.text('${(value * 100).round()}%');
      expect(level, findsOneWidget);
      // The title bar row has no room above it, so the level opens below.
      final rect = tester.getRect(level);
      expect(rect.top, greaterThan(center.dy));
      expect(rect.bottom, lessThanOrEqualTo(800));
      await finger.up();
      await tester.pumpAndSettle();
      expect(level, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a native title bar takes the window color around the rail', (
      tester,
    ) async {
      final sent = titleBarColors(tester);
      await pumpShell(tester, mornye: false, width: 1400);
      await tester.pump();

      final window = Theme.of(
        tester.element(find.byType(DesktopNavigationRail)),
      ).colorScheme.surface;
      expect(sent.last, window.toARGB32() & 0xffffff);
    });

    for (final width in [800.0, 900.0]) {
      for (final playing in [false, true]) {
        for (final link in [false, true]) {
          testWidgets(
            'player controls fit at $width (playing: $playing, Link: $link)',
            (tester) async {
              await pumpShell(
                tester,
                mornye: false,
                width: width,
                playing: playing,
                linkAvailable: link,
              );
              await openIsland(tester);
              expect(tester.takeException(), isNull);
              final bar = tester.getRect(island);
              void expectInBar(Finder button) {
                expect(button, findsOneWidget);
                final rect = tester.getRect(button);
                expect(rect.left, greaterThanOrEqualTo(bar.left));
                expect(rect.right, lessThanOrEqualTo(bar.right));
                expect(rect.top, greaterThanOrEqualTo(bar.top));
                expect(rect.bottom, lessThanOrEqualTo(bar.bottom));
              }

              // The rarer controls wait in the More menu, with the ones the
              // card has no room for.
              final folded = <String>[
                'Mini Player',
                if (link) 'Devices',
                'Downloads',
                'Cast to TV',
                if (!playing) 'Dismiss',
              ];
              for (final (key, label) in [
                ('desktop-player-lyrics', 'Lyrics'),
                ('desktop-player-up-next', 'Up next'),
                ('desktop-player-shuffle', 'Shuffle'),
                ('desktop-player-repeat', 'Repeat off'),
              ]) {
                final button = find.byKey(ValueKey(key));
                if (button.evaluate().isEmpty) {
                  folded.add(label);
                } else {
                  expectInBar(button);
                }
              }
              await tester.tap(findByTooltip('Next track (Ctrl+Right)'));
              expect(controller.calls, ['next']);
              final more = find.byKey(const ValueKey('desktop-player-more'));
              expectInBar(more);
              await tester.tap(more);
              await tester.pumpAndSettle();
              for (final label in folded) {
                expect(find.text(label), findsOneWidget, reason: label);
              }
              if (playing) {
                expect(find.text('Dismiss'), findsNothing);
              } else {
                await tester.tap(find.text('Dismiss'));
                await tester.pumpAndSettle();
                expect(controller.calls, ['next', 'dismiss']);
              }
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }

    Future<ValueNotifier<ShellTab>> pumpRail(
      WidgetTester tester, {
      required bool extended,
    }) async {
      final selected = ValueNotifier(ShellTab.home);
      addTearDown(selected.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [desktopSidebarProfileProvider.overrideWithValue(null)],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.centerLeft,
                child: ValueListenableBuilder<ShellTab>(
                  valueListenable: selected,
                  builder: (context, tab, _) => DesktopNavigationRail(
                    destinations: _destinations(),
                    selected: tab,
                    onSelected: (_) {},
                    extended: extended,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return selected;
    }

    for (final extended in [true, false]) {
      final mode = extended ? 'expanded' : 'collapsed';
      testWidgets('the rail selection travels within a group ($mode)', (
        tester,
      ) async {
        final selected = await pumpRail(tester, extended: extended);
        Rect row(ShellTab tab) =>
            tester.getRect(find.byKey(ValueKey('desktop-rail:${tab.name}')));
        expect(railIndicator, findsOneWidget);
        final full = tester.getRect(railIndicator);
        // One stadium in both widths, a circle while collapsed, as far from
        // the panel's side as from its end: the two curves run parallel.
        expect(full.height, 56);
        expect(full.width, extended ? desktopSidebarWidth - 40 : 56);
        expect(full.center.dy, closeTo(row(ShellTab.home).center.dy, 0.5));
        final panel = tester.getRect(railPanel);
        expect(full.left - panel.left, 8);
        expect(panel.right - full.right, 8);
        expect(panel.bottom - row(ShellTab.settings).bottom, 7);

        // Down: one solid fill stretches, its lower edge in front.
        selected.value = ShellTab.library;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(railIndicator, findsOneWidget);
        final down = tester.getRect(railIndicator);
        expect(down.width, full.width);
        expect(down.height, greaterThan(full.height));
        expect(down.top, greaterThanOrEqualTo(full.top));
        expect(
          (tester.widget<DecoratedBox>(railIndicator).decoration
                  as ShapeDecoration)
              .color!
              .a,
          1,
        );
        await tester.pumpAndSettle();
        final library = tester.getRect(railIndicator);
        expect(library.size, full.size);
        expect(library.center.dy, closeTo(row(ShellTab.library).center.dy, 1));
        expect(tester.binding.transientCallbackCount, 0);

        // Up: the upper edge leads.
        selected.value = ShellTab.home;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final up = tester.getRect(railIndicator);
        expect(up.top, lessThan(library.top));
        expect(up.bottom, lessThanOrEqualTo(library.bottom));
        await tester.pumpAndSettle();
        expect(tester.getRect(railIndicator), full);
      });

      testWidgets('the rail selection grows into another group ($mode)', (
        tester,
      ) async {
        final selected = await pumpRail(tester, extended: extended);
        final full = tester.getRect(railIndicator);

        // Settings sits apart at the bottom: the fill fades out over Home
        // and grows from its centre over Settings.
        selected.value = ShellTab.settings;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(railIndicator, findsNWidgets(2));
        final settings = tester.getRect(
          find.byKey(const ValueKey('desktop-rail:settings')),
        );
        final growing = tester.getRect(fillFinder(tester, ShellTab.settings));
        expect(growing.width, inExclusiveRange(full.width / 2, full.width));
        // The collapsed circle grows both ways.
        expect(
          growing.height,
          closeTo(extended ? full.height : growing.width, 0.01),
        );
        expect(growing.center.dx, closeTo(full.center.dx, 0.5));
        expect(growing.center.dy, closeTo(settings.center.dy, 0.5));
        expect(fillOver(tester, ShellTab.settings).a, inExclusiveRange(0, 1));
        expect(tester.getRect(fillFinder(tester, ShellTab.home)), full);
        expect(fillOver(tester, ShellTab.home).a, inExclusiveRange(0, 1));

        await tester.pumpAndSettle();
        expect(railIndicator, findsOneWidget);
        expect(tester.getRect(railIndicator).width, closeTo(full.width, 0.01));
        expect(fillOver(tester, ShellTab.settings).a, 1);
      });
    }

    testWidgets('the collapsed rail names each destination shortcut', (
      tester,
    ) async {
      await pumpRail(tester, extended: false);
      expect(findByTooltip('home (Ctrl+1)'), findsOneWidget);
      expect(findByTooltip('library (Ctrl+2)'), findsOneWidget);
      expect(findByTooltip('search (Ctrl+F)'), findsOneWidget);
      expect(findByTooltip('settings (Ctrl+5)'), findsOneWidget);
    });

    for (final (mode, collapsed, reducedMotion) in [
      ('collapsed', true, false),
      ('expanded', false, false),
      ('reduced motion', true, true),
    ]) {
      testWidgets('Settings wears the profile picture and name ($mode)', (
        tester,
      ) async {
        desktopSidebarCollapsed.value = collapsed;
        await pumpShell(
          tester,
          mornye: false,
          width: 1400,
          reducedMotion: reducedMotion,
        );
        final rail = find.byType(DesktopNavigationRail);
        final picture = find.descendant(
          of: rail,
          matching: find.byType(ProfileAvatar),
        );
        expect(tester.widget<ProfileAvatar>(picture).name, 'Ada Lovelace');
        final circle = find.descendant(
          of: picture,
          matching: find.byType(ClipOval),
        );
        expect(tester.getSize(circle), const Size.square(40));
        expect(find.text('settings'), findsNothing);
        expect(findByTooltip('Ada Lovelace (Ctrl+5)'), findsOneWidget);
        if (!collapsed) {
          final label = tester.getRect(find.text('Ada Lovelace'));
          expect(label.left, greaterThan(tester.getRect(circle).right + 8));
        }
        // A screen reader still hears where the name leads.
        final semantics = tester.ensureSemantics();
        await tester.pump();
        expect(
          tester
              .getSemantics(find.byKey(const ValueKey('desktop-rail:settings')))
              .label,
          'Ada Lovelace, settings',
        );
        semantics.dispose();
        // In line with the glyphs of the other destinations.
        final glyph = find.descendant(of: rail, matching: find.byType(AppIcon));
        expect(
          tester.getCenter(circle).dx,
          closeTo(tester.getCenter(glyph.first).dx, 0.5),
        );

        await tester.tapAt(tester.getCenter(circle));
        expect(selections, [ShellTab.settings]);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a pill deselected mid-grow fades at its width and stops', (
      tester,
    ) async {
      final selected = await pumpRail(tester, extended: true);
      Finder indicator(ShellTab tab) => fillFinder(tester, tab);
      final full = tester.getRect(indicator(ShellTab.home)).width;

      // Settings is in the other group, so its pill grows.
      selected.value = ShellTab.settings;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final growing = tester.getRect(indicator(ShellTab.settings)).width;
      expect(growing, inExclusiveRange(full / 2, full));

      // Back to Home before Settings' pill has grown.
      selected.value = ShellTab.home;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(indicator(ShellTab.settings), findsOneWidget);
      expect(tester.getRect(indicator(ShellTab.settings)).width, growing);

      // Once the fade ends nothing keeps animating.
      await tester.pump(const Duration(milliseconds: 200));
      expect(indicator(ShellTab.settings), findsNothing);
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.getRect(indicator(ShellTab.home)).width, full);
    });

    testWidgets('reduced motion moves the rail selection at once', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final selected = await pumpRail(tester, extended: true);
      for (final tab in [ShellTab.library, ShellTab.settings, ShellTab.home]) {
        selected.value = tab;
        await tester.pump();
        expect(railIndicator, findsOneWidget);
        expect(fillOver(tester, tab).a, 1);
        expect(tester.binding.transientCallbackCount, 0);
      }
    });

    testWidgets('collapses the rail at 900 and shows the player bar', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 900);

      expect(find.byType(DesktopNavigationRail), findsOneWidget);
      // Narrow windows keep the rail collapsed even when it was expanded.
      expect(
        tester.getSize(find.byType(DesktopNavigationRail)).width,
        closeTo(desktopCollapsedRailWidth, 0.5),
      );
      expect(find.byType(DesktopSidebar), findsNothing);
      expectNoTouchNavigation();
      expect(find.byType(DesktopPlayerBar), findsOneWidget);
      expect(tester.getSize(island).height, DesktopPlayerBar.islandHeight);
      expect(find.text('A song'), findsOneWidget);
      expect(find.text('content'), findsOneWidget);
    });

    testWidgets('expanded rail at 1400 keeps Settings at the bottom', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400);

      expect(
        tester.getSize(find.byType(DesktopNavigationRail)).width,
        desktopSidebarWidth,
      );
      expectNoTouchNavigation();
      final home = tester.getTopLeft(find.text('home'));
      // Settings is named after the profile.
      final settings = tester.getTopLeft(find.text('Ada Lovelace'));
      // Settings sits at the bottom of the rail, which runs the window's
      // height, its name clear of the picture, which is larger than a glyph.
      expect(tester.getSize(find.byType(DesktopNavigationRail)).height, 800);
      expect(settings.dy, greaterThan(700));
      expect(settings.dx, closeTo(home.dx + 8, 0.5));

      await tester.tap(find.text('Ada Lovelace'));
      await tester.tap(find.text('library'));
      expect(selections, [ShellTab.settings, ShellTab.library]);
    });

    testWidgets('player bar names its shortcuts and runs the transport', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400);

      expect(findByTooltip('Next track (Ctrl+Right)'), findsOneWidget);
      expect(findByTooltip('Previous track (Ctrl+Left)'), findsOneWidget);
      expect(findByTooltip('Play (Space)'), findsOneWidget);
      expect(findByTooltip('Lyrics (Ctrl+Shift+L)'), findsOneWidget);
      expect(findByTooltip('Up next (Ctrl+Shift+U)'), findsOneWidget);

      await tester.tap(findByTooltip('Next track (Ctrl+Right)'));
      await tester.tap(findByTooltip('Play (Space)'));
      expect(controller.calls, ['next', 'play']);
    });

    testWidgets('player bar puts shuffle and repeat beside the transport', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400);
      await openIsland(tester);

      final shuffle = tester.getRect(
        find.byKey(const ValueKey('desktop-player-shuffle')),
      );
      final repeat = tester.getRect(
        find.byKey(const ValueKey('desktop-player-repeat')),
      );
      final previous = tester.getRect(
        findByTooltip('Previous track (Ctrl+Left)'),
      );
      final next = tester.getRect(findByTooltip('Next track (Ctrl+Right)'));
      expect(shuffle.right, lessThanOrEqualTo(previous.left));
      expect(repeat.left, greaterThanOrEqualTo(next.right));
      expect(shuffle.center.dy, closeTo(previous.center.dy, 0.5));

      await tester.tap(find.byKey(const ValueKey('desktop-player-shuffle')));
      await tester.tap(find.byKey(const ValueKey('desktop-player-repeat')));
      expect(controller.calls, ['shuffle true', 'repeat all']);
    });

    // The page keeps 560 dp beside the 340 dp inspector and the 96 dp rail.
    for (final (width, floats) in [(995.0, true), (1000.0, false)]) {
      testWidgets('the inspector floats only when the page beside it would be '
          'narrow ($width dp)', (tester) async {
        addTearDown(() => desktopInspectorPanel.value = null);
        await pumpShell(tester, mornye: false, width: width);
        desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
        await tester.pumpAndSettle();
        Finder inspectorIn(String key) => find.descendant(
          of: find.byKey(ValueKey('desktop-inspector-$key')),
          matching: find.byType(DesktopInspector),
        );
        expect(inspectorIn('overlay'), floats ? findsOneWidget : findsNothing);
        expect(inspectorIn('beside'), floats ? findsNothing : findsOneWidget);
        // Escape closes it only while it floats.
        expect(canDismissDesktopPlayerLayer(width), floats);
        final page = tester.getRect(contentPage());
        final sheet = tester.widget<Container>(
          find.byKey(const ValueKey('desktop-inspector-upNext')),
        );
        final look = sheet.decoration! as BoxDecoration;
        final scheme = Theme.of(
          tester.element(find.byType(DesktopInspector)),
        ).colorScheme;
        final surface = tester
            .widgetList<Material>(
              find.descendant(
                of: find.byType(DesktopInspector),
                matching: find.byType(Material),
              ),
            )
            .first
            .color;
        final rail = tester.getRect(find.byType(DesktopNavigationRail)).right;
        if (!floats) {
          // Beside the page: no edge line, its tone alone.
          expect(look.border, isNull);
          expect(look.boxShadow, isNull);
          expect(surface, scheme.surfaceContainerLow);
          expect(page.width, width - rail - 340);
          expect(page.width, greaterThanOrEqualTo(560));
          return;
        }
        // Over the page: a side sheet a step up, rounded on the page side,
        // with a shadow on the page.
        expect(page.width, width - rail);
        expect(surface, scheme.surfaceContainer);
        expect(look.borderRadius, isNotNull);
        expect(look.boxShadow, isNotEmpty);
        // A click on the page closes it.
        await tester.tapAt(Offset(rail + 100, 300));
        await tester.pumpAndSettle();
        expect(desktopInspectorPanel.value, isNull);
        expect(inspectorIn('overlay'), findsNothing);
      });
    }

    testWidgets('Mornye still floats its glass below the window breakpoint', (
      tester,
    ) async {
      addTearDown(() => desktopInspectorPanel.value = null);
      await pumpShell(tester, mornye: true, width: 1000);
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('desktop-inspector-overlay')),
          matching: find.byType(DesktopInspector),
        ),
        findsOneWidget,
      );
      expect(canDismissDesktopPlayerLayer(1000), isTrue);
    });

    testWidgets('Mornye starts the side inspector under the title bar at '
        'every Interface size', (tester) async {
      debugDesktopTitleBarInContentOverride = true;
      addTearDown(() => desktopInspectorPanel.value = null);
      // 1250 dp at 0.8, so the panel sits beside the content.
      await pumpShell(tester, mornye: true, width: 1000, interfaceSize: 0.8);
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      await tester.pumpAndSettle();
      final lyrics = find.byKey(const ValueKey('desktop-inspector-lyrics'));
      expect(lyrics, findsOneWidget);
      // The traffic lights keep their size, so the row is taller in dp.
      expect(
        find.descendant(
          of: lyrics,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Padding &&
                w.padding == EdgeInsets.only(top: desktopTitleBarHeight / 0.8),
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    for (final size in [0.8, 1.0]) {
      testWidgets('the collapsed rail leaves the window controls their room '
          'at Interface size $size', (tester) async {
        debugDesktopTitleBarInContentOverride = true;
        // A collapsed rail at both sizes: 1125 dp at 0.8.
        await pumpShell(
          tester,
          mornye: false,
          width: 900,
          interfaceSize: size == 1 ? null : size,
        );
        expect(desktopSidebarCollapsed.value, isFalse);
        // The rail's column keeps the 96 px it has at the default size, so
        // the window buttons stay over it.
        expect(tester.getRect(contentPage()).left, closeTo(96, 0.01));
        final rail = tester.getRect(find.byType(DesktopNavigationRail));
        expect(rail.width, closeTo(desktopCollapsedRailWidth * size, 0.01));
        expect(rail.center.dx, closeTo(48, 0.01));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the page takes its final width once as the inspector opens '
        'beside it', (tester) async {
      addTearDown(() => desktopInspectorPanel.value = null);
      await pumpShell(tester, mornye: false, width: 1400);
      final full = tester.getSize(contentPage()).width;
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      final widths = <double>{};
      final slides = <double>[];
      final inspector = find.byType(DesktopInspector);
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        widths.add(tester.getSize(contentPage()).width);
        slides.add(tester.getRect(inspector).left);
      }
      expect(widths, {full - 340});
      // The panel slides in from the window's edge rather than appearing.
      expect(slides.first, greaterThan(slides.last));
      await tester.pumpAndSettle();
      expect(tester.getRect(inspector).left, 1400 - 340);

      desktopInspectorPanel.value = null;
      await tester.pump(const Duration(milliseconds: 16));
      // It leaves before the page widens, once.
      expect(tester.getSize(contentPage()).width, full - 340);
      await tester.pumpAndSettle();
      expect(tester.getSize(contentPage()).width, full);
    });

    // 800 x 600 and 1000 x 700 at an Interface size of 1.3, then 1280 x 800
    // and a wide window, each also mirrored.
    for (final width in [615.0, 769.0, 985.0, 1400.0]) {
      for (final direction in TextDirection.values) {
        testWidgets('the player opens around its transport ($width dp, '
            '${direction.name})', (tester) async {
          desktopSidebarCollapsed.value = true;
          await pumpShell(
            tester,
            mornye: false,
            width: width,
            linkAvailable: true,
            direction: direction,
          );
          final rtl = direction == TextDirection.rtl;
          final page = tester.getRect(contentPage());
          final rest = tester.getRect(island);
          expect(rest.width, width < 985 ? 380 : 460);
          expect(rest.center.dx, closeTo(page.center.dx, 0.5));
          expect(rest.bottom, 800 - DesktopPlayerBar.islandMargin);
          final song = find.text('A song');
          final transport = [
            findByTooltip('Previous track (Ctrl+Left)'),
            findByTooltip('Play (Space)'),
            findByTooltip('Next track (Ctrl+Right)'),
          ];
          final places = transport.map(tester.getRect).toList();
          for (final (index, control) in places.indexed) {
            expect(rest.intersect(control), control);
            expect(control.overlaps(tester.getRect(song)), isFalse);
            // They read left to right in either direction.
            if (index > 0) {
              expect(control.left, greaterThan(places[index - 1].left));
            }
          }
          // The rest is out of reach until the card opens.
          final more = find.byKey(const ValueKey('desktop-player-more'));
          expect(more.hitTestable(), findsNothing);

          await openIsland(tester);
          final open = tester.getRect(island);
          expect(open.width, closeTo(math.min(1080, page.width - 32), 0.5));
          expect(open.center.dx, closeTo(page.center.dx, 0.5));
          // A click aimed at play still finds it.
          expect(transport.map(tester.getRect), places);
          expect(more.hitTestable(), findsOneWidget);
          expect(open.contains(tester.getCenter(more)), isTrue);
          final up = find.byKey(const ValueKey('desktop-player-up-next'));
          final shuffle = find.byKey(const ValueKey('desktop-player-shuffle'));
          expect(up, width == 615 ? findsNothing : findsOneWidget);
          expect(shuffle, width < 985 ? findsNothing : findsOneWidget);
          expect(
            find.byType(PlayerVolumeControl),
            width == 1400 ? findsOneWidget : findsNothing,
          );
          if (width >= 985) {
            final panels = tester.getRect(up);
            expect(
              rtl
                  ? panels.right <= places.first.left
                  : panels.left >= places.last.right,
              isTrue,
            );
            await tester.tap(shuffle);
          } else {
            await tester.tap(more);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Shuffle'));
            await tester.pumpAndSettle();
          }
          expect(controller.calls, ['shuffle true']);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('a 900 px window at Interface size 1.3 keeps the player '
        'whole', (tester) async {
      await pumpShell(
        tester,
        mornye: false,
        width: 900,
        linkAvailable: true,
        playing: true,
        downloads: 1,
        interfaceSize: 1.3,
      );
      await openIsland(tester);
      expect(tester.takeException(), isNull);
      final card = tester.getRect(island);
      expect(card.right, lessThanOrEqualTo(900));
      for (final control in [
        findByTooltip('Previous track (Ctrl+Left)'),
        findByTooltip('Pause (Space)'),
        findByTooltip('Next track (Ctrl+Right)'),
        find.byKey(const ValueKey('desktop-downloads-button')),
        find.byKey(const ValueKey('desktop-player-more')),
      ]) {
        expect(card.contains(tester.getCenter(control)), isTrue);
      }
    });

    testWidgets('a held island slider cannot seek the next song', (
      tester,
    ) async {
      final items = StreamController<MediaItem?>();
      addTearDown(items.close);
      await pumpShell(
        tester,
        mornye: false,
        width: 1280,
        mediaItems: items.stream,
      );
      items.add(_track);
      await tester.pumpAndSettle();
      final mouse = await openIsland(tester);
      final card = tester.getRect(island);
      final at = Offset(card.center.dx, card.bottom - 3);
      await mouse.down(at);
      await mouse.moveTo(at + const Offset(100, 0));
      await tester.pump();
      items.add(_track.copyWith(id: 'next', title: 'Next song'));
      await tester.idle();
      await mouse.up();
      expect(controller.calls, isEmpty);
      await tester.pumpAndSettle();
      await mouse.down(at);
      await mouse.up();
      expect(controller.calls, ['seek']);
    });

    testWidgets('the island advances the slider without rebuilding the clock', (
      tester,
    ) async {
      final playback = StreamController<PlaybackState>();
      addTearDown(playback.close);
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        playback: playback.stream,
      );
      await openIsland(tester);
      final seek = find.byType(PlaybackSeekSlider);
      final theme = find
          .ancestor(of: seek, matching: find.byType(SliderTheme))
          .first;
      final clocks = <Widget>{};
      final themes = <Widget>{};
      for (final ms in [10100, 10300, 10500, 10700, 11000]) {
        final position = Duration(milliseconds: ms);
        playback.add(
          PlaybackState(
            processingState: AudioProcessingState.ready,
            updatePosition: position,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.widget<PlaybackSeekSlider>(seek).position, position);
        clocks.add(tester.widget(find.text('0:${position.inSeconds} / 3:00')));
        themes.add(tester.widget(theme));
      }
      expect(clocks, hasLength(2));
      expect(themes, hasLength(1));
    });

    testWidgets('a passing pointer leaves the player closed', (tester) async {
      await pumpShell(tester, mornye: false, width: 1280);
      final rest = tester.getRect(island);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(rest.center);
      await tester.pump(const Duration(milliseconds: 40));
      await mouse.moveTo(const Offset(700, 200));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.getRect(island), rest);
    });

    testWidgets('the player stays open while its menu or the pointer holds '
        'it', (tester) async {
      await pumpShell(tester, mornye: false, width: 1280);
      final rest = tester.getSize(island);
      final mouse = await openIsland(tester);
      final open = tester.getSize(island);
      expect(open.width, greaterThan(rest.width));

      await tester.tap(find.byKey(const ValueKey('desktop-player-more')));
      await tester.pumpAndSettle();
      await mouse.moveTo(const Offset(700, 200));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.getSize(island), open);
      await tester.tapAt(const Offset(700, 200));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(tester.getSize(island), rest);

      // Seeking from its edge, the pointer may leave the card.
      await mouse.moveTo(tester.getRect(island).center);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      final card = tester.getRect(island);
      await mouse.moveTo(Offset(card.center.dx, card.bottom - 3));
      await mouse.down(Offset(card.center.dx, card.bottom - 3));
      await tester.pump();
      await mouse.moveTo(Offset(card.center.dx + 200, card.top - 100));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getSize(island), open);
      expect(controller.calls, isEmpty);
      await mouse.up();
      expect(controller.calls, ['seek']);
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(tester.getSize(island), rest);
    });

    testWidgets('the keyboard opens the player and closes it as it leaves', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1280);
      final rest = tester.getSize(island);
      Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(const ValueKey('desktop-player-lyrics')),
            matching: find.byType(AppIcon),
          ),
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      expect(tester.getSize(island).width, greaterThan(rest.width));
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(tester.getSize(island), rest);
    });

    for (final reducedMotion in [false, true]) {
      testWidgets('the player tucks in to its song as the page scrolls down '
          '(reduced motion $reducedMotion)', (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await pumpShell(
          tester,
          mornye: false,
          width: 1280,
          reducedMotion: reducedMotion,
          body: ListView(
            controller: scroll,
            children: const [SizedBox(height: 3000, child: Text('content'))],
          ),
        );
        final rest = tester.getRect(island);
        final open = tester.getSize(find.byType(ListView).last).width - 32;
        Future<void> wheel(double by) async {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: const Offset(700, 300),
              scrollDelta: Offset(0, by),
            ),
          );
          await tester.pump();
        }

        // A nudge is not yet a scroll.
        await wheel(20);
        await tester.pumpAndSettle();
        expect(tester.getRect(island), rest);

        await wheel(200);
        if (reducedMotion) {
          await tester.pump();
        } else {
          await tester.pumpAndSettle();
        }
        final tucked = tester.getRect(island);
        expect(tucked.width, 280);
        expect(tucked.center.dx, closeTo(rest.center.dx, 0.5));
        // What plays still shows, and play still works without opening it.
        final title = tester.getRect(find.text('A song'));
        final play = findByTooltip('Play (Space)');
        expect(tucked.intersect(title), title);
        expect(title.overlaps(tester.getRect(play)), isFalse);
        expect(
          findByTooltip('Next track (Ctrl+Right)').hitTestable(),
          findsNothing,
        );
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(play));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        expect(tester.getRect(island), tucked);
        await mouse.down(tester.getCenter(play));
        await mouse.up();
        expect(controller.calls, ['play']);
        await tester.pumpAndSettle();
        expect(tester.getRect(island), tucked);
        // On the song it opens whole.
        await mouse.moveTo(title.center);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();
        expect(tester.getSize(island).width, open);
        await mouse.moveTo(const Offset(700, 200));
        await tester.pumpAndSettle(const Duration(milliseconds: 300));
        expect(tester.getRect(island), tucked);

        // It comes back on the way up, and at the top.
        await wheel(-60);
        await tester.pumpAndSettle();
        expect(tester.getRect(island), rest);
        await wheel(200);
        await tester.pumpAndSettle();
        expect(tester.getRect(island), tucked);
        scroll.jumpTo(0);
        await tester.pumpAndSettle();
        expect(tester.getRect(island), rest);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('another page brings the tucked player back', (tester) async {
      await pumpShell(tester, mornye: false, width: 1280);
      final rest = tester.getSize(island);
      desktopPlayerTucked.value = true;
      await tester.pumpAndSettle();
      expect(tester.getSize(island).width, lessThan(rest.width));
      await pumpShell(
        tester,
        mornye: false,
        width: 1280,
        selected: ShellTab.library,
      );
      expect(desktopPlayerTucked.value, isFalse);
      expect(tester.getSize(island), rest);
    });

    testWidgets('the player stays open by the choice in Appearance', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1280);
      final rest = tester.getSize(island);
      void keepOpen(bool value) => ProviderScope.containerOf(
        tester.element(island),
      ).read(settingsProvider.notifier).setDesktopPlayerExpanded(value);

      // Turned on while the page has it tucked in.
      desktopPlayerTucked.value = true;
      await tester.pumpAndSettle();
      expect(tester.getSize(island).width, lessThan(rest.width));
      keepOpen(true);
      await tester.pumpAndSettle();
      final open = tester.getSize(island);
      expect(open.width, greaterThan(rest.width));

      // Neither the pointer leaving nor the page scrolling closes it.
      final mouse = await openIsland(tester);
      final next = tester.getCenter(findByTooltip('Next track (Ctrl+Right)'));
      await mouse.moveTo(next);
      await mouse.down(next);
      await mouse.up();
      expect(controller.calls, ['next']);
      await mouse.moveTo(const Offset(700, 200));
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      desktopPlayerTucked.value = false;
      await tester.pumpAndSettle();
      desktopPlayerTucked.value = true;
      await tester.pumpAndSettle();
      expect(tester.getSize(island), open);

      desktopPlayerTucked.value = false;
      keepOpen(false);
      await tester.pumpAndSettle();
      expect(tester.getSize(island), rest);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the downloads button makes its room in an open island', (
      tester,
    ) async {
      Future<void> pump(int downloads) => pumpShell(
        tester,
        mornye: false,
        width: 1400,
        playerExpanded: true,
        downloads: downloads,
        settle: false,
      );
      final button = find.byKey(const ValueKey('desktop-downloads-button'));
      double volume() => tester.getSize(find.byType(PlayerVolumeControl)).width;
      await pump(0);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
      final whole = volume();
      for (final (count, from, to) in [
        (1, whole, whole - 40),
        (0, whole - 40, whole),
      ]) {
        await pump(count);
        expect(volume(), closeTo(from, 2));
        await tester.pump(const Duration(milliseconds: 60));
        expect(volume(), inExclusiveRange(whole - 39, whole - 1));
        await tester.pumpAndSettle();
        expect(volume(), closeTo(to, 0.1));
      }
      expect(button, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a player kept open starts open, with or without a song', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: false,
        width: 900,
        item: null,
        playerExpanded: true,
      );
      expect(tester.getSize(island).width, greaterThan(460));
      expect(find.text('Not playing'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pumpShell(tester, mornye: false, width: 1400, playerExpanded: true);
      final card = tester.getRect(island);
      expect(card.width, 1080);
      expect(find.text('0:00 / 3:00').hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('desktop-player-more')).hitTestable(),
        findsOneWidget,
      );
      // A click on the times counts down, and opens nothing.
      await tester.tap(find.text('0:00 / 3:00'));
      await tester.pumpAndSettle();
      expect(find.text('0:00 / \u22123:00').hitTestable(), findsOneWidget);
      expect(tester.getRect(island), card);
      await tester.tap(find.text('0:00 / \u22123:00'));
      await tester.pumpAndSettle();
      expect(find.text('0:00 / 3:00').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a station shows that it is live, with nothing to seek', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: false,
        width: 1280,
        item: const MediaItem(
          id: 'station',
          title: 'A station',
          extras: {'kind': 'radio'},
        ),
      );
      await openIsland(tester);
      expect(find.byKey(const ValueKey('player-live-mark')), findsOneWidget);
      expect(find.byType(PlaybackSeekSlider), findsNothing);
      expect(find.byKey(const ValueKey('desktop-player-lyrics')), findsNothing);
      expect(
        find.byKey(const ValueKey('desktop-player-shuffle')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the player moves over to the page beside the inspector', (
      tester,
    ) async {
      addTearDown(() => desktopInspectorPanel.value = null);
      await pumpShell(tester, mornye: false, width: 1400);
      final rest = tester.getRect(island);
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      // It glides rather than jumping with the page.
      final moving = tester.getRect(island).center.dx;
      await tester.pumpAndSettle();
      final beside = tester.getRect(island);
      expect(moving, inExclusiveRange(beside.center.dx, rest.center.dx));
      expect(
        beside.center.dx,
        closeTo(tester.getRect(contentPage()).center.dx, 0.5),
      );
    });

    testWidgets('messages float above the player', (tester) async {
      late BuildContext page;
      await pumpShell(
        tester,
        mornye: false,
        width: 1280,
        item: null,
        body: Builder(
          builder: (context) {
            page = context;
            return const Center(child: Text('content'));
          },
        ),
      );
      showAppSnackBar(page, content: const Text('a message'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final message = find.text('a message');
      final above = tester.getRect(message).bottom;
      expect(above, lessThan(tester.getRect(island).top));
      // Without a player it eases down to the window's bottom.
      desktopPlayerDismissed.value = true;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(
        tester.getRect(message).bottom,
        closeTo(above + DesktopPlayerBar.islandHeight + 30, 1),
      );
    });

    testWidgets('messages keep off the player after a narrow window', (
      tester,
    ) async {
      late BuildContext page;
      await pumpShell(
        tester,
        mornye: false,
        width: 1280,
        item: null,
        body: Builder(
          builder: (context) {
            page = context;
            return const Center(child: Text('content'));
          },
        ),
      );
      for (final width in [420.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }
      showAppSnackBar(page, content: const Text('a message'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getRect(find.text('a message')).bottom,
        lessThan(tester.getRect(island).top),
      );
      expect(messagePane.value.start, greaterThan(0));
    });

    testWidgets('a Mornye message floats above the capsule', (tester) async {
      late BuildContext page;
      await pumpShell(
        tester,
        mornye: true,
        width: 1280,
        body: Builder(
          builder: (context) {
            page = context;
            return const Center(child: Text('content'));
          },
        ),
      );
      showAppSnackBar(page, content: const Text('a message'));
      await tester.pumpAndSettle();
      final message = tester.getRect(
        find
            .ancestor(
              of: find.text('a message'),
              matching: find.byType(MornyeGlassPanel),
            )
            .first,
      );
      final capsule = tester.getRect(find.byType(DesktopPlayerBar));
      expect(message.bottom, lessThan(capsule.top));
      expect(message.bottom, greaterThan(capsule.top - 40));
    });

    for (final mornye in [false, true]) {
      testWidgets(
        'the pane tells messages how far it is from the window ($mornye)',
        (tester) async {
          addTearDown(() => desktopInspectorPanel.value = null);
          await pumpShell(tester, mornye: mornye, width: 1400);
          // The player keeps to the middle of the room messages get.
          void matches() {
            final player = mornye
                ? tester.getRect(find.byType(DesktopPlayerBar))
                : tester.getRect(contentPage());
            final (:start, :end) = messagePane.value;
            expect((start + 1400 - end) / 2, closeTo(player.center.dx, 1));
          }

          matches();
          expect(messagePane.value.start, greaterThan(0));
          expect(messagePane.value.end, lessThan(1));
          desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
          await tester.pumpAndSettle();
          matches();
          expect(messagePane.value.end, greaterThan(200));
        },
      );
    }

    testWidgets('idle player bar stays in place with disabled controls', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 900, item: null);

      expect(find.byType(DesktopPlayerBar), findsOneWidget);
      expect(find.text('Not playing'), findsOneWidget);
      await tester.tap(findByTooltip('Next track (Ctrl+Right)'));
      expect(controller.calls, isEmpty);
    });

    for (final reducedMotion in [false, true]) {
      testWidgets('the player rises in and drops away '
          '(reduced motion $reducedMotion)', (tester) async {
        await pumpShell(
          tester,
          mornye: false,
          width: 1400,
          item: null,
          reducedMotion: reducedMotion,
        );
        final bar = island;
        final rail = find.byType(DesktopNavigationRail);
        double top() => tester.getTopLeft(bar).dy;
        final restTop = top();
        expect(
          restTop,
          800 - DesktopPlayerBar.islandMargin - DesktopPlayerBar.islandHeight,
        );
        expect(tester.getSize(rail).height, 800);

        desktopPlayerDismissed.value = true;
        await tester.pump();
        if (!reducedMotion) {
          // It keeps its height and slides out past the window's edge.
          await tester.pump(const Duration(milliseconds: 80));
          expect(top(), inExclusiveRange(restTop, 800));
          expect(tester.getSize(bar).height, DesktopPlayerBar.islandHeight);
          await tester.pumpAndSettle();
        }
        // With reduced motion it goes in one frame.
        expect(bar, findsNothing);

        desktopPlayerDismissed.value = false;
        await tester.pump();
        if (!reducedMotion) {
          await tester.pump(const Duration(milliseconds: 80));
          expect(top(), inExclusiveRange(restTop, 800));
          await tester.pumpAndSettle();
        }
        expect(top(), restTop);
        expect(tester.takeException(), isNull);
      });
    }

    // How far [measured] narrows while a click holds [target], checking that
    // it springs back once let go.
    Future<double> giveUnder(
      WidgetTester tester,
      Finder target,
      Finder measured,
    ) async {
      final rest = tester.getRect(measured);
      final gesture = await tester.startGesture(
        tester.getCenter(target),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(kPressTimeout);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final pressed = tester.getRect(measured);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.getRect(measured), rest);
      return rest.width - pressed.width;
    }

    for (final collapsed in [false, true]) {
      testWidgets('rail rows and the bar\'s song give under a click '
          '(collapsed $collapsed)', (tester) async {
        desktopSidebarCollapsed.value = collapsed;
        await pumpShell(
          tester,
          mornye: false,
          width: 1400,
          onOpenLibraryLink: (_) {},
        );
        // The open player's song gives its 6 dp.
        await openIsland(tester);
        final song = find.ancestor(
          of: find.descendant(
            of: find.byType(DesktopPlayerBar),
            matching: find.text('A song'),
          ),
          matching: find.byType(InkWell),
        );
        expect(
          await giveUnder(tester, song.first, song.first),
          closeTo(ExpressivePressable.defaultPressedGive, 0.1),
        );
        final railWidth = tester.getSize(railPanel);
        // A destination gives whole, its icon with it, by 6 dp of the panel.
        final library = find.byKey(const ValueKey('desktop-rail:library'));
        final ink = find.descendant(
          of: library,
          matching: find.byType(InkWell),
        );
        final scale =
            1 - ExpressivePressable.defaultPressedGive / railWidth.width;
        expect(
          await giveUnder(tester, ink, ink),
          closeTo(tester.getSize(ink).width * (1 - scale), 0.1),
        );
        final icon = find.descendant(
          of: library,
          matching: find.byType(IconTheme),
        );
        expect(await giveUnder(tester, ink, icon.last), greaterThan(0));
        final playlist = find.descendant(
          of: find.byKey(const ValueKey('desktop-rail-link:playlist:mix')),
          matching: find.byType(InkWell),
        );
        expect(
          await giveUnder(tester, playlist, playlist),
          closeTo(tester.getSize(playlist).width * (1 - scale), 0.1),
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the Mornye sidebar keeps its rows without a give', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        onOpenLibraryLink: (_) {},
      );
      expect(
        find.descendant(
          of: find.byType(DesktopSidebar),
          matching: find.byType(ExpressivePressable),
        ),
        findsNothing,
      );
    });

    testWidgets('the Mornye capsule still comes and goes at once', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400, item: null);
      final bar = find.byType(DesktopPlayerBar);
      expect(bar, findsOneWidget);
      desktopPlayerDismissed.value = true;
      await tester.pump();
      expect(bar, findsNothing);
      desktopPlayerDismissed.value = false;
      await tester.pump();
      expect(bar, findsOneWidget);
    });

    testWidgets('pages start at the top with no shell search bar', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400);

      // Home and Library bring their own search fields, so the shell adds
      // no second one above them.
      expect(tester.getRect(contentPage()).top, 0);
    });

    testWidgets('the player shows Downloads while something downloads', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400);
      expect(find.byType(DesktopDownloadsButton), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await pumpShell(tester, mornye: false, width: 1400, downloads: 2);
      expect(find.byType(DesktopDownloadsButton), findsOneWidget);
    });

    testWidgets('the sidebar shortcut remembers the rail state', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      restoreDesktopSidebar(prefs);
      // Wide windows open with the rail expanded.
      expect(desktopSidebarCollapsed.value, isFalse);

      toggleDesktopSidebar();
      await tester.pump();
      expect(desktopSidebarCollapsed.value, isTrue);
      desktopSidebarCollapsed.value = false;
      restoreDesktopSidebar(prefs);
      expect(desktopSidebarCollapsed.value, isTrue);
    });

    testWidgets('the rail keeps a gap between its rows', (tester) async {
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        onOpenLibraryLink: (_) {},
      );
      Rect ink(String key) => tester.getRect(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(InkWell),
        ),
      );
      for (final (one, next) in [
        ('desktop-rail:home', 'desktop-rail:library'),
        ('desktop-rail-link:playlist:mix', 'desktop-rail-link:playlists'),
      ]) {
        expect(ink(one).height, 56);
        expect(ink(next).top - ink(one).bottom, 2);
      }
    });

    testWidgets('collapsed rail shows icons alone and its menu expands it', (
      tester,
    ) async {
      desktopSidebarCollapsed.value = true;
      await pumpShell(tester, mornye: false, width: 1400);
      double railWidth() =>
          tester.getSize(find.byType(DesktopNavigationRail)).width;
      expect(railWidth(), closeTo(desktopCollapsedRailWidth, 0.5));
      // The app's icon, 40dp in a 48dp button, where three lines used to be.
      final appIcon = find.byType(AppIconMark);
      final menu = find.byKey(const ValueKey('desktop-rail-menu'));
      expect(find.descendant(of: menu, matching: appIcon), findsOneWidget);
      expect(
        find.descendant(of: menu, matching: find.byType(AppIcon)),
        findsNothing,
      );
      expect(tester.getSize(appIcon), const Size.square(40));
      expect(tester.getSize(menu), const Size.square(48));
      // It sits over the destination icons.
      expect(
        tester.getCenter(appIcon).dx,
        closeTo(tester.getCenter(findByTooltip('library (Ctrl+2)')).dx, 0.5),
      );
      expect(find.text('Mornye'), findsNothing);
      // No labels under the icons: tooltips and semantics name them, and
      // the whole 56dp square around an icon takes the click.
      expect(find.text('library'), findsNothing);
      expect(findByTooltip('library (Ctrl+2)'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('desktop-rail:library')))
            .label,
        // The label, then the badge count.
        'library\n2',
      );
      semantics.dispose();
      final library = tester.getRect(findByTooltip('library (Ctrl+2)'));
      expect(library.size, const Size(56, 56));
      await tester.tapAt(library.topLeft + const Offset(4, 4));
      expect(selections, [ShellTab.library]);

      // The menu button expands it; halfway, the rail is between its widths
      // with one label showing.
      await tester.tap(find.byKey(const ValueKey('desktop-rail-menu')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(desktopSidebarCollapsed.value, isFalse);
      expect(railWidth(), greaterThan(desktopCollapsedRailWidth));
      expect(railWidth(), lessThan(desktopSidebarWidth));
      expect(find.text('library'), findsOneWidget);
      // The spring moves the pills, but the width stops at its ends, so the
      // content beside it never narrows or widens past its final size.
      final widths = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        widths.add(railWidth());
      }
      expect(widths.where((width) => width > desktopSidebarWidth), isEmpty);
      await tester.pumpAndSettle();
      expect(railWidth(), closeTo(desktopSidebarWidth, 0.5));
      // The same picture in both states, with the app's name over the labels.
      expect(appIcon, findsOneWidget);
      final name = tester.getRect(find.text('Mornye'));
      expect(name.center.dy, closeTo(tester.getCenter(appIcon).dy, 0.5));
      expect(name.left, tester.getTopLeft(find.text('library')).dx + 8);

      await tester.tap(find.byKey(const ValueKey('desktop-rail-menu')));
      widths.clear();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        widths.add(railWidth());
      }
      expect(
        widths.where((width) => width < desktopCollapsedRailWidth),
        isEmpty,
      );
      await tester.pumpAndSettle();
      expect(railWidth(), closeTo(desktopCollapsedRailWidth, 0.5));
    });

    testWidgets('reduced motion snaps the rail and keeps its focus', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400, reducedMotion: true);
      double railWidth() =>
          tester.getSize(find.byType(DesktopNavigationRail)).width;
      final expanded = railWidth();
      expect(expanded, desktopSidebarWidth);
      // Keyboard focus on an unselected destination.
      final focus = Focus.of(
        tester.element(
          find
              .byWidgetPredicate(
                (w) => w is AppIcon && w.icon == Icons.circle_outlined,
              )
              .first,
        ),
      );
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);

      desktopSidebarCollapsed.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final collapsed = railWidth();
      expect(collapsed, lessThan(expanded));
      // Nothing is left to animate.
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(railWidth(), collapsed);
      expect(find.text('library'), findsNothing);
      expect(focus.hasPrimaryFocus, isTrue);

      desktopSidebarCollapsed.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(railWidth(), expanded);
      expect(focus.hasPrimaryFocus, isTrue);
    });

    testWidgets('narrow windows hide the rail menu button', (tester) async {
      await pumpShell(tester, mornye: false, width: 900);

      expect(find.byKey(const ValueKey('desktop-rail-menu')), findsNothing);
    });

    testWidgets('expanded rail lists the playlists under the destinations', (
      tester,
    ) async {
      final opened = <String>[];
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        onOpenLibraryLink: opened.add,
      );

      final settings = tester.getRect(find.text('Ada Lovelace'));
      final allPlaylists = tester.getRect(find.text('All Playlists'));
      final playlist = tester.getRect(find.text('Road trip'));
      final store = tester.getRect(find.text('repository'));
      expect(
        playlist.top,
        greaterThan(tester.getRect(find.text('search')).bottom),
      );
      expect(find.text('0 songs'), findsOneWidget);
      expect(allPlaylists.top, greaterThan(playlist.bottom));
      // The Store waits at the bottom, over Settings.
      expect(store.top, greaterThan(allPlaylists.bottom));
      expect(settings.top, greaterThan(store.bottom));
      // Covers sit under the destination icons.
      final cover = find.byType(PlaylistCover);
      expect(tester.getSize(cover), const Size.square(40));
      double iconCenter(Finder row) => tester
          .getCenter(
            find.descendant(of: row, matching: find.byType(AppIcon)).first,
          )
          .dx;
      expect(
        tester.getCenter(cover).dx,
        iconCenter(find.byKey(const ValueKey('desktop-rail:library'))),
      );

      // Loved comes first, always there and with a heart for a cover.
      final loved = tester.getRect(find.text('Loved'));
      expect(
        loved.top,
        greaterThan(tester.getRect(find.text('search')).bottom),
      );
      expect(playlist.top, greaterThan(loved.bottom));

      await tester.tap(find.text('Road trip'));
      await tester.tap(find.text('All Playlists'));
      await tester.tap(find.text('Loved'));
      expect(opened, ['playlist:mix', 'playlists', 'loved']);

      // An open playlist takes the selection from Library.
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        selected: ShellTab.library,
        onOpenLibraryLink: opened.add,
      );
      bool selectedFill(Finder finder) => tester.any(fillOn(tester, finder));
      final mix = find.byKey(const ValueKey('desktop-rail-link:playlist:mix'));
      expect(selectedFill(mix), isFalse);
      desktopSidebarLink.value = 'playlist:mix';
      await tester.pumpAndSettle();
      expect(selectedFill(mix), isTrue);
      // Between two playlist rows the one fill travels.
      desktopSidebarLink.value = DesktopSidebarLink.allPlaylistsId;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(railIndicator, findsOneWidget);
      expect(tester.getRect(railIndicator).height, greaterThan(56));
      await tester.pumpAndSettle();
      expect(tester.getRect(railIndicator).height, 56);
      expect(
        selectedFill(find.byKey(const ValueKey('desktop-rail-link:playlists'))),
        isTrue,
      );

      // Collapsed, the covers stay where they are without their names, which
      // a tooltip beside the rail gives.
      final wide = tester.getRect(cover);
      desktopSidebarCollapsed.value = true;
      await tester.pumpAndSettle();
      expect(find.text('Road trip'), findsNothing);
      expect(tester.getRect(cover), wide);
      opened.clear();
      await tester.tapAt(wide.center);
      expect(opened, ['playlist:mix']);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(cover));
      await tester.pump();
      await tester.pumpAndSettle();
      final name = tester.getRect(find.text('Road trip'));
      expect(name.left, greaterThan(tester.getRect(railPanel).right));
      expect(name.center.dy, closeTo(tester.getCenter(mix).dy, 1));
    });

    testWidgets('the rail marks the playlist that plays', (tester) async {
      final playing = ValueNotifier<String?>(null);
      addTearDown(playing.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides(),
            playingPlaylistProvider.overrideWith(
              () => _PlayingPlaylist(playing),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: DesktopNavigationRail(
                destinations: _destinations(),
                selected: ShellTab.home,
                onSelected: (_) {},
                extended: false,
                onOpenLibraryLink: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mark = find.byKey(const ValueKey('navigation-pocket-playing'));
      expect(tester.widget<AnimatedOpacity>(mark).opacity, 0);

      playing.value = 'mix';
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(mark).opacity, 1);
      // On the corner of its pocket, inside the collapsed rail.
      final cover = tester.getRect(find.byType(PlaylistCover));
      expect(cover.contains(tester.getCenter(mark)), isTrue);

      playing.value = 'another';
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedOpacity>(mark).opacity, 0);
    });

    testWidgets('a short window scrolls the destinations with the playlists', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        playlists: List.generate(
          20,
          (index) => _playlist.copyWith(id: '$index', name: 'Playlist $index'),
        ),
        onOpenLibraryLink: (_) {},
      );
      final list = find.descendant(
        of: find.byType(DesktopNavigationRail),
        matching: find.byType(Scrollable),
      );
      final home = find.byKey(const ValueKey('desktop-rail:home'));
      Future<double> homeAfterScroll() async {
        tester.state<ScrollableState>(list).position.jumpTo(120);
        await tester.pumpAndSettle();
        return tester.getTopLeft(home).dy;
      }

      final rest = tester.getTopLeft(home).dy;
      expect(await homeAfterScroll(), rest);

      tester.view.physicalSize = const Size(1400, 480);
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(list).position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(home).dy, rest);
      expect(await homeAfterScroll(), rest - 120);
      // Settings stays in reach.
      expect(
        find.byKey(const ValueKey('desktop-rail:settings')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the rail builds playlists on demand and keeps the selection '
        'with the scrolled row', (tester) async {
      final read = <int>{};
      final playlists = UnmodifiableListView(
        Iterable.generate(100, (index) {
          read.add(index);
          return _playlist.copyWith(id: '$index', name: 'Playlist $index');
        }),
      );
      final opened = <String>[];
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        selected: ShellTab.library,
        playlists: playlists,
        onOpenLibraryLink: opened.add,
      );
      expect(read, contains(0));
      expect(read.length, lessThan(30));
      final list = find.descendant(
        of: find.byType(DesktopNavigationRail),
        matching: find.byType(Scrollable),
      );
      read.clear();
      // Jump over a page of 58 dp rows without building them on the way.
      tester.state<ScrollableState>(list).position.jumpTo(64 * 58);
      await tester.pumpAndSettle();
      expect(read, contains(64));
      expect(read, isNot(contains(32)));
      expect(read, isNot(contains(99)));
      expect(read.length, lessThan(30));
      final target = find.text('Playlist 64');
      await tester.tap(target);
      expect(opened, ['playlist:64']);
      desktopSidebarLink.value = opened.single;
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('desktop-rail-link:playlist:64'));
      expect(tester.any(fillOn(tester, row)), isTrue);
      final focus = Focus.of(tester.element(target));
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final next = Focus.of(tester.element(find.text('Playlist 65')));
      expect(next.hasPrimaryFocus, isTrue);
      expect(tester.any(fillOn(tester, row)), isTrue);
      // Adding a playlist above the visible rows keeps focus on the same one.
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        selected: ShellTab.library,
        playlists: [_playlist, ...playlists],
        onOpenLibraryLink: opened.add,
      );
      expect(next.hasPrimaryFocus, isTrue);
      expect(tester.any(fillOn(tester, row)), isTrue);
      expect(tester.takeException(), isNull);
    });

    for (final reverse in [false, true]) {
      testWidgets('the rail keeps keyboard order after scrolling away from '
          'focus (reverse $reverse)', (tester) async {
        final opened = <String>[];
        await pumpShell(
          tester,
          mornye: false,
          width: 1400,
          selected: ShellTab.library,
          playlists: List.generate(
            100,
            (index) =>
                _playlist.copyWith(id: '$index', name: 'Playlist $index'),
          ),
          onOpenLibraryLink: opened.add,
        );
        final list = find.descendant(
          of: find.byType(DesktopNavigationRail),
          matching: find.byType(Scrollable),
        );
        final focus = Focus.of(tester.element(find.text('Playlist 4')));
        focus.requestFocus();
        await tester.pump();
        final position = tester.state<ScrollableState>(list).position;
        position.jumpTo(60 * 58);
        await tester.pumpAndSettle();
        expect(focus.hasPrimaryFocus, isTrue);
        expect(find.text('Playlist 30', skipOffstage: false), findsNothing);
        if (reverse) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pumpAndSettle();
        final index = reverse ? 3 : 5;
        final adjacent = find.text('Playlist $index');
        expect(adjacent.hitTestable(), findsOneWidget);
        expect(Focus.of(tester.element(adjacent)).hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(opened, ['playlist:$index']);
      });
    }

    testWidgets('the rail spring names the playlists without building them', (
      tester,
    ) async {
      desktopSidebarCollapsed.value = true;
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        selected: ShellTab.library,
        onOpenLibraryLink: (_) {},
      );
      final row = find.byKey(const ValueKey('desktop-rail-link:playlist:mix'));
      expect(row, findsOneWidget);
      expect(find.text('Road trip'), findsNothing);

      desktopSidebarCollapsed.value = false;
      await tester.pump();
      final shown = <Widget>{};
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (row.evaluate().isNotEmpty) shown.add(tester.widget(row));
      }
      await tester.pumpAndSettle();
      shown.add(tester.widget(row));
      expect(shown, hasLength(1));

      // A new open playlist still reaches the rows.
      desktopSidebarLink.value = 'playlist:mix';
      await tester.pumpAndSettle();
      expect(tester.any(fillOn(tester, row)), isTrue);
    });

    testWidgets('the rail spring keeps the destination icons and menu', (
      tester,
    ) async {
      desktopSidebarCollapsed.value = true;
      await pumpShell(tester, mornye: false, width: 1400);
      desktopSidebarCollapsed.value = false;
      await tester.pump();
      final icon = find.descendant(
        of: find.byKey(const ValueKey('desktop-rail:library')),
        matching: find.byType(AppIcon),
      );
      final menu = find.byKey(const ValueKey('desktop-rail-menu'));
      final icons = <Widget>{};
      final menus = <Widget>{};
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        icons.add(tester.widget(icon));
        menus.add(tester.widget(menu));
      }
      await tester.pumpAndSettle();
      expect(icons, hasLength(1));
      expect(menus, hasLength(1));
      expect(find.text('library'), findsOneWidget);

      // A new selection still reaches the kept icon.
      await tester.tap(find.text('library'));
      await tester.pumpAndSettle();
      expect(selections, [ShellTab.library]);
    });

    testWidgets('Library leaves an open playlist for the Library root', (
      tester,
    ) async {
      final opened = <String>[];
      await pumpShell(
        tester,
        mornye: false,
        width: 1400,
        onOpenLibraryLink: opened.add,
      );

      // Nothing open: Library switches tabs.
      await tester.tap(find.text('library'));
      expect(selections, [ShellTab.library]);
      expect(opened, isEmpty);

      // A playlist left open from another tab: Library returns to the root
      // instead of showing the playlist again.
      desktopSidebarLink.value = DesktopSidebarLink.allPlaylistsId;
      await tester.pumpAndSettle();
      await tester.tap(find.text('library'));
      expect(opened, [DesktopSidebarLink.libraryRootId]);
      expect(selections, [ShellTab.library]);
    });

    for (final mornye in [true, false]) {
      testWidgets('a right click on a sidebar playlist opens its menu '
          '(Mornye $mornye)', (tester) async {
        final opened = <String>[];
        await pumpShell(
          tester,
          mornye: mornye,
          width: 1400,
          libraryLinks: _libraryLinks,
          onOpenLibraryLink: opened.add,
        );

        Future<void> rightClick(String label) async {
          final gesture = await tester.startGesture(
            tester.getCenter(find.text(label)),
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
          await gesture.up();
          await tester.pumpAndSettle();
        }

        // All Playlists is a page, not a playlist: it has no menu.
        await rightClick('All Playlists');
        expect(find.text('Rename playlist'), findsNothing);

        await rightClick('Road trip');
        for (final row in [
          'Shuffle',
          'Open',
          'Rename playlist',
          'Pin to Home',
          'Delete playlist',
        ]) {
          expect(find.text(row), findsOneWidget);
        }
        // Material plays from the corner of the menu's cover.
        expect(
          mornye ? find.text('Play') : findByTooltip('Play'),
          findsOneWidget,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(opened, ['playlist:mix']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('expanded rail pills span the rail and take the clicks', (
      tester,
    ) async {
      await pumpShell(tester, mornye: false, width: 1400);

      final library = tester.getRect(find.text('library'));
      final settings = tester.getRect(find.text('Ada Lovelace'));
      // In the rail's margin beside a pill: nothing happens.
      final rail = tester.getRect(find.byType(DesktopNavigationRail));
      await tester.tapAt(Offset(rail.right - 12, library.center.dy));
      await tester.tapAt(Offset(rail.right - 12, settings.center.dy));
      expect(selections, isEmpty);

      // Near the pill's far end, past any label: selects, as the Playlists
      // rows do.
      await tester.tapAt(Offset(rail.right - 28, library.center.dy));
      await tester.tapAt(Offset(rail.right - 28, settings.center.dy));
      expect(selections, [ShellTab.library, ShellTab.settings]);
    });
  });

  group('Tab across panes', () {
    late List<FocusNode> rows;
    setUp(() {
      rows = [for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'row $i')];
    });
    tearDown(() {
      for (final row in rows) {
        row.dispose();
      }
    });

    /// A page whose rows sit in a computer's list, as the Library's do.
    Widget list(List<FocusNode> nodes) => DesktopListScope(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, node) in nodes.indexed)
            TextButton(
              focusNode: node,
              onPressed: () {},
              child: Text('row $index'),
            ),
        ],
      ),
    );

    /// Which part of the window has the keyboard.
    String pane() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) return 'none';
      if (context.findAncestorWidgetOfExactType<DesktopPlayerBar>() != null) {
        return 'player bar';
      }
      if (context.findAncestorWidgetOfExactType<DesktopNavigationRail>() !=
          null) {
        return 'sidebar';
      }
      if (context.findAncestorWidgetOfExactType<DesktopListScope>() != null) {
        return 'page';
      }
      return 'other';
    }

    Future<void> tab(WidgetTester tester, {bool shift = false}) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
    }

    /// The panes Tab passes through from the first row until it is back in
    /// the page, each named once.
    Future<List<String>> round(
      WidgetTester tester, {
      bool shift = false,
    }) async {
      rows.first.requestFocus();
      await tester.pump();
      final panes = [pane()];
      for (var i = 0; i < 80; i++) {
        await tab(tester, shift: shift);
        final now = pane();
        if (now != panes.last) panes.add(now);
        if (panes.length > 1 && now == 'page') break;
      }
      return panes;
    }

    for (final mornye in [false, true]) {
      testWidgets(
        'Tab past the last row ${mornye ? 'loops in the list in '
                  'Mornye' : 'goes on to the next pane in Material'}',
        (tester) async {
          await pumpShell(
            tester,
            mornye: mornye,
            width: 1400,
            body: list(rows),
          );
          rows.last.requestFocus();
          await tester.pump();
          await tab(tester);
          if (mornye) {
            expect(rows.first.hasPrimaryFocus, isTrue);
          } else {
            expect(pane(), 'player bar');
          }

          rows.first.requestFocus();
          await tester.pump();
          await tab(tester, shift: true);
          if (mornye) {
            expect(rows.last.hasPrimaryFocus, isTrue);
          } else {
            expect(pane(), 'sidebar');
          }
        },
      );
    }

    testWidgets('Tab goes round the page, player bar and sidebar, Shift+Tab '
        'the other way', (tester) async {
      await pumpShell(tester, mornye: false, width: 1400, body: list(rows));
      expect(await round(tester), ['page', 'player bar', 'sidebar', 'page']);
      expect(await round(tester, shift: true), [
        'page',
        'sidebar',
        'player bar',
        'page',
      ]);
      expect(tester.takeException(), isNull);
    });

    for (final sheet in [false, true]) {
      testWidgets('a ${sheet ? 'sheet' : 'dialog'} keeps Tab inside it', (
        tester,
      ) async {
        await pumpShell(
          tester,
          mornye: false,
          width: 1400,
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => sheet
                  ? showAppBottomSheet<void>(
                      context: context,
                      builder: (_) => list(rows),
                    )
                  : showAppDialog<void>(
                      context: context,
                      builder: (_) => Dialog(child: list(rows)),
                    ),
              child: const Text('open'),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('row 0'), findsOneWidget);
        final route = ModalRoute.of(tester.element(find.text('row 0')));
        rows.first.requestFocus();
        await tester.pump();
        final reached = <FocusNode>{};
        for (var i = 0; i < 12; i++) {
          await tab(tester);
          final focus = FocusManager.instance.primaryFocus!;
          reached.add(focus);
          expect(ModalRoute.of(focus.context!), same(route));
        }
        // Each row comes round again within the twelve presses.
        expect(reached, containsAll(rows));
        expect(find.text('open').hitTestable(), findsNothing);
      });
    }
  });

  group('Mornye shell', () {
    testWidgets('a native title bar takes the sidebar color and its tint', (
      tester,
    ) async {
      final sent = titleBarColors(tester);
      addTearDown(() => ShellNavigationService.chromeSurface.value = null);
      await pumpShell(tester, mornye: true, width: 1400);
      await tester.pump();

      final sidebar = tester.element(find.byType(DesktopSidebar));
      expect(sent.last, 0xefeff3);

      // An artist page tints the sidebar, and the bar with it.
      const tint = Color(0xffc02040);
      ShellNavigationService.chromeSurface.value = tint;
      await tester.pump();
      await tester.pump();
      expect(
        sent.last,
        DesktopSidebar.panelColor(sidebar, tint).toARGB32() & 0xffffff,
      );
      expect(sent.last, isNot(0xefeff3));
    });

    for (final width in [900.0, 1400.0]) {
      testWidgets('shows the sidebar and player bar at $width', (tester) async {
        await pumpShell(tester, mornye: true, width: width);

        expect(find.byType(DesktopSidebar), findsOneWidget);
        expect(
          tester.getSize(find.byType(DesktopSidebar)).width,
          DesktopSidebar.width,
        );
        // The Material rail must not appear in the Mornye style.
        expect(find.byType(DesktopNavigationRail), findsNothing);
        expect(find.byType(NavigationRail), findsNothing);
        expectNoTouchNavigation();
        expect(find.byType(DesktopPlayerBar), findsOneWidget);
        // A title too long for the capsule also shows its marquee copy.
        expect(find.text('A song'), findsWidgets);
        expect(find.byKey(const ValueKey('desktop-sidebar-search')), findsOne);
      });
    }

    testWidgets(
      'Linux CPU playback keeps long capsule lines readable and still',
      (tester) async {
        const item = MediaItem(
          id: 'long-track',
          title: 'A long track name that cannot fit inside the player capsule',
          artist: 'A long artist name with a second artist and an ensemble',
          album: 'Live',
        );
        const channel = MethodChannel('com.zarz.mornye/window');
        final messenger = tester.binding.defaultBinaryMessenger;
        var software = true;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getWindowFrame') {
            return {'softwareRendering': software};
          }
          return null;
        });
        Future<void> showTrack() => pumpShell(
          tester,
          mornye: true,
          width: 1100,
          item: item,
          playing: true,
        );
        try {
          await loadDesktopWindowFrame();
          await showTrack();
          await tester.pump(const Duration(seconds: 4));
          expect(find.byType(OverflowMarquee), findsNothing);
          expect(findByTooltip(item.title), findsOneWidget);
          expect(findByTooltip('${item.artist} · Live'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          software = false;
          await loadDesktopWindowFrame();
          messenger.setMockMethodCallHandler(channel, null);
        }
        // A second launch with GPU rendering gets a fresh player capsule.
        await tester.pumpWidget(const SizedBox.shrink());
        await showTrack();
        expect(find.byType(OverflowMarquee), findsNWidgets(2));
      },
      variant: const TargetPlatformVariant({TargetPlatform.linux}),
    );

    testWidgets('player capsule floats centered over the content pane', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1235);

      final player = tester.getRect(find.byType(DesktopPlayerBar));
      final pane = tester.getRect(
        find.byKey(const ValueKey('desktop-content')),
      );
      expect(player.height, DesktopPlayerBar.mornyeHeight);
      expect(player.bottom, 800 - DesktopPlayerBar.floatingMargin);
      expect(player.center.dx, closeTo(pane.center.dx, 0.5));
      expect(
        player.width,
        closeTo(DesktopPlayerBar.floatingWidth(pane.width), 0.01),
      );
      expect(player.width, inInclusiveRange(650, 750));
      // Pages scroll under it, so the pane reaches the window bottom.
      expect(pane.bottom, 800);
      expect(DesktopPlayerBar.floatingWidth(700), 676);
      expect(DesktopPlayerBar.floatingWidth(500), 476);
      expect(DesktopPlayerBar.floatingWidth(2000), 700);
    });

    testWidgets(
      'capsule artwork grows and offers Now Playing under the mouse',
      (tester) async {
        await pumpShell(tester, mornye: true, width: 1400);

        final overlay = find.byKey(
          const ValueKey('desktop-player-artwork-overlay'),
        );
        expect(tester.widget<AnimatedOpacity>(overlay).opacity, 0);
        final scale = find.ancestor(
          of: overlay,
          matching: find.byType(AnimatedScale),
        );
        expect(tester.widget<AnimatedScale>(scale).scale, 1);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(overlay));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(tester.widget<AnimatedOpacity>(overlay).opacity, 1);
        expect(tester.widget<AnimatedScale>(scale).scale, 1.1);
        // The arrows point up right and down left, as the reference's.
        final flip = tester.widget<Transform>(
          find
              .ancestor(
                of: find.byIcon(CupertinoIcons.arrow_up_left_arrow_down_right),
                matching: find.byType(Transform),
              )
              .first,
        );
        expect(flip.transform.storage[0], -1);
        // The arrow cursor, not a hand, as over Mac buttons.
        expect(
          find.ancestor(
            of: overlay,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is MouseRegion &&
                  widget.cursor == SystemMouseCursors.click,
            ),
          ),
          findsNothing,
        );

        // Only the cover opens Now Playing; the lines do nothing.
        addTearDown(() => desktopNowPlayingOpen.value = false);
        await tester.tapAt(tester.getCenter(find.text('A song').first));
        await tester.pump();
        expect(desktopNowPlayingOpen.value, isFalse);
        await tester.tap(find.byKey(const ValueKey('desktop-player-artwork')));
        await tester.pump();
        expect(desktopNowPlayingOpen.value, isTrue);
        desktopNowPlayingOpen.value = false;
        await tester.pumpAndSettle();
      },
    );

    testWidgets('player capsule grows a volume pill over its buttons', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      final track = find.byKey(const ValueKey('desktop-player-volume-track'));
      final speaker = find.byKey(const ValueKey('desktop-player-volume'));
      expect(find.byType(Slider), findsOneWidget, reason: 'seek bar only');
      playbackOutputVolume.value = 0.5;
      addTearDown(() => playbackOutputVolume.value = 1);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: tester.getCenter(speaker),
          scrollDelta: const Offset(0, -20),
        ),
      );
      await tester.pump();
      expect(volumeWrites.single, closeTo(0.55, 0.000001));
      expect(track, findsNothing);

      // The press opens it, and the release that follows leaves it open.
      final center = tester.getCenter(speaker);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: center);
      await mouse.down(center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(track, findsOneWidget);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(volumeWrites, hasLength(1), reason: 'no mute on the release');

      final pill = find.byWidgetPredicate(
        (widget) => widget is MornyeGlassPanel && widget.radius == 20,
      );
      final pillRect = tester.getRect(pill);
      expect(pillRect.size, const Size(113, 40));
      expect(tester.getRect(track).width, closeTo(54, 0.01));
      // The track's ink starts half a point inside its rect, 16.5pt in.
      expect(tester.getRect(track).left - pillRect.left, closeTo(17, 0.01));
      final glyph = tester.getRect(
        find.descendant(of: speaker, matching: find.byType(Icon)),
      );
      expect(glyph.size, const Size.square(23));
      expect(find.byType(Slider), findsNWidgets(2));
      final lyrics = find.byKey(const ValueKey('desktop-player-lyrics'));
      final fade = find.ancestor(
        of: lyrics,
        matching: find.byType(FadeTransition),
      );
      expect(tester.widget<FadeTransition>(fade.first).opacity.value, 0);

      // A click on the speaker while open mutes, and the next restores.
      await mouse.down(center);
      await mouse.up();
      await tester.pump();
      expect(volumeWrites.last, 0);
      playbackOutputVolume.value = 0;
      await mouse.down(center);
      await mouse.up();
      await tester.pump();
      expect(volumeWrites.last, 0.5);

      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(track, findsNothing);
      expect(tester.widget<FadeTransition>(fade.first).opacity.value, 1);
    });

    testWidgets('the speaker sets the volume of a device playing instead', (
      tester,
    ) async {
      final remote = _RemotePlayback();
      await pumpShell(tester, mornye: true, width: 1400, remote: remote);
      final speaker = find.byKey(const ValueKey('desktop-player-volume'));
      for (var notch = 0; notch < 2; notch++) {
        tester.binding.handlePointerEvent(
          PointerScrollEvent(
            position: tester.getCenter(speaker),
            scrollDelta: const Offset(0, -20),
          ),
        );
      }
      await tester.pump();
      expect(remote.volumeWrites, [closeTo(0.55, 1e-6), closeTo(0.6, 1e-6)]);

      final center = tester.getCenter(speaker);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: center);
      await mouse.down(center);
      await tester.pump(const Duration(milliseconds: 50));
      await mouse.up();
      await tester.pumpAndSettle();
      await mouse.down(center);
      await mouse.up();
      await tester.pump();
      expect(remote.volumeWrites.last, 0);
      await mouse.down(center);
      await mouse.up();
      await tester.pump();
      expect(remote.volumeWrites.last, closeTo(0.6, 1e-6));
      expect(volumeWrites, isEmpty);

      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
    });

    testWidgets('the volume pill of a station stays clear of More', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        item: const MediaItem(
          id: 'station',
          title: 'A station',
          extras: {'kind': 'radio'},
        ),
      );
      expect(find.byKey(const ValueKey('desktop-player-lyrics')), findsNothing);
      final speaker = find.byKey(const ValueKey('desktop-player-volume'));
      tester
          .widget<IconButton>(
            find.descendant(of: speaker, matching: find.byType(IconButton)),
          )
          .onPressed!();
      await tester.pumpAndSettle();

      final pill = tester.getRect(
        find.byWidgetPredicate(
          (widget) => widget is MornyeGlassPanel && widget.radius == 20,
        ),
      );
      expect(pill.width, 113);
      final more = tester.getRect(
        find.byKey(const ValueKey('desktop-player-more')),
      );
      expect(pill.left, greaterThanOrEqualTo(more.right - 1));
    });

    testWidgets('a key opens and closes the capsule volume pill', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      final track = find.byKey(const ValueKey('desktop-player-volume-track'));
      final speaker = find.byKey(const ValueKey('desktop-player-volume'));
      final button = find.descendant(
        of: speaker,
        matching: find.byType(IconButton),
      );
      tester.widget<IconButton>(button).onPressed!();
      await tester.pumpAndSettle();
      expect(track, findsOneWidget);
      tester.widget<IconButton>(button).onPressed!();
      await tester.pumpAndSettle();
      expect(track, findsNothing);
      expect(volumeWrites, isEmpty);
    });

    testWidgets('the capsule title shows a favorite star under the pointer', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      final star = find.byKey(const ValueKey('desktop-player-favorite'));
      final title = find.text('A song');
      expect(star, findsNothing);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(title.first));
      await tester.pump();
      expect(star, findsOneWidget);
      expect(find.bySemanticsLabel('Add to Loved'), findsOneWidget);
      final starRect = tester.getRect(star);
      expect(starRect.left, tester.getRect(title.first).right);
      expect(
        find.descendant(of: star, matching: find.byType(Icon)),
        findsOneWidget,
      );

      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(star, findsNothing);
    });

    testWidgets('the capsule More menu holds Cast', (tester) async {
      await pumpShell(tester, mornye: true, width: 1400);

      await tester.tap(find.byKey(const ValueKey('desktop-player-more')));
      await tester.pumpAndSettle();
      expect(find.text('Cast to TV'), findsOneWidget);
    });

    testWidgets('idle capsule shows the glyph and dims its controls', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400, item: null);

      expect(find.bySemanticsLabel('Not playing'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('desktop-player-shuffle')));
      await tester.tap(find.bySemanticsLabel('Next track (Ctrl+Right)'));
      expect(controller.calls, isEmpty);
    });

    testWidgets('capsule shuffle and repeat are narrow press buttons', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      final shuffle = find.byKey(const ValueKey('desktop-player-shuffle'));
      final repeat = find.byKey(const ValueKey('desktop-player-repeat'));
      expect(tester.getSize(shuffle), const Size(24, 32));
      expect(
        find.descendant(of: shuffle, matching: find.byType(Tooltip)),
        findsNothing,
      );
      await tester.tap(shuffle);
      await tester.tap(repeat);
      expect(controller.calls, ['shuffle true', 'repeat all']);
    });

    testWidgets('capsule buttons show no tooltip and More opens on release', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      // The reference app's capsule names its buttons to screen readers only.
      expect(findByTooltip('Next track (Ctrl+Right)'), findsNothing);
      expect(findByTooltip('Lyrics (Ctrl+Shift+L)'), findsNothing);
      expect(find.bySemanticsLabel('Lyrics (Ctrl+Shift+L)'), findsOneWidget);

      final more = find.byKey(const ValueKey('desktop-player-more'));
      final center = tester.getCenter(more);
      final mouse = await tester.startGesture(
        center,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Downloads'), findsNothing);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('Downloads'), findsOneWidget);
      // Measured: the menu ends 40pt above the button's center.
      final menu = find.ancestor(
        of: find.text('Downloads'),
        matching: find.byType(CompactMenu),
      );
      expect(tester.getRect(menu).bottom, closeTo(center.dy - 40, 0.5));
      expect(
        tester.getRect(menu).left,
        closeTo(tester.getRect(more).left, 0.5),
      );
    });

    testWidgets('sidebar rows select destinations without tooltips', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      // A row names itself, as in the reference app; the Settings button
      // keeps its shortcut tooltip.
      expect(findByTooltip('library (Ctrl+2)'), findsNothing);
      expect(findByTooltip('settings (Ctrl+5)'), findsOneWidget);
      await tester.tap(find.text('library'));
      await tester.tap(find.byKey(const ValueKey('desktop-sidebar-settings')));
      expect(selections, [ShellTab.library, ShellTab.settings]);

      final home = tester.getRect(
        find.ancestor(of: find.text('home'), matching: find.byType(InkWell)),
      );
      expect(home.height, 32);
      // The sidebar runs to the window's edge, so its rows bring the inset.
      expect(home.left, 10);
      // Measured on the reference: a 19.5pt icon, the label at 55pt.
      final homeRow = find.ancestor(
        of: find.text('home'),
        matching: find.byType(InkWell),
      );
      expect(
        tester.getSize(
          find.descendant(of: homeRow, matching: find.byType(AppIcon)),
        ),
        const Size.square(19.5),
      );
      expect(tester.getRect(find.text('home')).left, 55);
    });

    testWidgets('the Store row sits at the bottom, over the account row', (
      tester,
    ) async {
      await pumpShell(tester, mornye: true, width: 1400);

      final store = tester.getRect(
        find.ancestor(
          of: find.text('repository'),
          matching: find.byType(InkWell),
        ),
      );
      final library = tester.getRect(find.text('library'));
      final account = tester.getRect(
        find.byKey(const ValueKey('desktop-sidebar-account')),
      );
      expect(store.height, 32);
      expect(store.left, 10);
      expect(store.top, greaterThan(library.bottom + 100));
      expect(account.top, greaterThanOrEqualTo(store.bottom));
      expect(account.top - store.bottom, lessThan(8));
      expect(findByTooltip('repository (Ctrl+3)'), findsNothing);
      await tester.tap(find.text('repository'));
      expect(selections, [ShellTab.repository]);
    });

    testWidgets('the sidebar is one piece with the window', (tester) async {
      await pumpShell(tester, mornye: true, width: 1400);

      final window = tester.getRect(find.byType(MaterialApp));
      final sidebar = tester.getRect(find.byType(DesktopSidebar));
      expect(sidebar.left, window.left);
      expect(sidebar.top, window.top);
      expect(sidebar.bottom, window.bottom);
      expect(
        tester.getRect(find.byKey(const ValueKey('desktop-content'))).left,
        sidebar.right,
      );
      expect(
        find.descendant(
          of: find.byType(DesktopSidebar),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                switch (widget.decoration) {
                  BoxDecoration(:final borderRadius, :final boxShadow) =>
                    borderRadius != null || boxShadow != null,
                  _ => false,
                },
          ),
        ),
        findsNothing,
        reason: 'the panel has no corners or shadow of its own',
      );
    });

    testWidgets('the sidebar shows the page hero under its tint', (
      tester,
    ) async {
      addTearDown(() => ShellNavigationService.chromeBackdrop.value = null);
      await pumpShell(tester, mornye: true, width: 1400);
      const backdrop = ValueKey('desktop-sidebar-backdrop');
      expect(find.byKey(backdrop), findsNothing);

      ShellNavigationService.chromeBackdrop.value = '/tmp/artist.jpg';
      await tester.pumpAndSettle();
      final top = tester.getRect(find.byKey(backdrop)).top;
      expect(top, 0);

      ShellNavigationService.chromeBackdropOffset.value = 120;
      await tester.pump();
      expect(tester.getRect(find.byKey(backdrop)).top, top - 120);
      ShellNavigationService.chromeBackdropOffset.value = 0;

      ShellNavigationService.chromeBackdrop.value = null;
      await tester.pumpAndSettle();
      expect(find.byKey(backdrop), findsNothing);
    });

    for (final reduced in [false, true]) {
      testWidgets('the sidebar tint follows the backdrop crossfade'
          '${reduced ? ' (reduced motion)' : ''}', (tester) async {
        if (reduced) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        addTearDown(() => ShellNavigationService.chromeSurface.value = null);
        await pumpShell(tester, mornye: true, width: 1400);
        Color panel() =>
            (tester
                        .widget<DecoratedBox>(
                          find
                              .descendant(
                                of: find.byType(DesktopSidebar),
                                matching: find.byType(DecoratedBox),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration)
                .color!;
        final context = tester.element(find.byType(DesktopSidebar));
        final start = DesktopSidebar.panelColor(context, null);
        final end = DesktopSidebar.panelColor(context, const Color(0xffc02040));
        expect(panel(), start);

        ShellNavigationService.chromeSurface.value = const Color(0xffc02040);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        if (reduced) {
          expect(panel(), end);
        } else {
          expect(panel(), isNot(start));
          expect(panel(), isNot(end));
          expect(
            (panel().g - start.g) / (end.g - start.g),
            inExclusiveRange(0, 1),
          );
          await tester.pumpAndSettle();
          expect(panel(), end);
        }
      });
    }

    testWidgets('sidebar lists Library pages and playlists', (tester) async {
      final opened = <String>[];
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        libraryLinks: _libraryLinks,
        onOpenLibraryLink: opened.add,
      );

      expect(find.text('Library'), findsOneWidget);
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('library'), findsNothing);
      expect(findByTooltip('Recently Added (Ctrl+2)'), findsNothing);
      await tester.tap(find.text('Albums'));
      await tester.tap(find.text('All Playlists'));
      await tester.tap(find.text('Loved'));
      await tester.tap(find.text('Road trip'));
      expect(opened, [
        'albums',
        DesktopSidebarLink.allPlaylistsId,
        DesktopSidebarLink.lovedId,
        DesktopSidebarLink.playlistId('mix'),
      ]);
    });

    testWidgets('sidebar reads playlists on demand when navigating', (
      tester,
    ) async {
      final read = <int>{};
      final playlists = UnmodifiableListView(
        Iterable.generate(1000, (index) {
          read.add(index);
          return _playlist.copyWith(id: '$index', name: 'Playlist $index');
        }),
      );
      final opened = <String>[];
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        selected: ShellTab.library,
        libraryLinks: _libraryLinks,
        playlists: playlists,
        onOpenLibraryLink: opened.add,
      );
      expect(read, contains(0));
      expect(read.length, lessThan(50));
      read.clear();
      desktopSidebarLink.value = 'albums';
      await tester.pump();
      expect(read.length, lessThan(50));

      final list = find.descendant(
        of: find.byType(DesktopSidebar),
        matching: find.byType(Scrollable),
      );
      final target = find.text('Playlist 64');
      await tester.scrollUntilVisible(target, 400, scrollable: list);
      await tester.tap(target);
      expect(opened, ['playlist:64']);
      expect(read, isNot(contains(999)));
    });

    testWidgets('account row opens the profile', (tester) async {
      var profileOpened = 0;
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        onOpenProfile: () => profileOpened++,
      );

      expect(find.text('Ada Lovelace'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('desktop-sidebar-account')));
      expect(profileOpened, 1);
      expect(selections, isEmpty);
    });

    testWidgets('an unnamed account row shows a label that fits', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        profile: const UserProfile(),
      );

      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Set up your profile'), findsNothing);
      expect(
        tester.getSemantics(
          find.byKey(const ValueKey('desktop-sidebar-account')),
        ),
        matchesSemantics(label: 'Set up your profile', isButton: true),
      );
      semantics.dispose();
    });

    testWidgets('the sidebar stays whole at 820 px, whatever the Material '
        'rail does', (tester) async {
      await pumpShell(tester, mornye: true, width: 820);
      desktopSidebarCollapsed.value = true;
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.byType(DesktopSidebar)).width,
        DesktopSidebar.width,
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('desktop-content'))).left,
        DesktopSidebar.width,
      );
    });

    testWidgets('its button folds the sidebar to icons and back', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: true,
        width: 1200,
        libraryLinks: _libraryLinks,
      );
      final toggle = find.byKey(const ValueKey('desktop-sidebar-toggle'));
      final content = find.byKey(const ValueKey('desktop-content'));
      final home = find.descendant(
        of: find.byType(DesktopSidebar),
        matching: find.text('home'),
      );
      expect(home, findsOneWidget);

      await tester.tap(toggle);
      // No row may be squeezed on the way.
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
      final icons = DesktopSidebar.iconsWidth(tester.element(toggle));
      expect(desktopSidebarIcons.value, isTrue);
      expect(tester.getRect(content).left, icons);
      expect(home, findsNothing);
      expect(findByTooltip('Ada Lovelace'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.getRect(content).left, DesktopSidebar.width);
      expect(home, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its names fade as it folds, and every icon stays', (
      tester,
    ) async {
      await pumpShell(
        tester,
        mornye: true,
        width: 1200,
        libraryLinks: _libraryLinks,
      );
      final sidebar = find.byType(DesktopSidebar);
      final home = find.descendant(of: sidebar, matching: find.text('home'));
      double seen(Finder finder) => tester
          .widgetList<FadeTransition>(
            find.ancestor(of: finder, matching: find.byType(FadeTransition)),
          )
          .fold(1, (value, fade) => value * fade.opacity.value);

      final icon = find.descendant(of: sidebar, matching: find.byType(AppIcon));
      final left = tester.getCenter(icon.at(1)).dx;
      await tester.tap(find.byKey(const ValueKey('desktop-sidebar-toggle')));
      await tester.pump();
      expect(home, findsOneWidget);
      final steps = <double>[];
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (home.evaluate().isEmpty) break;
        steps.add(seen(home));
      }
      expect(steps, isNotEmpty);
      expect(steps.any((value) => value > 0.2 && value < 0.8), isTrue);
      expect(steps.last, lessThan(0.2));
      await tester.pumpAndSettle();
      expect(home, findsNothing);
      expect(tester.getCenter(icon.at(1)).dx, closeTo(left, 1));
    });

    for (final direction in TextDirection.values) {
      testWidgets('its edge drags it wider and down to icons '
          '(${direction.name})', (tester) async {
        await pumpShell(
          tester,
          mornye: true,
          width: 1200,
          direction: direction,
        );
        final edge = find.byKey(const ValueKey('desktop-sidebar-edge'));
        final forward = direction == TextDirection.ltr ? 1.0 : -1.0;
        double width() => tester
            .getSize(
              find.ancestor(of: edge, matching: find.byType(SizedBox)).first,
            )
            .width;
        Future<void> drag(double by) async {
          final pointer = await tester.startGesture(
            tester.getCenter(edge),
            kind: PointerDeviceKind.mouse,
          );
          for (var step = 0; step < 10; step++) {
            await pointer.moveBy(Offset(by * forward / 10, 0));
            await tester.pump();
            expect(tester.takeException(), isNull);
          }
          await pointer.up();
          await tester.pumpAndSettle();
        }

        await drag(60);
        expect(width(), greaterThan(DesktopSidebar.width + 30));
        await drag(400);
        expect(width(), DesktopSidebar.widestWidth);
        final chosen = await SharedPreferences.getInstance();
        expect(
          chosen.getDouble('desktop_sidebar_width'),
          DesktopSidebar.widestWidth,
        );
        await drag(-400);
        expect(desktopSidebarIcons.value, isTrue);
        expect(width(), DesktopSidebar.iconsWidth(tester.element(edge)));
      });
    }

    testWidgets('a narrow window opens the sidebar over the page, and a '
        'choice closes it', (tester) async {
      final opened = <String>[];
      await pumpShell(
        tester,
        mornye: true,
        width: 420,
        libraryLinks: _libraryLinks,
        onOpenLibraryLink: opened.add,
      );
      final content = find.byKey(const ValueKey('desktop-content'));
      final open = find.byKey(const ValueKey('desktop-sidebar-open'));
      final scrim = find.byKey(const ValueKey('desktop-sidebar-scrim'));
      expect(tester.getRect(content).left, 0);
      expect(tester.getRect(content).width, 420);

      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.byType(DesktopSidebar), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(DesktopSidebar),
          matching: find.text(_libraryLinks.first.label),
        ),
      );
      await tester.pumpAndSettle();
      expect(opened, [_libraryLinks.first.id]);
      expect(desktopSidebarDrawerOpen.value, isFalse);
      expect(scrim.hitTestable(), findsNothing);

      await tester.tap(open);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(410, 300));
      await tester.pumpAndSettle();
      expect(desktopSidebarDrawerOpen.value, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('small windows', () {
    for (final mornye in [false, true]) {
      final style = mornye ? 'Mornye' : 'Material';

      testWidgets('$style keeps the pages of a narrow window in reach', (
        tester,
      ) async {
        await pumpShell(tester, mornye: mornye, width: 420);
        final bar = find.byKey(const ValueKey('desktop-narrow-navigation'));
        expect(bar, findsOneWidget);
        expect(find.byType(DesktopNavigationRail), findsNothing);
        // The page fades out from the player's top to the window's edge.
        final fade = tester.getRect(
          find.byKey(const ValueKey('desktop-narrow-fade')),
        );
        final player = tester.getRect(
          mornye ? find.byType(DesktopPlayerBar) : island,
        );
        expect((fade.left, fade.right, fade.bottom), (0, 420, 800));
        expect(fade.top, lessThanOrEqualTo(player.top));
        await tester.tap(
          mornye
              ? find.descendant(of: bar, matching: find.text('library'))
              : findByTooltip('library'),
        );
        await tester.pump();
        expect(selections, [ShellTab.library]);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$style shows the player alone in a low window', (
        tester,
      ) async {
        await pumpShell(tester, mornye: mornye, width: 1000);
        final low = find.byKey(const ValueKey('desktop-low-window-player'));
        final page = tester.state(find.byType(Navigator).first);
        expect(low, findsNothing);

        tester.view.physicalSize = const Size(1000, 330);
        await tester.pumpAndSettle();
        expect(low, findsOneWidget);
        expect(find.text('content').hitTestable(), findsNothing);
        expect(find.text(_track.title).hitTestable(), findsOneWidget);

        tester.view.physicalSize = const Size(1000, 640);
        await tester.pumpAndSettle();
        expect(low, findsNothing);
        expect(find.text('content').hitTestable(), findsOneWidget);
        expect(tester.state(find.byType(Navigator).first), same(page));
        expect(tester.takeException(), isNull);
      });

      testWidgets('$style keeps the page in a low window with no song', (
        tester,
      ) async {
        await pumpShell(tester, mornye: mornye, width: 1000, item: null);
        tester.view.physicalSize = const Size(1000, 330);
        await tester.pumpAndSettle();
        expect(find.text('content').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Mornye shell at the smallest window of before', () {
    // The smallest window, 800 px wide, at three Interface sizes: 800,
    // 667 and 615 dp.
    for (final (size, sidebar) in [(1.0, 208.0), (1.2, 174.67), (1.3, 160.0)]) {
      testWidgets('the sidebar leaves the page room in an 800 px window at '
          'Interface size $size', (tester) async {
        await pumpShell(
          tester,
          mornye: true,
          width: 800,
          libraryLinks: _libraryLinks,
          interfaceSize: size == 1 ? null : size,
        );
        expect(
          tester.getSize(find.byType(DesktopSidebar)).width,
          closeTo(sidebar, 0.01),
        );
        // In window pixels, the sidebar's dp times the Interface size.
        expect(
          tester.getRect(find.byKey(const ValueKey('desktop-content'))).left,
          closeTo(sidebar * size, 0.01),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('desktop shortcuts', () {
    final navigatorKey = GlobalKey<NavigatorState>();
    late Object owner;
    late List<ShellTab> requested;

    setUp(() {
      owner = Object();
      requested = [];
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: requested.add,
      );
    });

    tearDown(() => ShellNavigationService.unregisterTabSelectionHandler(owner));

    Future<void> pumpApp(
      WidgetTester tester, {
      bool playing = false,
      bool mornye = false,
      String playerMode = 'internal',
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides(playing: playing, playerMode: playerMode),
          child: MaterialApp(
            navigatorKey: navigatorKey,
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) =>
                DesktopShortcuts(navigatorKey: navigatorKey, child: child!),
            home: const Scaffold(
              body: Column(children: [Text('home'), TextField()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool control = false,
    }) async {
      if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pump();
    }

    testWidgets(
      'custom and global controls share the player and reject conflicts',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        const channel = MethodChannel('com.zarz.mornye/window');
        final codes = <int>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'setHotKey') return null;
          final args = call.arguments as Map;
          final code = args['code'] as int;
          codes.add(code);
          return code != 66; // Simulate a Windows F8 registration conflict.
        });
        final prefs = await SharedPreferences.getInstance();
        addTearDown(() async {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(channel, null);
          await prefs.clear();
          desktopBindings.restore(prefs);
        });
        await pumpApp(tester);
        const f6 = SingleActivator(LogicalKeyboardKey.f6);
        const f7 = SingleActivator(LogicalKeyboardKey.f7);
        expect(
          await desktopBindings.assign(DesktopCommand.shuffle, f6),
          isNull,
        );
        expect(
          await desktopBindings.assign(DesktopCommand.repeat, f6),
          ShortcutProblem.duplicate,
        );
        expect(
          await desktopBindings.assign(
            DesktopCommand.repeat,
            const SingleActivator(LogicalKeyboardKey.keyA),
            global: true,
            physical: PhysicalKeyboardKey.keyA,
          ),
          ShortcutProblem.reserved,
        );
        expect(
          await desktopBindings.assign(
            DesktopCommand.repeat,
            f7,
            global: true,
            physical: PhysicalKeyboardKey.f7,
          ),
          isNull,
        );
        expect(
          await desktopBindings.assign(
            DesktopCommand.repeat,
            const SingleActivator(LogicalKeyboardKey.f8),
            global: true,
            physical: PhysicalKeyboardKey.f8,
          ),
          ShortcutProblem.unavailable,
        );
        expect(codes, [65, 66, 65]);
        await tester.pumpAndSettle();
        await press(tester, LogicalKeyboardKey.f6);
        await press(tester, LogicalKeyboardKey.f7);
        expect(controller.calls, ['shuffle true']);
        onDesktopHotKey!(DesktopCommand.repeat.index);
        expect(controller.calls, ['shuffle true', 'repeat all']);
        await desktopBindings.activate(false);
        onDesktopHotKey!(DesktopCommand.repeat.index);
        expect(controller.calls, hasLength(2));
        expect(codes.last, -1);
        desktopBindings.restore(prefs);
        expect(
          desktopBindings.globalKey(DesktopCommand.repeat)?.trigger,
          LogicalKeyboardKey.f7,
        );
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    for (final mornye in [false, true]) {
      testWidgets(
        'the sidebar command folds the ${mornye ? 'Mornye sidebar' : 'rail'} '
        'alone',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          desktopSidebarCollapsed.value = false;
          addTearDown(() => desktopSidebarCollapsed.value = false);
          await pumpApp(tester, mornye: mornye);
          Actions.maybeInvoke(
            tester.element(find.text('home')),
            const DesktopCommandIntent(DesktopCommand.toggleSidebar),
          );
          await tester.pump();
          // Each style remembers its own choice.
          expect(desktopSidebarCollapsed.value, !mornye);
          expect(desktopSidebarIcons.value, mornye);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }

    testWidgets('shuffle and repeat follow the desktop modifier', (
      tester,
    ) async {
      await pumpApp(tester);
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
      expect(controller.calls, ['shuffle true', 'repeat all']);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('saved search and global shortcuts take priority on upgrade', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      addTearDown(() async {
        await prefs.remove(DesktopBindings.prefsKey);
        desktopBindings.restore(prefs);
      });
      await prefs.setString(
        DesktopBindings.prefsKey,
        jsonEncode({
          'platform': 'windows',
          'search': [LogicalKeyboardKey.keyS.keyId, 2, 0],
          'global.next': [
            LogicalKeyboardKey.keyR.keyId,
            6,
            PhysicalKeyboardKey.keyR.usbHidUsage,
          ],
        }),
      );
      desktopBindings.restore(prefs);
      await pumpApp(tester);
      expect(desktopCommandShortcut(DesktopCommand.shuffle), isNull);
      expect(desktopCommandShortcuts(DesktopCommand.repeat), isEmpty);
      expect(
        desktopBindings.globalKey(DesktopCommand.next)?.trigger,
        LogicalKeyboardKey.keyR,
      );
      await press(tester, LogicalKeyboardKey.keyS, control: true);
      expect(requested, [ShellTab.search]);
      expect(controller.calls, isEmpty);
      expect(
        await desktopBindings.assign(DesktopCommand.shuffle, null, reset: true),
        ShortcutProblem.duplicate,
      );
      expect(
        await desktopBindings.assign(DesktopCommand.search, null, reset: true),
        isNull,
      );
      await tester.pump();
      await press(tester, LogicalKeyboardKey.keyS, control: true);
      expect(controller.calls, ['shuffle true']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('control playback and volume', (tester) async {
      await pumpApp(tester, playing: true);

      await press(tester, LogicalKeyboardKey.space);
      await press(tester, LogicalKeyboardKey.arrowRight, control: true);
      await press(tester, LogicalKeyboardKey.arrowLeft, control: true);
      expect(controller.calls, ['pause', 'next', 'previous']);

      await press(tester, LogicalKeyboardKey.arrowUp, control: true);
      await press(tester, LogicalKeyboardKey.arrowDown, control: true);
      expect(volumeWrites, [closeTo(0.55, 1e-9), closeTo(0.45, 1e-9)]);
    });

    testWidgets(
      'external mode ignores player shortcuts while navigation still works',
      (tester) async {
        await pumpApp(tester, playerMode: 'external');
        await press(tester, LogicalKeyboardKey.space);
        await press(tester, LogicalKeyboardKey.keyS, control: true);
        await press(tester, LogicalKeyboardKey.arrowRight, control: true);
        await press(tester, LogicalKeyboardKey.arrowUp, control: true);
        final context = tester.element(find.text('home'));
        for (final command in [
          DesktopCommand.lyrics,
          DesktopCommand.upNext,
          DesktopCommand.miniPlayer,
        ]) {
          Actions.maybeInvoke(context, DesktopCommandIntent(command));
        }
        await tester.pump();
        expect(controller.calls, isEmpty);
        expect(volumeWrites, isEmpty);
        expect(desktopNowPlayingOpen.value, isFalse);
        expect(desktopInspectorPanel.value, isNull);
        expect(desktopMiniPlayerOpen.value, isFalse);
        await press(tester, LogicalKeyboardKey.comma, control: true);
        expect(requested, [ShellTab.settings]);
      },
    );

    testWidgets('leave player shortcuts to a focused text field', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byType(TextField));
      await tester.pump();

      await press(tester, LogicalKeyboardKey.space);
      await press(tester, LogicalKeyboardKey.arrowRight, control: true);
      await press(tester, LogicalKeyboardKey.keyS, control: true);
      expect(controller.calls, isEmpty);

      // Escape first leaves the field, then Space plays again.
      await press(tester, LogicalKeyboardKey.escape);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>(),
        isNull,
      );
      await press(tester, LogicalKeyboardKey.space);
      expect(controller.calls, ['play']);
    });

    testWidgets('select destinations, search and settings', (tester) async {
      await pumpApp(tester);

      await press(tester, LogicalKeyboardKey.digit2, control: true);
      await press(tester, LogicalKeyboardKey.digit1, control: true);
      await press(tester, LogicalKeyboardKey.comma, control: true);
      await press(tester, LogicalKeyboardKey.keyF, control: true);
      expect(requested, [
        ShellTab.library,
        ShellTab.home,
        ShellTab.settings,
        ShellTab.search,
      ]);
    });

    testWidgets('Escape and Back close the top page', (tester) async {
      await pumpApp(tester);
      for (final close in [
        () => press(tester, LogicalKeyboardKey.escape),
        () => press(tester, LogicalKeyboardKey.bracketLeft, control: true),
      ]) {
        unawaited(
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('page')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('page'), findsOneWidget);

        await close();
        await tester.pumpAndSettle();
        expect(find.text('page'), findsNothing);
        expect(find.text('home'), findsOneWidget);
      }
    });
  });

  test('shortcut labels follow the platform', () {
    final next = desktopCommandShortcut(
      DesktopCommand.next,
      TargetPlatform.macOS,
    )!;
    expect(next.meta, isTrue);
    expect(desktopShortcutLabel(next, TargetPlatform.macOS), '⌘→');
    expect(
      desktopShortcutLabel(
        desktopCommandShortcut(DesktopCommand.lyrics, TargetPlatform.windows)!,
        TargetPlatform.windows,
      ),
      'Ctrl+Shift+L',
    );
    expect(
      desktopShortcutLabel(
        desktopCommandShortcut(
          DesktopCommand.toggleSidebar,
          TargetPlatform.macOS,
        )!,
        TargetPlatform.macOS,
      ),
      '⌃⌘S',
    );
    expect(
      desktopCommandShortcut(
        DesktopCommand.toggleSidebar,
        TargetPlatform.linux,
      ),
      isNull,
    );
  });

  testWidgets('desktop mini player drops the touch gestures', (tester) async {
    Future<void> pump() => tester.pumpWidget(
      ProviderScope(
        overrides: overrides(playing: true),
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: Center(child: MiniPlayer())),
        ),
      ),
    );

    Future<void> swipeTitle() async {
      await pump();
      await tester.pumpAndSettle();
      await tester.timedDrag(
        find.text(_track.title).hitTestable(),
        const Offset(-100, 0),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
    }

    await swipeTitle();
    expect(find.byType(Dismissible), findsNothing);
    expect(controller.calls, isEmpty);

    debugDesktopPlatformOverride = false;
    await tester.pumpWidget(const SizedBox());
    await swipeTitle();
    expect(controller.calls, ['next']);
  });

  testWidgets('the Mornye capsule marks an explicit song with the library '
      'square', (tester) async {
    await pumpShell(
      tester,
      mornye: true,
      width: 1400,
      item: const MediaItem(
        id: 'explicit',
        title: 'A loud song',
        artist: 'An artist',
        duration: Duration(minutes: 3),
        extras: {'explicit': true},
      ),
    );
    expect(find.byType(LibraryExplicitBadge), findsOneWidget);
    expect(find.byType(ExplicitBadge), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Mornye capsule keeps downloads, the mini player and '
      'dismiss in its More', (tester) async {
    final owner = Object();
    final links = <String>[];
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (_) {},
      libraryLinkHandler: (id) {
        links.add(id);
        return true;
      },
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await pumpShell(tester, mornye: true, width: 1400);
    expect(find.byType(DesktopDownloadsButton), findsNothing);
    expect(find.byKey(const ValueKey('desktop-player-mini')), findsNothing);
    expect(find.byKey(const ValueKey('desktop-player-dismiss')), findsNothing);
    for (final key in ['desktop-player-lyrics', 'desktop-player-up-next']) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }
    // More ends the LCD, before the progress track's end.
    final more = tester.getRect(
      find.byKey(const ValueKey('desktop-player-more')),
    );
    expect(
      more.right,
      lessThan(
        tester
            .getRect(find.byKey(const ValueKey('desktop-player-lyrics')))
            .left,
      ),
    );

    Future<void> choose(String label) async {
      await tester.tap(find.byKey(const ValueKey('desktop-player-more')));
      await tester.pumpAndSettle();
      // The bar's own rows end the song's menu.
      expect(find.text('Get Info'), findsOneWidget);
      for (final row in ['Downloads', 'Mini Player', 'Dismiss']) {
        expect(find.text(row), findsOneWidget);
      }
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('Downloads');
    expect(links, ['downloads']);
    // Share lyrics is offered, and says so when the song has none.
    await choose('Share lyrics');
    expect(find.text('No lyrics in this file'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    // The sleep timer opens from the menu and sets its stop.
    await choose('Sleep timer');
    // Its choices are the panel's small rows, not the phone's group.
    final timerRow = find.byKey(const ValueKey('sleep-timer-30'));
    expect(tester.getSize(timerRow).height, DesktopSheetChoiceRow.height);
    expect(find.byType(SettingsItem), findsNothing);
    await tester.tap(find.text('30 minutes'));
    await tester.pumpAndSettle();
    expect(controller.calls, ['sleep 30']);
    // Its confirmation leaves before the next click on the capsule.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await choose('Dismiss');
    expect(controller.calls, ['sleep 30', 'dismiss']);
    expect(desktopPlayerDismissed.value, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final (format, mark) in [('flac', true), ('mp3', false)]) {
    testWidgets('the Mornye capsule shows the lossless mark for $format', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        item: MediaItem(
          id: 'quality-$format',
          title: 'A song',
          artist: 'An artist',
          duration: const Duration(minutes: 3),
          extras: {
            'displayMetadata': const <String, Object?>{},
            'format': format,
          },
        ),
      );
      await tester.pumpAndSettle();
      final lossless = find.byKey(const ValueKey('desktop-player-lossless'));
      expect(lossless, mark ? findsOneWidget : findsNothing);
      if (mark) {
        expect(
          tester.getRect(lossless).right,
          lessThan(
            tester
                .getRect(find.byKey(const ValueKey('desktop-player-more')))
                .left,
          ),
        );
        expect(find.bySemanticsLabel('Lossless'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  for (final (mornye, beside, over) in [
    (false, 1240.0, 700.0),
    (true, 1210.0, 1190.0),
  ]) {
    testWidgets('the inspector is never in two places as the window crosses '
        'its limit (Mornye $mornye)', (tester) async {
      addTearDown(() => desktopInspectorPanel.value = null);
      await pumpShell(tester, mornye: mornye, width: beside);
      desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
      await tester.pumpAndSettle();
      final inspector = find.byType(DesktopInspector);
      final capsule = find.byType(DesktopPlayerBar);
      for (final width in [over, beside]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pump();
        final player = tester.getRect(capsule);
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.getRect(inspector).right, closeTo(width, 0.01));
          expect(
            tester.getRect(inspector).left,
            closeTo(width - tester.getSize(inspector).width, 0.01),
          );
          if (mornye) expect(tester.getRect(capsule), player);
        }
      }
      // Closing and opening it still moves it.
      desktopInspectorPanel.value = null;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(inspector, findsOneWidget);
      await tester.pumpAndSettle();
      expect(inspector, findsNothing);
    });
  }

  testWidgets('the rail rows move up as its header leaves a narrower window', (
    tester,
  ) async {
    await pumpShell(tester, mornye: false, width: 1240);
    final menu = find.byKey(const ValueKey('desktop-rail-menu'));
    final home = find.byKey(const ValueKey('desktop-rail:home'));
    for (final width in [1190.0, 1240.0]) {
      final from = tester.getTopLeft(home).dy;
      tester.view.physicalSize = Size(width, 800);
      await tester.pump();
      expect(tester.getTopLeft(home).dy, closeTo(from, 1));
      final places = <double>{};
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        places.add(tester.getTopLeft(home).dy);
      }
      await tester.pumpAndSettle();
      expect(places.length, greaterThan(4));
      expect((tester.getTopLeft(home).dy - from).abs(), greaterThan(40));
      expect(menu, width < 1200 ? findsNothing : findsOneWidget);
    }
  });

  for (final mornye in [false, true]) {
    testWidgets('a dismissed player leaves with its song (Mornye $mornye)', (
      tester,
    ) async {
      final items = StreamController<MediaItem?>()..add(_track);
      addTearDown(items.close);
      final ended = Completer<void>();
      controller
        ..onDismiss = (() => items.add(null))
        ..dismissed = ended.future;
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        mediaItems: items.stream,
        playerExpanded: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('desktop-player-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dismiss'));
      final bar = find.byType(DesktopPlayerBar);
      final song = find.descendant(of: bar, matching: find.text('A song'));
      // The song ends at once, the call that ends it only later.
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('Not playing'), findsNothing);
        if (bar.evaluate().isNotEmpty) expect(song, findsOneWidget);
      }
      expect(bar, findsNothing);
      ended.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('the first song fades in over the idle player '
        '(Mornye $mornye)', (tester) async {
      final items = StreamController<MediaItem?>()..add(null);
      addTearDown(items.close);
      await pumpShell(
        tester,
        mornye: mornye,
        width: 1400,
        mediaItems: items.stream,
      );
      await tester.pumpAndSettle();
      items.add(_track);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final title = find.descendant(
        of: find.byType(DesktopPlayerBar),
        matching: find.text('A song'),
      );
      double opacity() => tester
          .widgetList<FadeTransition>(
            find.ancestor(of: title, matching: find.byType(FadeTransition)),
          )
          .fold(1, (shown, fade) => shown * fade.opacity.value);
      expect(opacity(), lessThan(0.5));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
    });
  }

  testWidgets('the player bar readies the colour Now Playing opens on', (
    tester,
  ) async {
    final cover = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('bar-cover-');
      final recorder = PictureRecorder();
      Canvas(recorder).drawColor(Colors.green, BlendMode.src);
      final image = await recorder.endRecording().toImage(16, 16);
      final bytes = await image.toByteData(format: ImageByteFormat.png);
      final file = File('${directory.path}/cover.png');
      return file.writeAsBytes(bytes!.buffer.asUint8List());
    });
    addTearDown(() => cover!.parent.deleteSync(recursive: true));
    await tester.runAsync(() async {
      await pumpShell(
        tester,
        mornye: true,
        width: 1400,
        item: _track.copyWith(artUri: cover!.uri),
      );
      await tester.pump();
      for (var i = 0; i < 100; i++) {
        if (CoverPalette.peekSourceColor('${cover.uri}') != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(
      CoverPalette.peekSourceColor(cover!.uri.toString())?.toARGB32(),
      Colors.green.toARGB32(),
    );
    // Its cover is the decode the large one shows until its own is there.
    final artwork = tester.widget<PlayerArtwork>(
      find.descendant(
        of: find.byType(DesktopPlayerBar),
        matching: find.byType(PlayerArtwork),
      ),
    );
    expect(artwork.cacheWidth, PlayerArtwork.miniCacheWidth);
  });

  testWidgets('the player bar readies the cover of the next song', (
    tester,
  ) async {
    const cover = 'file:///covers/next.png';
    await pumpShell(tester, mornye: false, width: 1400, nextCover: cover);
    final key = await coverImageProvider(
      cover,
      cacheWidth: PlayerArtwork.miniCacheWidth,
    )!.obtainKey(ImageConfiguration.empty);
    bool asked() => imageCache.statusForKey(key).tracked;
    expect(asked(), isFalse);
    await tester.pump(PlayerNextArtworkPrewarmer.settle);
    expect(asked(), isTrue);
  });

  testWidgets('the lossless mark stays while the next song is read', (
    tester,
  ) async {
    RustFfiBackend.debugShared = RustFfiBackend(
      openTransport: _SlowReads.new,
      loadConfig: () async => const DesktopBackendConfig(
        appSupportDir: '/support',
        documentsDir: '/documents',
        tempDir: '/tmp',
      ),
    );
    addTearDown(() => RustFfiBackend.debugShared = null);
    MediaItem song(String name, String type) => MediaItem(
      id: name,
      title: name,
      artist: 'An artist',
      duration: const Duration(minutes: 3),
      extras: {'source': '/music/$name.$type'},
    );
    final items = StreamController<MediaItem?>()..add(song('one', 'flac'));
    addTearDown(items.close);
    await pumpShell(
      tester,
      mornye: true,
      width: 1400,
      mediaItems: items.stream,
    );
    final mark = find.byKey(const ValueKey('desktop-player-lossless'));
    Future<void> wait() async {
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await wait();
    expect(mark, findsOneWidget);
    final place = tester.getRect(mark);
    items.add(song('two', 'flac'));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getRect(mark), place);
    }
    items.add(song('three', 'mp3'));
    await wait();
    expect(mark, findsNothing);
  });
}

/// Reads a file's tags after 100 ms.
class _SlowReads implements NativeBackendTransport {
  late NativeMessageListener _listener;

  @override
  void init(Uint8List configJson, NativeMessageListener listener) =>
      _listener = listener;

  @override
  void call(int id, String method, Uint8List argsJson, Uint8List? bytes) {
    final lossless = utf8.decode(argsJson).contains('.flac');
    final answer = method == 'readFileMetadata'
        ? {
            'format': lossless ? 'flac' : 'mp3',
            if (lossless) 'bit_depth': 16,
            'sample_rate': 44100,
            // Its own lyrics, so no file beside it is looked for.
            'lyrics': '[00:01.00]A line',
          }
        : null;
    Timer(
      const Duration(milliseconds: 100),
      () => _listener(
        id,
        NativeMessageKind.result,
        utf8.encode(jsonEncode(answer)),
      ),
    );
  }

  @override
  void subscribe(int kind) {}

  @override
  void unsubscribe(int kind) {}
}
