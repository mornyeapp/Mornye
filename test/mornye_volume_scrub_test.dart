import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/mornye_player_slider.dart';
import 'package:mornye/widgets/player_volume_control.dart';

void main() {
  late List<double> writes;
  late StreamController<double> volumes;
  var closes = 0;

  /// The bar at 0.3 in a player that is dragged down to close, over a volume
  /// with 15 steps as phones have.
  Future<Rect> pumpVolume(WidgetTester tester, {bool desktop = false}) async {
    debugDesktopPlatformOverride = desktop;
    addTearDown(() => debugDesktopPlatformOverride = null);
    writes = [];
    closes = 0;
    volumes = StreamController<double>.broadcast();
    addTearDown(volumes.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            const AppSettings(confirmLoudVolume: false),
          ),
          systemVolumeProvider.overrideWith((ref) => volumes.stream),
          systemVolumeWriterProvider.overrideWith(
            (ref) => (value) async {
              writes.add(value);
              volumes.add((value * 15).round() / 15);
            },
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (_) => closes++,
              child: const Center(child: PlayerVolumeControl()),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    volumes.add(0.3);
    await tester.pumpAndSettle();
    final slider = tester.getRect(find.byType(MornyePlayerSlider));
    return Rect.fromLTRB(
      slider.left + 8,
      slider.top,
      slider.right - 8,
      slider.bottom,
    );
  }

  Offset along(Rect track, double share) =>
      Offset(track.left + track.width * share, track.center.dy);

  double value(WidgetTester tester) =>
      tester.widget<Slider>(find.byType(Slider)).value;

  testWidgets('a drag far from the value changes it from where it is', (
    tester,
  ) async {
    final track = await pumpVolume(tester);
    final finger = await tester.startGesture(along(track, 0.9));
    await tester.pump(const Duration(milliseconds: 150));
    expect(value(tester), 0.3);
    for (var i = 0; i < 5; i++) {
      await finger.moveBy(Offset(track.width * 0.04, 0));
      await tester.pump();
    }
    expect(value(tester), closeTo(0.5, 0.05));
    for (var i = 0; i < 5; i++) {
      await finger.moveBy(Offset(-track.width * 0.06, 0));
      await tester.pump();
    }
    // The bar follows the finger between the phone's steps.
    expect(value(tester), closeTo(0.2, 0.05));
    expect(writes.last, value(tester));
    expect(writes, everyElement(lessThan(0.55)));
    final last = writes.last;
    await finger.up();
    await tester.pumpAndSettle();
    expect(value(tester), (last * 15).round() / 15);
  });

  testWidgets('a quick tap jumps to the finger', (tester) async {
    final track = await pumpVolume(tester);
    await tester.tapAt(along(track, 0.6));
    await tester.pumpAndSettle();
    expect(writes.last, closeTo(0.6, 0.001));
    expect(writes, everyElement(closeTo(0.6, 0.001)));
    expect(value(tester), closeTo(0.6, 0.001));
  });

  testWidgets('a finger that rests changes nothing and blocks no button', (
    tester,
  ) async {
    final track = await pumpVolume(tester);
    final finger = await tester.startGesture(along(track, 0.9));
    await tester.pump(const Duration(milliseconds: 600));
    volumes.add(0.4);
    await tester.pump();
    await tester.pump();
    expect(value(tester), 0.4);
    await finger.up(timeStamp: const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    volumes.add(0.2);
    await tester.pumpAndSettle();
    expect(value(tester), 0.2);
  });

  testWidgets('closing the player from the bar keeps the volume', (
    tester,
  ) async {
    final track = await pumpVolume(tester);
    final finger = await tester.startGesture(along(track, 0.9));
    await tester.pump(const Duration(milliseconds: 150));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 25));
      await tester.pump();
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(closes, 1);
    expect(writes, isEmpty);
    expect(value(tester), 0.3);
  });

  testWidgets('on a computer the bar still goes to the pointer', (
    tester,
  ) async {
    final track = await pumpVolume(tester, desktop: true);
    final mouse = await tester.startGesture(
      along(track, 0.7),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(writes.last, closeTo(0.7, 0.001));
    await mouse.up();
    await tester.pumpAndSettle();
  });
}
