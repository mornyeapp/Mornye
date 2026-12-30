import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/screens/settings/song_mixer_settings_page.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/song_parts_model.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/song_mixer/mixer_painter.dart';
import 'package:mornye/widgets/song_mixer/mixer_picture.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';
import 'support/song_parts_fakes.dart';

void main() {
  late FakeSongPartsStore store;
  late FakeSongPartsBench bench;

  tearDown(() => playbackSongPartsModel.value = null);

  testWidgets('the preview rests offstage and under reduced motion', (
    tester,
  ) async {
    addTearDown(DecorativePhase.debugResetClock);
    Future<void> showPreview({bool visible = true, bool still = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: TickerMode(
              enabled: visible,
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: still),
                child: Center(
                  child: MixerPicture(split: still, upright: false),
                ),
              ),
            ),
          ),
        );
    await showPreview();
    expect(DecorativePhase.debugClockRunning, isTrue);
    await showPreview(visible: false);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await showPreview(still: true);
    expect(DecorativePhase.debugClockRunning, isFalse);
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<MixerPainter>()
        .single;
    expect(painter.scene.fanned, 1);
    expect(painter.scene.settled, isTrue);
    await showPreview();
    expect(DecorativePhase.debugClockRunning, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  Future<void> turn(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<ProviderContainer> show(
    WidgetTester tester, {
    MenuForm form = MenuForm.phone,
    bool mornye = false,
    bool builtIn = true,
    bool fast = true,
    TextDirection direction = TextDirection.ltr,
    double textScale = 1,
  }) async {
    debugDesktopPlatformOverride = form == MenuForm.computer;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view
      ..physicalSize = form.size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    store = FakeSongPartsStore();
    bench = FakeSongPartsBench(fast: fast);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          songPartsBuiltInProvider.overrideWithValue(builtIn),
          songPartsModelStoreProvider.overrideWithValue(store),
          songPartsBenchProvider.overrideWithValue(bench),
          songPartsHttpClientProvider.overrideWithValue(ClosableClient.new),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Directionality(textDirection: direction, child: child!),
          ),
          home: const SongMixerSettingsPage(),
        ),
      ),
    );
    await turn(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(SongMixerSettingsPage)),
    );
  }

  bool splitPicture(WidgetTester tester) =>
      tester.widget<MixerPicture>(find.byType(MixerPicture)).split;

  final model = find.byKey(const ValueKey('song-parts-model'));
  final builtInRow = find.byKey(const ValueKey('song-parts-built-in'));

  for (final mornye in [false, true]) {
    for (final form in MenuForm.values) {
      testWidgets('the model can take over from the system on ${form.name} '
          '(mornye: $mornye)', (tester) async {
        final container = await show(tester, form: form, mornye: mornye);
        expect(splitPicture(tester), isFalse);
        expect(find.text('Needs a model, 80.1 MB'), findsOneWidget);

        await tester.ensureVisible(model);
        await tester.pump();
        await tester.tap(find.byTooltip('Download'));
        await turn(tester);
        store.progress!(songPartsModelFile.size ~/ 2);
        await tester.pump();
        expect(find.text('Downloading, 50%'), findsOneWidget);
        store.arriving!.complete();
        await turn(tester);
        expect(find.text('80.1 MB on this device'), findsOneWidget);
        expect(playbackSongPartsModel.value, '/model');
        expect(splitPicture(tester), isTrue);

        await tester.tap(builtInRow);
        await turn(tester);
        expect(container.read(settingsProvider).songMixerModel, isFalse);
        expect(playbackSongPartsModel.value, isNull);
        expect(splitPicture(tester), isFalse);
        await tester.tap(model);
        await turn(tester);
        expect(playbackSongPartsModel.value, '/model');

        await tester.tap(find.byKey(const ValueKey('song-parts-delete')));
        await turn(tester);
        await tester.tap(find.text('Delete').hitTestable());
        await turn(tester);
        expect(store.path, isNull);
        expect(find.text('Needs a model, 80.1 MB'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'the sliders lie until they are set upright (mornye: $mornye)',
      (tester) async {
        final container = await show(tester, mornye: mornye);
        bool upright() =>
            tester.widget<MixerPicture>(find.byType(MixerPicture)).upright;
        expect(upright(), isFalse);
        // A connected group keeps a second copy of its words to measure them.
        await tester.tap(find.text('Vertical').hitTestable());
        await turn(tester);
        expect(container.read(settingsProvider).songMixerUpright, isTrue);
        expect(upright(), isTrue);
        await tester.tap(find.text('Horizontal').hitTestable());
        await turn(tester);
        expect(container.read(settingsProvider).songMixerUpright, isFalse);
        expect(upright(), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a device too slow for the model has nothing to choose', (
    tester,
  ) async {
    await show(tester, fast: false);
    expect(find.text('Slider direction'), findsOneWidget);
    expect(find.text('Parts of a song'), findsNothing);
    expect(model, findsNothing);
    expect(splitPicture(tester), isFalse);
  });

  testWidgets('without the system there is only the model', (tester) async {
    await show(tester, builtIn: false);
    expect(builtInRow, findsNothing);
    expect(splitPicture(tester), isTrue);

    // A device that turns out too slow is told so, and not asked again.
    bench.passing = false;
    await tester.tap(find.byTooltip('Download'));
    await turn(tester);
    store.arriving!.complete();
    await turn(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(store.path, isNull);
  });

  testWidgets('large text from right to left fits on a phone', (tester) async {
    await show(tester, direction: TextDirection.rtl, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
