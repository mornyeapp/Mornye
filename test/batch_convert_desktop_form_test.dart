import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool desktop,
  void Function(String format, String bitrate, bool keepOriginal)? onConvert,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.binding.setSurfaceSize(const Size(720, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: BatchConvertSheet(
            formats: const ['FLAC', 'MP3'],
            title: 'Convert tracks',
            confirmLabel: 'Convert now',
            sourceBitDepth: 24,
            sourceSampleRate: 96000,
            onConvert: (format, bitrate, _, _, keepOriginal) =>
                onConvert?.call(format, bitrate, keepOriginal),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a Mornye computer shows the options as a labeled form', (
    tester,
  ) async {
    String? converted;
    var kept = false;
    await _pump(
      tester,
      desktop: true,
      onConvert: (format, bitrate, keepOriginal) {
        converted = '$format $bitrate';
        kept = keepOriginal;
      },
    );

    expect(find.byType(MornyeFilterChip), findsNothing);
    // Format, bit depth and sample rate, each a pop-up beside its label.
    expect(find.byType(SettingsFormPopUp), findsNWidgets(3));
    final label = tester.widget<Text>(find.text('Target Format'));
    expect(label.style?.fontSize, 12);
    expect(label.textAlign, TextAlign.end);

    final format = tester.widget<SettingsFormPopUp>(
      find.byType(SettingsFormPopUp).first,
    );
    format.onChanged(format.labels.indexOf('MP3'));
    await tester.pumpAndSettle();
    // A lossy target asks only for its bitrate.
    expect(find.byType(SettingsFormPopUp), findsNWidgets(2));

    await tester.tap(find.byType(DesktopCheckRow));
    await tester.tap(
      find.ancestor(
        of: find.text('Convert now'),
        matching: find.byType(DesktopDefaultButton),
      ),
    );
    expect(converted, 'MP3 320k');
    expect(kept, isTrue);
  });

  testWidgets('a lowered sample rate offers the resampler slider', (
    tester,
  ) async {
    await _pump(tester, desktop: true);
    final rate = tester.widget<SettingsFormPopUp>(
      find.byType(SettingsFormPopUp).at(2),
    );
    rate.onChanged(1);
    await tester.pumpAndSettle();

    expect(
      tester.widget(find.byKey(const ValueKey('resampler-quality'))),
      isA<SettingsFormSlider>(),
    );
  });

  testWidgets('a Mornye phone keeps its chips and wide button', (tester) async {
    await _pump(tester, desktop: false);

    expect(find.byType(MornyeFilterChip), findsWidgets);
    expect(find.byType(SettingsFormPopUp), findsNothing);
    expect(find.byType(DesktopDefaultButton), findsNothing);
  });
}
