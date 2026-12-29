import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/playback_settings_page.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/playback_gain_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sliderKey = ValueKey('playback-gain-slider');
const _rememberKey = ValueKey('playback-gain-remember');

const _song = MediaItem(id: 'song', title: 'Song', artist: 'Artist');

const _station = MediaItem(
  id: 'radio:station',
  title: 'Example FM',
  extras: {'kind': 'radio', 'collectionId': 'station'},
);

const _bookPart = MediaItem(
  id: 'book:part',
  title: 'Part one',
  extras: {'kind': 'book', 'collectionId': 'book'},
);

class _Player extends MusicPlayerController {
  final own = <double?>[];
  final previews = <double?>[];

  @override
  Future<void> setOwnGain(double? db) async => own.add(db);

  @override
  void previewGain(double? db) => previews.add(db);
}

ThemeData _theme(bool mornye) =>
    mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light();

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required bool mornye,
  required _Player player,
  MediaItem? item,
  double? ownGain,
  AppSettings settings = const AppSettings(),
  Size size = const Size(420, 900),
  Widget? home,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => Stream.value(item),
      ),
      musicPlayerControllerProvider.overrideWithValue(player),
      playerOwnGainProvider.overrideWithValue(ownGain),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: _theme(mornye),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home:
            home ??
            Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPlaybackGainSheet(context),
                  child: const Text('Open'),
                ),
              ),
            ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

AppSlider _slider(WidgetTester tester) =>
    tester.widget<AppSlider>(find.byKey(_sliderKey));

/// Drags the slider to [fraction] of its width and runs [whileDragging]
/// before letting go.
Future<void> _drag(
  WidgetTester tester,
  double fraction, {
  void Function()? whileDragging,
}) async {
  final rect = tester.getRect(find.byKey(_sliderKey));
  final gesture = await tester.startGesture(rect.center);
  await tester.pump();
  await gesture.moveBy(const Offset(30, 0));
  await tester.pump();
  await gesture.moveTo(
    Offset(rect.left + rect.width * fraction, rect.center.dy),
  );
  await tester.pump();
  whileDragging?.call();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => playbackGainSupport.value = PlaybackGainSupport.full);

  test('labels carry the sign and the unit', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(playbackGainLabel(en, 6), '+6 dB');
    expect(playbackGainLabel(en, -3), '−3 dB');
    expect(playbackGainLabel(en, 0), '0 dB');
    const settings = AppSettings(playbackGain: 4);
    expect(playbackGainSummary(en, settings), '+4 dB');
    expect(playbackGainSummary(en, settings, own: -2), '−2 dB');
    expect(playbackGainSummary(en, settings, own: 0), isNull);
    playbackGainSupport.value = PlaybackGainSupport.none;
    expect(playbackGainSummary(en, settings), isNull);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: the slider is heard live and saves on release', (
      tester,
    ) async {
      final player = _Player();
      final container = await _pump(tester, mornye: mornye, player: player);
      await _open(tester);
      // Nothing plays, so there is nothing to remember it for.
      expect(find.byKey(_rememberKey), findsNothing);
      await _drag(
        tester,
        0.85,
        whileDragging: () {
          expect(player.previews.last, greaterThan(4));
          expect(container.read(settingsProvider).playbackGain, 0);
        },
      );
      final saved = container.read(settingsProvider).playbackGain;
      expect(saved, greaterThan(4));
      expect(saved, saved.roundToDouble());
      expect(player.previews.last, isNull);
      expect(player.own, isEmpty);
      expect(find.text('+${saved.round()} dB'), findsWidgets);

      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).playbackGain, 0);
      expect(find.text('0 dB'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a song remembers the gain shown', (tester) async {
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        player: player,
        item: _song,
        settings: const AppSettings(playbackGain: 3),
      );
      await _open(tester);
      expect(find.text('Remember for this song'), findsOneWidget);
      await tester.tap(find.byKey(_rememberKey));
      await tester.pumpAndSettle();
      expect(player.own, [3]);
    });

    testWidgets('$style: a song with its own gain edits and forgets it', (
      tester,
    ) async {
      final player = _Player();
      final container = await _pump(
        tester,
        mornye: mornye,
        player: player,
        item: _bookPart,
        ownGain: -5,
        settings: const AppSettings(playbackGain: 3),
      );
      await _open(tester);
      expect(find.text('Remember for this book'), findsOneWidget);
      expect(_slider(tester).value, -5);
      await _drag(tester, 0.85);
      expect(player.own.single, greaterThan(4));
      expect(container.read(settingsProvider).playbackGain, 3);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(player.own.last, 0);
      await tester.tap(find.byKey(_rememberKey));
      await tester.pumpAndSettle();
      expect(player.own.last, isNull);
      expect(container.read(settingsProvider).playbackGain, 3);
    });

    testWidgets('$style: a station keeps none of its own', (tester) async {
      await _pump(tester, mornye: mornye, player: _Player(), item: _station);
      await _open(tester);
      expect(find.byKey(_rememberKey), findsNothing);
      expect(_slider(tester).onChanged, isNotNull);
    });

    testWidgets('$style: the sheet says what the output cannot do', (
      tester,
    ) async {
      await _pump(
        tester,
        mornye: mornye,
        player: _Player(),
        item: _song,
        settings: const AppSettings(playbackGain: 3),
      );
      await _open(tester);
      final l10n = AppLocalizations.of(tester.element(find.byKey(_sliderKey)));
      expect(find.text(l10n.playbackGainLowerOnly), findsNothing);
      playbackGainSupport.value = PlaybackGainSupport.lowerOnly;
      await tester.pumpAndSettle();
      expect(find.text(l10n.playbackGainLowerOnly), findsOneWidget);
      expect(_slider(tester).onChanged, isNotNull);
      playbackGainSupport.value = PlaybackGainSupport.none;
      await tester.pumpAndSettle();
      expect(find.text(l10n.playbackGainUnavailable), findsOneWidget);
      expect(_slider(tester).onChanged, isNull);
      expect(
        tester.widget<SettingsSwitchItem>(find.byKey(_rememberKey)).enabled,
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a computer opens a compact dialog', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final player = _Player();
      await _pump(
        tester,
        mornye: mornye,
        player: player,
        item: _song,
        size: const Size(1200, 800),
      );
      await _open(tester);
      final remember = find.byKey(_rememberKey);
      expect(
        tester.widget(remember),
        mornye ? isA<DesktopCheckRow>() : isA<SettingsSwitchItem>(),
      );
      expect(
        tester.widget(find.byKey(_sliderKey)),
        mornye ? isA<DesktopSlider>() : isA<AppSlider>(),
      );
      await tester.tap(remember);
      await tester.pumpAndSettle();
      expect(player.own, [0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: Playback settings opens the sheet', (tester) async {
      await _pump(
        tester,
        mornye: mornye,
        player: _Player(),
        settings: const AppSettings(playbackGain: 5),
        size: const Size(1200, 1600),
        home: PlaybackSettingsPage(
          section: mornye ? null : PlaybackSettingsSection.sound,
        ),
      );
      final row = find.byWidgetPredicate(
        (widget) => widget is SettingsItem && widget.title == 'Gain',
      );
      await tester.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SettingsItem>(row).subtitle, '+5 dB');
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(PlaybackGainControls), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
