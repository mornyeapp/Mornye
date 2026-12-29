import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/audio_analysis_jobs.dart';
import 'package:mornye/services/hires_check_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/hires_batch_check_sheet.dart';
import 'package:mornye/widgets/hires_report_content.dart';
import 'package:mornye/widgets/hires_report_view.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart' show ConnectedGroupRow;

UnifiedLibraryItem _song(
  String name, {
  String extension = 'flac',
  String? format,
}) => UnifiedLibraryItem(
  id: name,
  trackName: name,
  artistName: 'Example Artist',
  albumName: 'Example Album',
  filePath: '/music/$name.$extension',
  addedAt: DateTime(2026),
  source: LibraryItemSource.local,
  localItem: format == null
      ? null
      : LocalLibraryItem(
          id: name,
          trackName: name,
          artistName: 'Example Artist',
          albumName: 'Example Album',
          filePath: '/music/$name.$extension',
          scannedAt: DateTime(2026),
          format: format,
        ),
);

HiResCheckResult _result({
  String grade = 'clean',
  int bitDepth = 16,
  int sampleRate = 44100,
  Map<String, dynamic> lossy = const {'status': 'not_found', 'score': 3.4},
  bool spectrum = false,
}) => HiResCheckResult.fromJson({
  'supported': true,
  'verdict': 'standard_definition',
  'declared_sample_rate': sampleRate,
  'declared_bit_depth': bitDepth,
  'effective_bit_depth': bitDepth,
  'cutoff_frequency_hz': 21000.0,
  'total_duration_s': 185.2,
  'report': {
    'grade': grade,
    'integrity': {'status': 'verified', 'computed_md5': 'abc123'},
    'bit_depth': {'status': 'full', 'resolution_bits': bitDepth.toDouble()},
    'bandwidth': {'lowpass_class': 'none'},
    'lossy': lossy,
    if (spectrum)
      'spectrum': {
        'step_hz': sampleRate / 320,
        'db': [for (var i = 0; i < 160; i++) -i * 0.6],
      },
  },
});

Finder _dot(Color color) => find.byWidgetPredicate(
  (widget) =>
      widget is Container &&
      widget.decoration == BoxDecoration(color: color, shape: BoxShape.circle),
);

void main() {
  test('only FLAC, ALAC and WAV songs are offered to the check', () {
    final songs = [
      _song('one'),
      _song('two', extension: 'mp3'),
      _song('three', extension: 'wav'),
      _song('four', extension: 'm4a', format: 'alac'),
      _song('five', extension: 'm4a', format: 'aac'),
      _song('six', extension: 'm4a'),
    ];

    expect(
      [for (final song in hiResCheckableItems(songs)) song.trackName],
      ['one', 'three', 'four'],
    );
  });

  testWidgets('songs are read one by one and summed up at the end', (
    tester,
  ) async {
    final pending = <String, Completer<HiResCheckResult>>{};
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HiResBatchCheck(
            songs: [_song('First'), _song('Second'), _song('Third')],
            skipped: 1,
            check: (path) =>
                (pending[path] = Completer<HiResCheckResult>()).future,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Reading song 1 of 3'), findsOneWidget);
    expect(find.text('Reading the whole file'), findsOneWidget);
    expect(find.text('Waiting'), findsNWidgets(2));
    expect(pending.keys, ['/music/First.flac']);
    // A phone boxes the songs as one connected run.
    expect(find.byType(ConnectedGroupRow), findsNWidgets(3));

    pending['/music/First.flac']!.complete(_result());
    await tester.pump();
    await tester.pump();
    expect(find.text('Reading song 2 of 3'), findsOneWidget);
    expect(find.text('No problems found'), findsOneWidget);

    pending['/music/Second.flac']!.complete(
      _result(
        grade: 'lossy',
        bitDepth: 24,
        sampleRate: 96000,
        lossy: const {
          'status': 'found',
          'family': 'mp3',
          'frame_samples': 576,
          'score': 30.0,
        },
      ),
    );
    await tester.pump();
    await tester.pump();
    pending['/music/Third.flac']!.completeError(StateError('cannot open'));
    await tester.pump();
    await tester.pump();

    expect(find.text('1 of 2 songs needs a look.'), findsOneWidget);
    expect(find.text('1 song could not be read.'), findsOneWidget);
    expect(find.textContaining('1 song in another format'), findsOneWidget);
    expect(
      find.textContaining('16-bit/44.1 kHz (1), 24-bit/96 kHz (1)'),
      findsOneWidget,
    );
    expect(find.text('Made from a lossy file'), findsOneWidget);
    expect(find.textContaining('cannot open'), findsOneWidget);
    expect(find.text('Share report'), findsOneWidget);

    // A finished song opens its full report in place.
    expect(find.textContaining('frame pattern of MP3:'), findsNothing);
    await tester.tap(find.text('Second'));
    await tester.pump();
    expect(find.textContaining('frame pattern of MP3:'), findsOneWidget);
    // The report opens inside its song's box.
    expect(
      find.ancestor(
        of: find.textContaining('frame pattern of MP3:'),
        matching: find.byType(ConnectedGroupRow),
      ),
      findsOneWidget,
    );
  });

  testWidgets('two or more songs share a chart, a color per song', (
    tester,
  ) async {
    final pending = <String, Completer<HiResCheckResult>>{};
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HiResBatchCheck(
            songs: [_song('First'), _song('Broken'), _song('Third')],
            check: (path) =>
                (pending[path] = Completer<HiResCheckResult>()).future,
          ),
        ),
      ),
    );
    await tester.pump();
    Future<void> finish(String name, {Object? error, int rate = 44100}) async {
      final song = pending['/music/$name.flac']!;
      error == null
          ? song.complete(_result(spectrum: true, sampleRate: rate))
          : song.completeError(error);
      await tester.pump();
      await tester.pump();
    }

    const blue = Color(0xFF2A78D6);
    const orange = Color(0xFFEB6834);

    // One song has nothing to be compared with.
    await finish('First');
    expect(find.byType(HiResSpectrumOverlay), findsNothing);
    expect(_dot(blue), findsNothing);

    await finish('Broken', error: StateError('cannot open'));
    expect(find.byType(HiResSpectrumOverlay), findsNothing);

    await finish('Third', rate: 96000);
    final chart = tester.widget<HiResSpectrumOverlay>(
      find.byType(HiResSpectrumOverlay),
    );
    // The song that could not be read takes no color from the next one.
    expect([for (final line in chart.lines) line.color], [blue, orange]);
    expect(chart.lines.last.stepHz, 300);
    expect(tester.takeException(), isNull);

    // Each row carries its song's color, and so does its own report.
    Finder row(String name) =>
        find.ancestor(of: find.text(name), matching: find.byType(Row));
    expect(find.descendant(of: row('First'), matching: _dot(blue)), findsOne);
    expect(find.descendant(of: row('Third'), matching: _dot(orange)), findsOne);
    expect(_dot(blue), findsOne);
    expect(_dot(orange), findsOne);
    await tester.tap(find.text('Third'));
    await tester.pump();
    expect(
      tester
          .widget<HiResReportView>(find.byType(HiResReportView))
          .spectrumColor,
      orange,
    );
  });

  testWidgets('a cancelled check ends with what it read', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HiResBatchCheck(
            songs: [_song('First'), _song('Second'), _song('Third')],
            check: (path) async => path.contains('First')
                ? _result()
                : throw const AudioAnalysisCancelled(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The summary's line, then one for each song left.
    expect(find.text('Stopped'), findsNWidgets(3));
    expect(find.text('No problems found'), findsOneWidget);
    expect(find.text('Reading the whole file'), findsNothing);
    expect(find.textContaining('could not be read'), findsNothing);
    expect(find.text('Share report'), findsOneWidget);
  });

  testWidgets('a platform failure reads as plain words', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HiResBatchCheck(
            songs: [_song('Broken')],
            check: (path) async => throw PlatformException(
              code: 'read_failed',
              message: 'File not found',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hi-Res check failed: File not found'), findsOneWidget);
    expect(find.textContaining('PlatformException'), findsNothing);
  });

  testWidgets('songs past the eighth share one color', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final colors = {
      for (var slot = 0; slot < HiResSongColors.count; slot++)
        HiResSongColors.of(context, slot),
    };
    expect(colors.length, HiResSongColors.count);
    final shared = Theme.of(context).colorScheme.outline;
    expect(colors, isNot(contains(shared)));
    expect(HiResSongColors.of(context, 8), shared);
    expect(HiResSongColors.of(context, 20), shared);
  });

  testWidgets('the shared text carries every section of the report', (
    tester,
  ) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            l10n = context.l10n;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final result = _result();

    final text = HiResReportContent.of(
      l10n,
      result,
      result.report!,
    ).text(name: 'Example Artist - First');

    expect(text, startsWith('Example Artist - First\nNo problems found\n'));
    expect(text, contains('\n\nIntegrity\nThe audio matches the checksum'));
    expect(text, contains('Checksum (MD5): abc123'));
    expect(text, contains('\n\nBit depth\nAll 16 bits carry audio.'));
    expect(text, contains('Pattern strength: 3.4 (found from 12)'));
    expect(text, endsWith('No analysis can certify the original master.'));
  });

  testWidgets('a Material computer boxes the songs and unfolds a report', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HiResBatchCheck(
            songs: [_song('First'), _song('Second')],
            check: (_) async => _result(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(ConnectedGroupRow), findsNWidgets(2));

    final box = find.ancestor(
      of: find.text('Second'),
      matching: find.byType(AnimatedSize),
    );
    final chevron = find.descendant(
      of: find.ancestor(
        of: find.text('Second'),
        matching: find.byType(ConnectedGroupRow),
      ),
      matching: find.byType(AnimatedRotation),
    );
    final closed = tester.getSize(box).height;
    await tester.tap(find.text('Second'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.widget<AnimatedRotation>(chevron).turns, 0.5);
    final opening = tester.getSize(box).height;
    await tester.pumpAndSettle();
    final open = tester.getSize(box).height;
    // The report unfolds rather than appearing whole.
    expect(opening, greaterThan(closed));
    expect(opening, lessThan(open));
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [true, false]) {
    testWidgets(
      desktop
          ? 'a Mornye computer lists the songs as plain rows'
          : 'a Mornye phone keeps its sheet rows',
      (tester) async {
        debugDesktopPlatformOverride = desktop;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: MornyeTheme.build(Brightness.light),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: HiResBatchCheck(
                songs: [_song('First'), _song('Second')],
                check: (_) async => _result(spectrum: true),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(find.byType(DesktopPlainRow), findsNWidgets(desktop ? 2 : 0));
        expect(find.byType(AppSheetOption), findsNWidgets(desktop ? 0 : 2));
        // Mornye's rows take their glyph bare, so it can become a symbol.
        expect(find.byType(GlyphSwap), findsNothing);
        expect(find.byType(ConnectedGroupRow), findsNothing);
        expect(
          find.ancestor(
            of: find.text('Share report'),
            matching: find.byType(SettingsFormPushButton),
          ),
          desktop ? findsOneWidget : findsNothing,
        );
        if (desktop) {
          // The outcome sits under the title in the list's 11pt.
          final status = tester.widget<Text>(
            find.text('No problems found').first,
          );
          expect(status.style?.fontSize, 11);
        }
      },
    );
  }
}
