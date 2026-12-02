import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/streaming/stream_playlist.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/radio/radio_add_station_sheet.dart';
import 'package:mornye/widgets/radio/radio_services.dart';

Future<void> _pump(WidgetTester tester, {required bool desktop}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.binding.setSurfaceSize(const Size(720, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        radioStreamProbeProvider.overrideWithValue(
          (url) async => PlaylistStreamProbe(
            url: url,
            format: StreamPlaylistFormat.m3u,
            candidates: [
              StreamCandidate(
                Uri.parse('https://a.example.com/high'),
                title: 'High',
              ),
              StreamCandidate(
                Uri.parse('https://a.example.com/low'),
                title: 'Low',
              ),
            ],
          ),
        ),
      ],
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: RadioAddStationForm()),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a Mornye computer shows a labeled form with push buttons', (
    tester,
  ) async {
    await _pump(tester, desktop: true);

    expect(find.byKey(const ValueKey('radio-add-station-desktop')), findsOne);
    expect(find.byType(ExpressiveButton), findsNothing);
    final label = tester.widget<Text>(find.text('Station link'));
    expect(label.style?.fontSize, 12);
    expect(label.textAlign, TextAlign.end);
    expect(find.text('Cancel'), findsOne);
    final check = find.ancestor(
      of: find.text('Check link'),
      matching: find.byType(DesktopPushButton),
    );
    expect(tester.widget<DesktopPushButton>(check).accent, isTrue);
    // No link yet, so nothing to check.
    expect(tester.widget<DesktopPushButton>(check).onPressed, isNull);

    await tester.enterText(
      find.byType(EditableText).first,
      'https://example.com/list.m3u',
    );
    await tester.pump();
    await tester.tap(check);
    await tester.pumpAndSettle();

    // The playlist's entries are checkmark rows; the first is chosen.
    expect(find.byType(DesktopSheetChoiceRow), findsNWidgets(2));
    expect(
      tester
          .widget<DesktopSheetChoiceRow>(
            find.byType(DesktopSheetChoiceRow).first,
          )
          .selected,
      isTrue,
    );
    expect(tester.getSize(find.byType(DesktopSheetChoiceRow).first).height, 30);
    final add = find.ancestor(
      of: find.text('Add station'),
      matching: find.byType(DesktopPushButton),
    );
    expect(tester.widget<DesktopPushButton>(add).accent, isTrue);
  });

  testWidgets('a phone keeps the full-width buttons', (tester) async {
    await _pump(tester, desktop: false);

    expect(
      find.byKey(const ValueKey('radio-add-station-desktop')),
      findsNothing,
    );
    expect(find.byType(DesktopPushButton), findsNothing);
    expect(find.byType(ExpressiveButton), findsOne);
  });
}
