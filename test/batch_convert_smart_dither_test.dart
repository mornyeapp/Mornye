import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';

void main() {
  for (final mornye in [false, true]) {
    testWidgets('Smart is the default and None remains selectable ($mornye)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      LosslessConversionProcessing? selected;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BatchConvertSheet(
                formats: const ['FLAC', 'MP3'],
                title: 'Convert tracks',
                confirmLabel: 'Convert now',
                sourceBitDepth: 24,
                sourceSampleRate: 96000,
                onConvert:
                    (format, bitrate, quality, processing, keepOriginal) {
                      selected = processing;
                    },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tapFinder(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> tap(String label) => tapFinder(find.text(label));

      // TPDF and TPDF HP are also manual dither choices, so look inside the
      // Smart Dither type choice. The M3E button group builds each label
      // twice, so take the first.
      Finder smartType(String label) => find
          .descendant(
            of: find.byKey(const ValueKey('smart-dither-type')),
            matching: find.text(label),
          )
          .first;

      const plainDescription =
          'Smart Dither adds plain TPDF, which spreads the added noise '
          'evenly across all frequencies.';
      const highPassDescription =
          'Smart Dither adds high-pass TPDF, which moves the added noise to '
          'high frequencies where it is harder to hear.';

      await tap('16-bit');
      expect(find.text('Smart'), findsOneWidget);
      expect(
        find.text('Automatically applies dither only when lowering bit depth.'),
        findsOneWidget,
      );
      expect(find.text('Smart Dither type'), findsOneWidget);
      expect(smartType('TPDF'), findsOneWidget);
      expect(smartType('TPDF HP'), findsOneWidget);
      expect(find.text(plainDescription), findsOneWidget);
      await tap('Convert now');
      expect(selected?.normalizedDither, 'auto');
      expect(selected?.highPass, isFalse);
      expect(
        selected
            ?.resolveDither(sourceBitDepth: 24, targetBitDepth: 16)
            .normalizedDither,
        'triangular',
      );
      await tap('None');
      expect(find.text('Smart Dither type'), findsNothing);
      await tap('Convert now');
      expect(selected?.normalizedDither, 'none');
      await tap('Smart');
      await tapFinder(smartType('TPDF HP'));
      expect(find.text(highPassDescription), findsOneWidget);
      await tap('Convert now');
      expect(selected?.normalizedDither, 'auto');
      expect(selected?.highPass, isTrue);
      expect(
        selected
            ?.resolveDither(sourceBitDepth: 24, targetBitDepth: 16)
            .normalizedDither,
        'triangular_hp',
      );
      await tapFinder(smartType('TPDF'));
      expect(find.text(plainDescription), findsOneWidget);
      await tap('Convert now');
      expect(selected?.highPass, isFalse);
      await tap('MP3');
      expect(find.text('Dithering'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material phone keeps Convert in reach and the note quiet', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = ThemeData();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BatchConvertSheet(
              formats: const ['FLAC', 'MP3'],
              title: 'Convert tracks',
              confirmLabel: 'Convert now',
              sourceBitDepth: 24,
              sourceSampleRate: 96000,
              onConvert: (_, _, _, _, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The lossless note is a plain line, not a tinted slab.
    final note = find.byKey(const ValueKey('convert-lossless-note'));
    expect(note, findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Lossless conversion, no quality loss'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).color ==
                  theme.colorScheme.primaryContainer,
        ),
      ),
      findsNothing,
    );

    // More options push the list, not Convert, past the bottom.
    await tester.tap(find.text('16-bit'));
    await tester.pumpAndSettle();
    expect(find.text('Dithering'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Convert now'),
        matching: find.byType(Scrollable),
      ),
      findsNothing,
    );
    final options = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(options.position.maxScrollExtent, greaterThan(0));
    expect(
      tester.getRect(find.text('Convert now')).top,
      greaterThan(tester.getRect(find.byType(Scrollable).first).bottom),
    );
    expect(tester.getRect(find.text('Convert now')).bottom, lessThan(844));
    expect(tester.takeException(), isNull);
  });
}
