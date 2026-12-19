import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/ffmpeg_models.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

final _tracks = [
  for (var i = 1; i <= 3; i++)
    CueSplitTrackInfo(
      number: i,
      title: 'Track $i',
      artist: '',
      isrc: '',
      composer: '',
      startSec: (i - 1) * 100.0,
      endSec: i * 100.0,
    ),
];

void main() {
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<int> pumpSheet(
    WidgetTester tester, {
    required bool desktop,
    required bool mornye,
  }) async {
    debugDesktopPlatformOverride = desktop;
    var splits = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CueSplitSheet(
            album: 'Album',
            artist: 'Artist',
            tracks: _tracks,
            onSplit: () => splits++,
          ),
        ),
      ),
    );
    await tester.pump();
    return splits;
  }

  testWidgets('a Mornye computer lists plain rows over capsule buttons', (
    tester,
  ) async {
    await pumpSheet(tester, desktop: true, mornye: true);
    expect(find.byKey(const ValueKey('cue-split-desktop')), findsOneWidget);
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.byType(ExpressiveButton), findsNothing);
    final title = tester.widget<Text>(find.text('Track 1'));
    expect(title.style?.fontSize, 13);
    // The number sits in a quiet gray column, not in a filled disc.
    final number = tester.widget<Text>(find.text('1'));
    expect(number.style?.fontSize, 11);
    final buttons = find.byType(DesktopPushButton);
    expect(buttons, findsNWidgets(2));
    expect(tester.widget<DesktopPushButton>(buttons.last).accent, isTrue);
    expect(tester.getSize(buttons.last).height, 28);
    expect(
      tester.getTopRight(buttons.last).dx,
      greaterThan(tester.getTopRight(buttons.first).dx),
    );
  });

  testWidgets('a Material phone lists the tracks as one boxed run', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSheet(tester, desktop: false, mornye: false);
    // Plain gray numbers in place of tinted discs, each track a group row.
    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.text('1'), findsOneWidget);
    expect(find.byType(ConnectedGroupRow), findsNWidgets(3));
    expect(find.byType(ExpressiveButton), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(ExpressiveButton)).dy,
      greaterThan(tester.getBottomLeft(find.text('Track 3')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  for (final (desktop, mornye) in [(false, true), (true, false)]) {
    testWidgets('desktop: $desktop, mornye: $mornye keeps the full-width '
        'button and numbered discs', (tester) async {
      await pumpSheet(tester, desktop: desktop, mornye: mornye);
      expect(find.byKey(const ValueKey('cue-split-desktop')), findsNothing);
      expect(find.byType(CircleAvatar), findsNWidgets(3));
      expect(find.byType(ExpressiveButton), findsOneWidget);
      expect(find.byType(DesktopPushButton), findsNothing);
    });
  }
}
