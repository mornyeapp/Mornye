import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/screens/equalizer/equalizer_line.dart';
import 'package:mornye/screens/equalizer/headphones_sheet.dart';
import 'package:mornye/screens/equalizer/sound_shape.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/services/headphones/autoeq_directory.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _list = '''
- [Acme HP-1](./oratory1990/over-ear/Acme%20HP-1) by oratory1990
- [Acme HP-1](./crinacle/over-ear/Acme%20HP-1) by crinacle
- [Zeta Buds](./oratory1990/in-ear/Zeta%20Buds) by oratory1990
''';

String _profile(double gain) =>
    '''
Preamp: -6.2 dB
Filter 1: ON LSC Fc 105 Hz Gain $gain dB Q 0.70
Filter 2: ON PK Fc 3200 Hz Gain -4.4 dB Q 2.60
''';

const _headphones = LyricsOutput('bluetooth', 'Acme HP-1');

const _phone = Size(412, 915);

/// A directory that answers from here, after [wait], or not at all.
AutoEqDirectory _directory({bool offline = false, Future<void>? wait}) =>
    AutoEqDirectory(
      directory: () async => throw const FileSystemException('none'),
      client: MockClient((request) async {
        await wait;
        if (offline) throw const SocketException('offline');
        final path = request.url.path;
        return http.Response(
          path.endsWith('INDEX.md')
              ? _list
              : _profile(path.contains('crinacle') ? 2 : 5.5),
          200,
        );
      }),
    );

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Size size = _phone,
  LyricsOutput? output = _headphones,
  bool offline = false,
  Future<void>? wait,
  bool mornye = false,
  Locale locale = const Locale('en'),
  double text = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final directory = _directory(offline: offline, wait: wait);
  final container = ProviderContainer(
    overrides: [
      lyricsOutputSourceProvider.overrideWithValue(ValueNotifier(output)),
      autoEqDirectoryProvider.overrideWithValue(directory),
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(() async {
    await container.read(equalizerProvider.notifier).ensureLoaded();
    if (!offline && wait == null) await directory.index();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: text,
          child: child!,
        ),
        home: const EqualizerScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Takes the page down, so its last writes and timers end with the test.
Future<void> _close(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 5));
}

final _shape = find.byType(SoundShape);

/// Where [hz] at [gain] lies on the shape.
Offset _at(WidgetTester tester, double hz, [double gain = 0]) {
  final rect = tester.getRect(_shape);
  final edge = tester.widget<SoundShape>(_shape).edge;
  return rect.topLeft +
      Offset(
        edge + SoundAxis.placeOf(hz) * (rect.width - 2 * edge),
        rect.height * .46 - gain / 15 * rect.height * .34,
      );
}

EqualizerSettings _now(ProviderContainer container) =>
    container.read(equalizerProvider).settings;

Future<void> _showBands(WidgetTester tester, String label) async {
  await tester.tap(
    find
        .descendant(
          of: find.byType(SettingsSegmentedChoice<int>),
          matching: find.text(label),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

/// Opens the sheet of headphones, whose list answers outside the fake clock.
Future<void> _openHeadphones(WidgetTester tester) async {
  await tester.tap(find.text('AutoEq'));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String model) async {
  await tester.tap(find.text(model).last);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 20)),
  );
  await tester.pump();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playbackEqualizer.value = const EqualizerSettings();
    playbackEqualizerError.value = null;
    usbAudioStatus.value = const UsbAudioStatus();
  });

  testWidgets('a pulled band follows the finger, wakes the equalizer and '
      'leaves the page where it is', (tester) async {
    final container = await _pump(tester);
    expect(_now(container).enabled, isFalse);
    final finger = await tester.startGesture(_at(tester, 1000));
    await finger.moveTo(_at(tester, 1000, 3));
    await tester.pump();
    final page = tester.widget<Scaffold>(find.byType(Scaffold));
    await finger.moveTo(_at(tester, 1000, 6));
    await tester.pump();
    expect(_now(container).enabled, isTrue);
    expect(_now(container).gains, [0, 0, 0, 0, 0, 6, 0, 0, 0, 0]);
    expect(playbackEqualizer.value.gains[5], 6);
    // Only the shape is built again under the finger.
    expect(tester.widget<Scaffold>(find.byType(Scaffold)), same(page));
    expect(
      tester.state<ScrollableState>(find.byType(Scrollable).first).position,
      isA<ScrollPosition>().having((p) => p.pixels, 'pixels', 0),
    );
    // Past the end it gives, and stays at the most a band takes.
    await finger.moveTo(_at(tester, 1000, 19));
    await tester.pump();
    expect(_now(container).gains[5], 15);
    await finger.up();
    await tester.pumpAndSettle();

    // A second tap on the band puts it back.
    await tester.tapAt(_at(tester, 1000));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(_at(tester, 1000));
    await tester.pumpAndSettle();
    expect(_now(container).gains, everyElement(0));
    await _close(tester);
  });

  testWidgets('a finger drawn across the shape sets every band on its way', (
    tester,
  ) async {
    final container = await _pump(tester);
    final finger = await tester.startGesture(_at(tester, 31.25));
    await finger.moveTo(_at(tester, 40));
    await finger.moveTo(_at(tester, 125, 4));
    await finger.moveTo(_at(tester, 1000, 4));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_now(container).gains.sublist(2, 6), everyElement(4));
    expect(_now(container).gains[1], inExclusiveRange(0, 4));
    expect(_now(container).gains.sublist(6), everyElement(0));
    await _close(tester);
  });

  testWidgets('a finger beside the line scrolls the page, and draws when it '
      'goes across', (tester) async {
    final container = await _pump(tester);
    double scrolled() => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    Offset below(double hz) =>
        Offset(_at(tester, hz).dx, tester.getRect(_shape).top + 240);

    await tester.dragFrom(below(1000), const Offset(4, -160));
    await tester.pumpAndSettle();
    expect(scrolled(), greaterThan(100));
    // Nor does the resting compare button keep the finger.
    await tester.drag(find.text('Hold to compare'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(scrolled(), 0);
    expect(_now(container).gains, everyElement(0));
    expect(_now(container).enabled, isFalse);

    final finger = await tester.startGesture(below(250));
    await finger.moveBy(const Offset(30, 0));
    await finger.moveTo(below(1000) - const Offset(0, 40));
    await finger.up();
    await tester.pumpAndSettle();
    expect(scrolled(), 0);
    expect(_now(container).gains[5], greaterThan(2));
    await _close(tester);
  });

  testWidgets('filters are added, widened and removed on the shape', (
    tester,
  ) async {
    final container = await _pump(tester, size: const Size(412, 1500));
    await _showBands(tester, 'Parametric');
    expect(_now(container).parametric, isTrue);
    expect(find.textContaining('No filters yet'), findsOneWidget);

    await tester.tapAt(_at(tester, 1000, 6));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    var filter = _now(container).filters.single;
    expect(filter.frequency, closeTo(1000, 30));
    expect(filter.gain, closeTo(6, .3));

    // The handle beside the point makes it narrower or wider.
    final q = filter.q;
    final edge = filter.frequency * math.pow(2, octavesOf(q) / 2);
    await tester.dragFrom(
      _at(tester, edge.toDouble(), filter.gain) + const Offset(30, 0),
      const Offset(50, 0),
    );
    await tester.pumpAndSettle();
    filter = _now(container).filters.single;
    expect(filter.q, lessThan(q));
    expect(filter.frequency, closeTo(1000, 30));

    await tester.ensureVisible(find.text('Remove filter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove filter'));
    await tester.pumpAndSettle();
    expect(_now(container).filters, isEmpty);
    await _close(tester);
  });

  testWidgets('holding the comparison plays the song without the equalizer', (
    tester,
  ) async {
    final container = await _pump(tester);
    container
        .read(equalizerProvider.notifier)
        .update(const EqualizerSettings(enabled: true, bass: 5));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Hold to compare')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Without the equalizer'), findsOneWidget);
    expect(playbackEqualizer.value.bass, 0);
    expect(_now(container).bass, 5);
    await finger.up();
    await tester.pumpAndSettle();
    expect(playbackEqualizer.value.bass, 5);

    // Leaving while it is held ends the comparison too.
    await tester.startGesture(tester.getCenter(find.text('Hold to compare')));
    await tester.pump();
    expect(playbackEqualizer.value.bass, 0);
    await _close(tester);
    expect(playbackEqualizer.value.bass, 5);
  });

  testWidgets('names the sound behind the shape, and hides it for good', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    var container = await _pump(tester);
    final key = find.text('With equalizer');
    double shown() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(of: key, matching: find.byType(AnimatedOpacity)).first,
        )
        .opacity;
    bool behind() => tester.widget<SoundShape>(_shape).showsWithout;
    // Both sounds are the same here.
    expect(shown(), 0);
    const bass = EqualizerSettings(enabled: true, bass: 5);
    container.read(equalizerProvider.notifier).update(bass);
    await tester.pumpAndSettle();
    expect(shown(), 1);
    expect(behind(), isTrue);

    final (front, behindIt) = (
      tester.getRect(key),
      tester.getRect(find.text('Without')),
    );
    expect(front.center.dy, moreOrLessEquals(behindIt.center.dy, epsilon: .5));

    // It leaves room for the value of a band that is held.
    final finger = await tester.startGesture(_at(tester, 1000));
    await tester.pump(const Duration(milliseconds: 300));
    expect(shown(), 0);
    await finger.up();
    await tester.pumpAndSettle();
    expect(shown(), 1);

    final before = _now(container);
    await tester.tap(find.text('Without'));
    await tester.pumpAndSettle();
    expect(behind(), isFalse);
    expect(_now(container), before);
    await _close(tester);

    container = await _pump(tester);
    expect(behind(), isFalse);
    await _close(tester);
  });

  testWidgets('presets keep the bands and the sound made by hand', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _showBands(tester, '31');
    expect(_now(container).gains, hasLength(31));
    expect(find.text('Custom'), findsNothing);
    final finger = await tester.startGesture(_at(tester, 1000));
    await finger.moveTo(_at(tester, 1000, 3));
    await finger.moveTo(_at(tester, 1000, 5));
    await finger.up();
    await tester.pumpAndSettle();
    final hand = _now(container).gains;

    Finder tile(String name) =>
        find.byKey(ValueKey('equalizer-preset-$name'), skipOffstage: false);
    await tester.scrollUntilVisible(
      tile('Rock').first,
      120,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(tile('Rock').first);
    await tester.pumpAndSettle();
    expect(_now(container).gains, hasLength(31));
    expect(_now(container).gains.first, 4);

    await tester.drag(find.byType(ListView), const Offset(2000, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('equalizer-hand')));
    await tester.pumpAndSettle();
    expect(_now(container).gains, hand);

    // While it plays, a tap saves it.
    await tester.tap(find.byKey(const ValueKey('equalizer-hand')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Desk');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(container.read(equalizerProvider).presets.single.name, 'Desk');
    await _close(tester);
  });

  final sheets = find.byType(BottomSheet, skipOffstage: false);

  testWidgets('saving a preset asks its name and to replace one in the menu', (
    tester,
  ) async {
    final container = await _pump(tester);
    final saved = container.read(equalizerProvider.notifier)
      ..update(_now(container).copyWith(enabled: true))
      ..savePreset('Desk');
    saved.update(EqualizerPreset.builtIn.last.settings);
    await tester.pumpAndSettle();
    EqualizerPreset desk() => container.read(equalizerProvider).presets.single;
    final before = desk().settings;

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save preset'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.enterText(find.byType(EditableText), 'Desk');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Replace "Desk"?'), findsOneWidget);
    expect(sheets, findsOneWidget);

    // Back to the name as it was typed, and to the menu.
    await tester.tap(find.text('Cancel').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Desk').hitTestable(), findsOneWidget);
    expect(desk().settings, before);
    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Share preset').hitTestable(), findsOneWidget);
    expect(sheets, findsOneWidget);

    await tester.tap(find.text('Save preset').hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Desk');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Replace'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(desk().settings, isNot(before));
    await _close(tester);
  });

  testWidgets('a reset is asked in the menu, and Cancel leads to its rows', (
    tester,
  ) async {
    final container = await _pump(tester);
    container
        .read(equalizerProvider.notifier)
        .update(EqualizerPreset.builtIn.last.settings);
    await tester.pumpAndSettle();
    final before = _now(container);
    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(sheets, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_now(container), before);
    expect(sheets, findsOneWidget);
    await tester.tap(find.text('Reset').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(_now(container), isNot(before));
    await _close(tester);
  });

  testWidgets('all presets ask to delete one and name the own sound in their '
      'sheet', (tester) async {
    final container = await _pump(tester);
    container.read(equalizerProvider.notifier)
      ..update(EqualizerPreset.builtIn.last.settings)
      ..savePreset('Desk');
    await tester.pumpAndSettle();
    // A sound no preset has.
    final finger = await tester.startGesture(_at(tester, 1000));
    await finger.moveTo(_at(tester, 1000, 3));
    await finger.moveTo(_at(tester, 1000, 5));
    await finger.up();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('All'),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Delete preset'));
    await tester.pumpAndSettle();
    expect(sheets, findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(sheets, findsOneWidget);
    expect(container.read(equalizerProvider).presets, isEmpty);
    expect(find.byTooltip('Delete preset'), findsNothing);

    // The own sound plays, so a tap saves it.
    final own = find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byKey(const ValueKey('equalizer-hand')),
        )
        .first;
    await tester.tap(own);
    await tester.pumpAndSettle();
    expect(sheets, findsOneWidget);
    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();
    expect(sheets, findsOneWidget);
    await tester.tap(own);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'Porch');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    expect(container.read(equalizerProvider).presets.single.name, 'Porch');
    await _close(tester);
  });

  for (final mornye in [false, true]) {
    testWidgets('headphones are matched, compared by source and removed '
        '(Mornye: $mornye)', (tester) async {
      final container = await _pump(
        tester,
        mornye: mornye,
        size: const Size(412, 2600),
      );
      await _openHeadphones(tester);
      expect(find.text('Connected now'), findsOneWidget);
      expect(find.text('Measured by oratory1990 and 1 more'), findsWidgets);
      expect(find.text('Data provided by AutoEq'), findsOneWidget);
      await _choose(tester, 'Acme HP-1');
      final correction = container.read(equalizerProvider).correction!;
      expect(correction.source, 'oratory1990');
      expect(_now(container).enabled, isTrue);
      expect(playbackEqualizer.value.correction, correction.filters);
      if (!mornye) {
        // First how they sound by themselves, then the correction.
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('As they sound now'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('As they sound now'), findsNothing);
        expect(find.text('Evened out for Acme HP-1'), findsOneWidget);
        await tester.pump(const Duration(seconds: 10));
      }
      await tester.pumpAndSettle();

      await _openHeadphones(tester);
      await _choose(tester, 'crinacle');
      await tester.pumpAndSettle();
      expect(container.read(equalizerProvider).correction!.source, 'crinacle');
      expect(playbackEqualizer.value.correction.first.gain, 2);

      // The search leaves only what fits.
      await tester.enterText(find.byType(EditableText), 'zeta');
      await tester.pumpAndSettle();
      expect(find.text('1 model'), findsOneWidget);
      expect(find.text('Zeta Buds'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'none such');
      await tester.pumpAndSettle();
      expect(find.textContaining('No measurement of'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), '');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(container.read(equalizerProvider).correction, isNull);
      expect(playbackEqualizer.value.correction, isEmpty);
      await _close(tester);
    });
  }

  testWidgets(
    'the headphones sheet fades its list in and leaves as it looked',
    (tester) async {
      final slow = Completer<void>();
      await _pump(tester, wait: slow.future);
      await tester.tap(find.text('AutoEq'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final loading = find.byType(AppLoadingIndicator);
      expect(loading, findsOneWidget);
      slow.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.text('Connected now'), findsOneWidget);
      expect(loading, findsOneWidget);
      await tester.pumpAndSettle();
      expect(loading, findsNothing);

      await _choose(tester, 'Acme HP-1');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Connected now'), findsOneWidget);
      expect(find.text('Remove'), findsNothing);
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();
      await _close(tester);
    },
  );

  testWidgets('a list that cannot be fetched says so and is asked again', (
    tester,
  ) async {
    await _pump(tester, offline: true);
    await _openHeadphones(tester);
    expect(find.textContaining('internet connection once'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('internet connection once'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('says why no headphones can be matched', (tester) async {
    await _pump(tester, output: const LyricsOutput('speaker', 'Example Phone'));
    await tester.tap(find.text('AutoEq'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Connect your headphones first'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    usbAudioStatus.value = const UsbAudioStatus(
      reason: 'active',
      driver: 'usb_direct',
    );
    await tester.pumpAndSettle();
    expect(find.text('Untouched'), findsOneWidget);
    expect(find.textContaining('to the DAC untouched'), findsOneWidget);
    // The shape only looks while nothing it does can be heard.
    await tester.dragFrom(_at(tester, 1000), const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 400));
    expect(playbackEqualizer.value.enabled, isFalse);
    await tester.pump(const Duration(seconds: 10));
    await _close(tester);
  });

  testWidgets('a computer changes bands with the keys and the wheel', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    final container = await _pump(tester, size: const Size(1280, 860));
    // Presets stand beside the shape.
    expect(
      tester.getTopLeft(find.text('Presets')).dx,
      greaterThan(tester.getTopRight(_shape).dx),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _at(tester, 1000, 14));
    await mouse.moveTo(_at(tester, 1000));
    await tester.pumpAndSettle();
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: _at(tester, 1000),
        scrollDelta: const Offset(0, -20),
      ),
    );
    await tester.pumpAndSettle();
    expect(_now(container).gains[5], .5);
    await mouse.down(_at(tester, 1000));
    await mouse.up();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(_now(container).gains[6], 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pumpAndSettle();
    expect(_now(container).gains[6], 0);
    await mouse.removePointer();
    await tester.pump(const Duration(seconds: 3));
    await _close(tester);
    debugDesktopPlatformOverride = null;
  });

  testWidgets('a phone shows the presets above the player and the tabs, and '
      'the words on the shape whole', (tester) async {
    for (final language in ['en', 'id', 'de']) {
      final l10n = lookupAppLocalizations(Locale(language));
      final container = await _pump(
        tester,
        size: const Size(412, 923),
        locale: Locale(language),
      );
      tester.view.padding = const FakeViewPadding(top: 52, bottom: 168);
      container
          .read(equalizerProvider.notifier)
          .update(
            const EqualizerSettings(
              enabled: true,
              gains: [0, 0, 13, 0, 0, 0, 0, 0, 0, 0],
            ),
          );
      await tester.pumpAndSettle();
      final preset = find.ancestor(
        of: find.text('Flat'),
        matching: find.byType(ExpressivePressable),
      );
      expect(
        tester.getBottomLeft(preset.first).dy,
        lessThanOrEqualTo(923 - 168),
      );
      for (final words in [
        l10n.equalizerCompare,
        l10n.equalizerInput(soundGainLabel(-13)),
      ]) {
        final text = tester.renderObject<RenderParagraph>(find.text(words));
        expect(text.didExceedMaxLines, isFalse, reason: words);
      }
      await _close(tester);
    }
  });

  for (final (name, size, desktop) in const [
    ('a small phone', Size(320, 640), false),
    ('a phone on its side', Size(840, 390), false),
    ('a tablet', Size(800, 1280), false),
    ('a wide tablet', Size(1280, 800), false),
    ('a computer', Size(1440, 900), true),
    ('a small window', Size(720, 520), true),
  ]) {
    testWidgets('every language fits $name', (tester) async {
      if (desktop) debugDesktopPlatformOverride = true;
      for (final (locale, text) in const [
        (Locale('en'), 1.6),
        (Locale('de'), 1.0),
        (Locale('ru'), 1.3),
        (Locale('vi'), 1.0),
        (Locale('ja'), 1.0),
      ]) {
        final container = await _pump(
          tester,
          size: size,
          output: desktop ? null : _headphones,
          locale: locale,
          text: text,
        );
        container
            .read(equalizerProvider.notifier)
            .update(
              const EqualizerSettings(
                enabled: true,
                parametric: true,
                compressor: true,
                filters: [
                  EqualizerFilter(gain: 4),
                  EqualizerFilter(frequency: 90, gain: -3),
                ],
              ),
            );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$locale');
        await tester.drag(
          find.byType(CustomScrollView).first,
          Offset(0, -size.height),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
        await _close(tester);
      }
      debugDesktopPlatformOverride = null;
    });
  }
}
