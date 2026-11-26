import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/mornye_full_screen_cover_bar.dart';
import 'package:mornye/widgets/mornye_playback_time.dart';
import 'package:mornye/widgets/mornye_player_layout.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_lyric_preview.dart';
import 'package:mornye/widgets/player_lyrics_controls.dart';
import 'package:mornye/widgets/player_playback_controls.dart';

import 'support/fixed_settings.dart';

class _CurrentItem extends CurrentMediaItemNotifier {
  _CurrentItem(this._item);
  final MediaItem _item;
  @override
  Stream<MediaItem?> build() => Stream.value(_item);
}

const _lrc = '''
[00:00.00]
[00:05.00]First example line
[00:10.00]Second example line
''';

const _item = MediaItem(
  id: 'example',
  title: 'Example Song',
  artist: 'Example Artist, Second Artist',
  duration: Duration(seconds: 180),
  extras: {'source': '/music/example.flac'},
);

void main() {
  /// The full controls stay mounted: whether a fade above them hides them.
  bool fullControlsHidden(WidgetTester tester) => tester
      .widgetList<PlayerLyricsControlsVisibility>(
        find.ancestor(
          of: find.byType(PlayerPlaybackControls),
          matching: find.byType(PlayerLyricsControlsVisibility),
        ),
      )
      .any((fade) => fade.hidden);

  /// The Mornye player page over an animated cover that may fill the screen.
  Future<int Function()> pumpPlayer(
    WidgetTester tester, {
    required bool controlsHidden,
    bool mayFill = true,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final lyrics = LyricsParser.parse(_lrc);
    final metadata = PlayerMetadataController(
      parseLyrics: (_) async => lyrics,
      readMetadata: (_) async => {
        'title': _item.title,
        'artist': _item.artist,
        'lyrics': _lrc,
      },
    );
    addTearDown(metadata.dispose);
    await metadata.load(_item);
    final seekPreview = PlaybackSeekPreview();
    addTearDown(seekPreview.dispose);
    final playback = StreamController<PlaybackState>.broadcast();
    addTearDown(playback.close);
    var toggles = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWith(() => _CurrentItem(_item)),
          playbackStateProvider.overrideWith((ref) => playback.stream),
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(playerShowLyricSnippet: true),
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: MornyePlayerLayout(
              mediaItem: _item,
              metadata: metadata,
              seekPreview: seekPreview,
              colorScheme: const ColorScheme.dark(),
              page: 0,
              motionArtwork: const SizedBox.expand(),
              artworkAspectRatio: 3 / 4,
              coverControlsHidden: controlsHidden,
              onToggleCoverControls: mayFill ? () => toggles++ : null,
              insetArtwork: false,
              artworkTopInset: 0,
              artworkKeys: (
                header: GlobalKey(),
                controls: GlobalKey(),
                volume: GlobalKey(),
                expanded: GlobalKey(),
                compact: GlobalKey(),
              ),
              lyricsControlsHidden: false,
              lyricsOptionsOpen: false,
              lyricsBuilder: (_) => const SizedBox.shrink(),
              lyricsOptions: null,
              onPageChanged: (_) {},
              onTrackNavigation: (_, _) async {},
              onMoreActions: (_, _, _) async {},
            ),
          ),
        ),
      ),
    );
    playback.add(
      PlaybackState(
        playing: true,
        processingState: AudioProcessingState.ready,
        updatePosition: const Duration(seconds: 7),
      ),
    );
    await tester.pumpAndSettle();
    return () => toggles;
  }

  testWidgets('only the song, its lyric line and the timeline stay over a '
      'cover that fills the screen', (tester) async {
    final toggles = await pumpPlayer(tester, controlsHidden: true);

    final bar = find.byType(MornyeFullScreenCoverBar);
    Finder inBar(Finder finder) => find.descendant(of: bar, matching: finder);
    expect(bar, findsOneWidget);
    // The full controls stay mounted, unseen and out of reach.
    expect(find.byType(PlayerPlaybackControls), findsOneWidget);
    expect(fullControlsHidden(tester), isTrue);
    expect(inBar(find.byType(PlayerArtwork)), findsOneWidget);
    // A title that scrolls is drawn twice.
    expect(inBar(find.text('Example Song')), findsWidgets);
    expect(inBar(find.text('Example Artist, Second Artist')), findsWidgets);
    expect(inBar(find.byType(PlayerLyricPreview)), findsOneWidget);
    expect(inBar(find.byType(PlaybackSeekSlider)), findsOneWidget);

    final times = tester
        .widgetList<MornyePlaybackTime>(inBar(find.byType(MornyePlaybackTime)))
        .toList();
    expect(times, hasLength(2));
    expect(times.first.seconds, 7);
    expect(times.last.seconds, 173);

    // A tap on the cover asks for the controls back.
    await tester.tapAt(const Offset(200, 200));
    expect(toggles(), 1);
  });

  testWidgets('a tap on the cover asks to hide the full controls', (
    tester,
  ) async {
    final toggles = await pumpPlayer(tester, controlsHidden: false);

    expect(find.byType(MornyeFullScreenCoverBar), findsNothing);
    expect(fullControlsHidden(tester), isFalse);

    await tester.tapAt(const Offset(200, 120));
    expect(toggles(), 1);
  });

  testWidgets('a cover that may not fill the screen keeps the controls and '
      'takes no tap', (tester) async {
    final toggles = await pumpPlayer(
      tester,
      controlsHidden: true,
      mayFill: false,
    );

    expect(find.byType(MornyeFullScreenCoverBar), findsNothing);
    expect(fullControlsHidden(tester), isFalse);

    await tester.tapAt(const Offset(200, 120));
    expect(toggles(), 0);
  });
}
