import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _albums = [
  for (var i = 0; i < 4; i++)
    ArtistAlbum(
      id: 'album-$i',
      name: 'Album $i',
      releaseDate: '2020',
      totalTracks: 1,
      albumType: 'album',
      artists: 'Example Artist',
    ),
];

Future<void> _pumpArtist(
  WidgetTester tester, {
  required bool mornye,
  Size size = const Size(390, 844),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ArtistScreen(
          artistId: 'example-artist',
          artistName: 'Example Artist',
          albums: _albums,
          topTracks: const [
            Track(
              id: 'example-track',
              name: 'Example Track',
              artistName: 'Example Artist',
              albumName: 'Example Album',
              duration: 180,
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _card(int index) => find.byKey(ValueKey('album-$index'));

Finder _press(int index) => find.descendant(
  of: _card(index),
  matching: find.byType(ExpressivePressable),
);

/// The scale the press paints on [index]'s cover.
double _drawnScale(WidgetTester tester, int index) {
  final cover = find.descendant(
    of: _press(index),
    matching: find.byType(ClipPath),
  );
  final box = tester.renderObject<RenderBox>(cover.first);
  final left = box.localToGlobal(Offset.zero).dx;
  final right = box.localToGlobal(box.size.topRight(Offset.zero)).dx;
  return (right - left) / box.size.width;
}

void main() {
  // The press gives at every Material size, a tablet's too.
  for (final (label, size) in [
    ('phone', const Size(390, 844)),
    ('tablet', const Size(1000, 1300)),
  ]) {
    testWidgets('a Material $label artist album gives under a press', (
      tester,
    ) async {
      await _pumpArtist(tester, mornye: false, size: size);
      await tester.scrollUntilVisible(
        _card(1),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(_press(1), findsOneWidget);
      final rest = _drawnScale(tester, 1);
      final gesture = await tester.startGesture(tester.getCenter(_card(1)));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(_drawnScale(tester, 1), lessThan(rest - 0.01));
      // Let go without opening the album: it springs back and rests.
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(_drawnScale(tester, 1), moreOrLessEquals(rest));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the menu of a held Material phone album starts a selection', (
    tester,
  ) async {
    await _pumpArtist(tester, mornye: false);
    await tester.scrollUntilVisible(
      _card(1),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.longPress(_card(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select Albums...').hitTestable());
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SelectionBottomBar>(find.byType(SelectionBottomBar))
          .selectedCount,
      1,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('a Mornye phone artist album keeps its plain tap', (
    tester,
  ) async {
    await _pumpArtist(tester, mornye: true);
    await tester.scrollUntilVisible(
      _card(1),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(_press(1), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
