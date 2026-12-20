import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/download_fallback_extensions_page.dart';
import 'package:mornye/screens/settings/download_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_download.dart';

import 'support/page_back.dart';

const _phone = Size(390, 844);

Extension _provider(String id, String name, {bool qualities = false}) =>
    Extension(
      id: id,
      name: id,
      displayName: name,
      version: '1.0.0',
      description: 'Generic provider',
      enabled: true,
      status: 'loaded',
      hasDownloadProvider: true,
      qualityOptions: qualities
          ? const [
              QualityOption(id: 'LOSSLESS', label: 'Lossless'),
              QualityOption(id: 'HI_RES', label: 'Hi-Res'),
            ]
          : const [],
    );

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    isInitialized: true,
    extensions: [
      _provider('example.one', 'Example One', qualities: true),
      _provider('example.two', 'Example Two'),
      _provider('example.three', 'Example Three'),
    ],
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
  AppSettings settings = const AppSettings(defaultService: 'example.one'),
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(settings),
        extensionProvider.overrideWith(_Extensions.new),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byWidget(page)));
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

T _preview<T extends Widget>(WidgetTester tester) =>
    tester.widget<T>(find.byType(T));

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  final catalog = SettingsSearchCatalog(l10n);

  // The native worker row needs a real Android device, which a host is not.
  for (final entry in catalog.download.where(
    (entry) => entry.title != l10n.downloadNativeWorker,
  )) {
    final label = entry.targetLabel;
    testWidgets('a search for "$label" lands on it on a phone', (tester) async {
      await _pump(
        tester,
        SettingsSearchHighlightScope(
          targetLabel: label,
          child: const DownloadSettingsPage(),
        ),
      );
      // A moved row opens its own part, titled as such; the rest stay on
      // the landing.
      final title = switch (downloadSectionFor(l10n, label)) {
        null => l10n.settingsDownload,
        DownloadSettingsSection.converting => l10n.downloadPartConverting,
        DownloadSettingsSection.network => l10n.downloadPartNetworkFailures,
      };
      expect(find.text(title), findsWidgets);
      final found = find.text(label);
      expect(found, findsWidgets);
      final rect = tester.getRect(found.first);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(_phone.height));
    });
  }

  testWidgets('a search for a former Advanced row opens it on a tablet', (
    tester,
  ) async {
    await _pump(
      tester,
      SettingsSearchHighlightScope(
        targetLabel: l10n.downloadAllowLocalNetwork,
        child: const DownloadSettingsPage(),
      ),
      size: const Size(1200, 1600),
    );
    expect(find.text(l10n.downloadPartNetworkFailures), findsWidgets);
    expect(find.text(l10n.settingsTroubleshooting), findsOneWidget);
    final rect = tester.getRect(find.text(l10n.downloadAllowLocalNetwork));
    expect(rect.bottom, lessThanOrEqualTo(1600));
  });

  testWidgets('every part of the landing opens its page and comes back', (
    tester,
  ) async {
    await _pump(tester, const DownloadSettingsPage());
    await _scrollTo(
      tester,
      find.widgetWithText(
        SettingsCategoryRow,
        l10n.downloadPartNetworkFailures,
      ),
    );
    expect(find.byType(SettingsCategoryRow), findsNWidgets(2));
    for (final (title, section) in [
      (l10n.downloadPartConverting, DownloadSettingsSection.converting),
      (l10n.downloadPartNetworkFailures, DownloadSettingsSection.network),
    ]) {
      final row = find.widgetWithText(SettingsCategoryRow, title);
      final page = find.byWidgetPredicate(
        (widget) => widget is DownloadSettingsPage && widget.section == section,
        skipOffstage: false,
      );
      await _scrollTo(tester, row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget, reason: title);
      await pageBack(tester);
      await tester.pumpAndSettle();
      expect(page, findsNothing, reason: title);
      expect(row, findsOneWidget, reason: title);
    }
  });

  testWidgets('the search choices sit on the landing as their own group', (
    tester,
  ) async {
    await _pump(tester, const DownloadSettingsPage());
    final header = find.text(l10n.sectionSearchSource);
    await _scrollTo(tester, header);
    for (final title in [
      l10n.optionsPrimaryProvider,
      l10n.optionsDefaultSearchTab,
    ]) {
      await _scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
      // Below their label and above the part rows.
      expect(
        tester.getTopLeft(find.text(title)).dy,
        greaterThan(tester.getTopLeft(header).dy),
      );
    }
    final parts = find.widgetWithText(
      SettingsCategoryRow,
      l10n.downloadPartConverting,
    );
    await _scrollTo(tester, parts);
    expect(
      tester.getTopLeft(parts).dy,
      greaterThan(
        tester.getTopLeft(find.text(l10n.optionsDefaultSearchTab)).dy,
      ),
    );
  });

  testWidgets('quality rows show while Ask is off', (tester) async {
    final container = await _pump(tester, const DownloadSettingsPage());
    // The checked row is the picture of the choice, so nothing is drawn.
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.text(l10n.qualityFlacLossless), findsNothing);

    await tester.tap(find.text(l10n.downloadAskBeforeDownload));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).askQualityBeforeDownload, isFalse);
    expect(find.text(l10n.qualityFlacLossless), findsOneWidget);

    final hiRes = find.text(l10n.qualityHiResFlac);
    await _scrollTo(tester, hiRes);
    await tester.tap(hiRes);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).audioQuality, 'HI_RES');
  });

  testWidgets('Converting reveals the rows of the chosen format', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const DownloadSettingsPage(section: DownloadSettingsSection.converting),
    );
    expect(_preview<AutoConvertPreview>(tester).on, isFalse);
    expect(find.text(l10n.downloadAutoConvertFormat), findsNothing);

    await tester.tap(find.text(l10n.downloadAutoConvert));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).autoConvertDownloads, isTrue);
    expect(_preview<AutoConvertPreview>(tester).on, isTrue);
    expect(_preview<AutoConvertPreview>(tester).target.format, 'MP3');
    expect(find.text(l10n.downloadAutoConvertFormat), findsOneWidget);
    expect(find.text(l10n.downloadAutoConvertBitrate), findsOneWidget);
    expect(find.text(l10n.downloadAutoConvertMaxBitDepth), findsNothing);

    container.read(settingsProvider.notifier).setAutoConvertFormat('flac');
    await tester.pumpAndSettle();
    expect(find.text(l10n.downloadAutoConvertBitrate), findsNothing);
    for (final title in [
      l10n.downloadAutoConvertMaxBitDepth,
      l10n.downloadAutoConvertMaxSampleRate,
      l10n.downloadAutoConvertSmartDither,
      l10n.trackConvertDitherSmartType,
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(
      _preview<AutoConvertPreview>(tester).target.detail,
      endsWith(l10n.trackConvertDitherTriangular),
    );

    // The dither type matters only while Smart Dither is on.
    container.read(settingsProvider.notifier).setAutoConvertSmartDither(false);
    await tester.pumpAndSettle();
    expect(find.text(l10n.trackConvertDitherSmartType), findsNothing);

    await _scrollTo(tester, find.text(l10n.downloadRedownloadFakeHiRes));
    await tester.tap(find.text(l10n.downloadRedownloadFakeHiRes));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).redownloadFakeHiRes, isTrue);
    expect(_preview<FakeHiResPreview>(tester).on, isTrue);
  });

  testWidgets('Network ends with the rare fixes under Troubleshooting', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadSettingsPage(section: DownloadSettingsSection.network),
      settings: const AppSettings(
        defaultService: 'example.one',
        downloadNetworkMode: 'wifi_only',
        concurrentDownloads: 3,
      ),
    );
    expect(_preview<DownloadNetworkPreview>(tester).wifiOnly, isTrue);
    expect(_preview<ConcurrentDownloadsPreview>(tester).count, 3);
    // The host is not Android, so the native worker stays out.
    expect(find.text(l10n.downloadNativeWorker), findsNothing);
    final header = find.text(l10n.settingsTroubleshooting);
    await _scrollTo(tester, header);
    // Last on the page, after both other labelled groups.
    expect(
      tester.getTopLeft(header).dy,
      greaterThan(
        tester.getTopLeft(find.text(l10n.settingsAutoExportFailed)).dy,
      ),
    );
    for (final (title, hint) in [
      (
        l10n.downloadNetworkCompatibilityMode,
        l10n.downloadNetworkCompatibilityModeHint,
      ),
      (l10n.downloadAllowLocalNetwork, l10n.downloadAllowLocalNetworkHint),
      (l10n.downloadSongLinkRegion, 'US - ${l10n.regionCountryUS}'),
    ]) {
      await _scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
      expect(find.text(hint), findsOneWidget, reason: hint);
      expect(
        tester.getTopLeft(find.text(title)).dy,
        greaterThan(tester.getTopLeft(header).dy),
        reason: title,
      );
    }
  });

  testWidgets('every option shows without opening anything but a part', (
    tester,
  ) async {
    await _pump(tester, const DownloadSettingsPage());
    Future<void> expectAll(List<String> titles) async {
      for (final title in titles) {
        await _scrollTo(tester, find.text(title));
        expect(find.text(title), findsOneWidget, reason: title);
      }
    }

    await expectAll([
      l10n.downloadAskBeforeDownload,
      l10n.optionsPrimaryProvider,
      l10n.optionsDefaultSearchTab,
    ]);
    for (final (part, titles) in [
      (
        l10n.downloadPartConverting,
        [l10n.downloadAutoConvert, l10n.downloadRedownloadFakeHiRes],
      ),
      (
        l10n.downloadPartNetworkFailures,
        [
          l10n.settingsDownloadNetwork,
          l10n.settingsConcurrentDownloads,
          l10n.optionsAutoFallback,
          l10n.downloadFallbackExtensions,
          l10n.settingsAutoExportFailed,
          l10n.downloadNetworkCompatibilityMode,
          l10n.downloadAllowLocalNetwork,
          l10n.downloadSongLinkRegion,
        ],
      ),
    ]) {
      final row = find.widgetWithText(SettingsCategoryRow, part);
      await _scrollTo(tester, row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      await expectAll(titles);
      await pageBack(tester);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Fallback shows the order and hides the list while off', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const DownloadSettingsPage(section: DownloadSettingsSection.network),
      settings: const AppSettings(
        defaultService: 'example.two',
        downloadFallbackExtensionIds: ['example.three'],
      ),
    );
    final preview = _preview<FallbackOrderPreview>(tester);
    expect(preview.names, ['Example Two', 'Example Three']);
    expect(preview.on, isTrue);
    await _scrollTo(tester, find.text(l10n.downloadFallbackExtensions));
    expect(find.text(l10n.downloadFallbackExtensions), findsOneWidget);

    await _scrollTo(tester, find.text(l10n.optionsAutoFallback));
    await tester.tap(find.text(l10n.optionsAutoFallback));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).autoFallback, isFalse);
    expect(_preview<FallbackOrderPreview>(tester).on, isFalse);
    expect(find.text(l10n.downloadFallbackExtensions), findsNothing);
    expect(find.text(l10n.settingsAutoExportFailed), findsOneWidget);
  });

  testWidgets('a single service has no fallback order to draw', (tester) async {
    await _pump(
      tester,
      const DownloadSettingsPage(section: DownloadSettingsSection.network),
      settings: const AppSettings(
        defaultService: 'example.two',
        downloadFallbackExtensionIds: [],
      ),
    );
    expect(find.byType(FallbackOrderPreview), findsNothing);
    await _scrollTo(tester, find.text(l10n.optionsAutoFallback));
    expect(find.text(l10n.optionsAutoFallback), findsOneWidget);
  });

  testWidgets('the fallback list opens straight on its switches', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadFallbackExtensionsPage(),
      settings: const AppSettings(defaultService: 'example.two'),
    );
    // Each switch shows its own change, so the page draws nothing above them.
    expect(
      find.text(l10n.providerPriorityFallbackExtensionsDescription),
      findsNothing,
    );
    expect(find.byType(SettingsPreviewRow), findsNothing);
    expect(find.text(l10n.dialogSave), findsNothing);
    await tester.tap(find.text('Example Three'));
    await tester.pumpAndSettle();
    expect(find.text(l10n.dialogSave), findsOneWidget);
  });

  for (final tv in [false, true]) {
    testWidgets('${tv ? 'a TV' : 'a Mornye phone'} keeps the single '
        'Download page', (tester) async {
      debugAndroidTvOverride = tv ? true : null;
      addTearDown(() => debugAndroidTvOverride = null);
      await _pump(
        tester,
        const DownloadSettingsPage(),
        mornye: !tv,
        size: tv ? const Size(960, 540) : _phone,
      );
      expect(find.byType(SettingsCategoryRow), findsNothing);
      expect(find.byType(SettingsPreviewRow), findsNothing);
      for (final title in [
        l10n.downloadAutoConvert,
        l10n.settingsConcurrentDownloads,
        l10n.optionsAutoFallback,
        l10n.downloadSongLinkRegion,
      ]) {
        await _scrollTo(tester, find.text(title));
        expect(find.text(title), findsOneWidget, reason: title);
      }
    });
  }

  testWidgets('a tablet opens the parts as a phone does', (tester) async {
    await _pump(
      tester,
      const DownloadSettingsPage(),
      size: const Size(1200, 1600),
    );
    expect(find.byType(SettingsCategoryRow), findsNWidgets(2));
    await tester.tap(
      find.widgetWithText(
        SettingsCategoryRow,
        l10n.downloadPartNetworkFailures,
      ),
    );
    await tester.pumpAndSettle();
    final header = find.text(l10n.settingsTroubleshooting);
    await _scrollTo(tester, header);
    expect(header, findsOneWidget);
    // Each drawing heads its own rows in their group, centred at its cap.
    for (final (drawing, row) in [
      (DownloadNetworkPreview, l10n.settingsDownloadNetwork),
      (ConcurrentDownloadsPreview, l10n.settingsConcurrentDownloads),
      (FallbackOrderPreview, l10n.optionsAutoFallback),
    ]) {
      final figure = find.byType(drawing);
      await _scrollTo(tester, figure);
      final group = find
          .ancestor(of: figure, matching: find.byType(SettingsGroup))
          .first;
      expect(
        find.descendant(of: group, matching: find.text(row)),
        findsOneWidget,
        reason: '$drawing',
      );
      final rect = tester.getRect(figure);
      expect(rect.width, settingsDrawingMaxWidth, reason: '$drawing');
      expect(
        rect.center.dx,
        moreOrLessEquals(tester.getRect(group).center.dx, epsilon: 1),
        reason: '$drawing',
      );
      await _scrollTo(tester, find.text(row));
      expect(
        tester.getRect(figure).bottom,
        lessThan(tester.getTopLeft(find.text(row)).dy),
        reason: '$drawing',
      );
    }
    // Network and Concurrent downloads share one group, as on a phone.
    expect(
      find.ancestor(
        of: find.byType(ConcurrentDownloadsPreview),
        matching: find.ancestor(
          of: find.byType(DownloadNetworkPreview),
          matching: find.byType(SettingsGroup),
        ),
      ),
      findsWidgets,
    );
  });

  for (final mornye in [false, true]) {
    testWidgets('the fallback list keeps its text only in Mornye '
        '(Mornye: $mornye)', (tester) async {
      await _pump(
        tester,
        const DownloadFallbackExtensionsPage(),
        mornye: mornye,
        size: mornye ? _phone : const Size(1200, 1600),
      );
      expect(
        find.text(l10n.providerPriorityFallbackExtensionsDescription),
        mornye ? findsOneWidget : findsNothing,
      );
      expect(find.byType(FallbackOrderPreview), findsNothing);
    });
  }

  for (final section in [null, ...DownloadSettingsSection.values]) {
    testWidgets('$section meets tap target, label and contrast guidelines', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        DownloadSettingsPage(section: section),
        size: const Size(412, 2400),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }

  test('the conversion preview applies the limits as the converter does', () {
    AudioFormatTag target(
      String format, {
      int depth = 16,
      int rate = 48000,
      bool dither = true,
      bool highPass = false,
    }) => autoConvertPreviewTarget(
      l10n,
      format: format,
      bitrate: '256k',
      maxBitDepth: depth,
      maxSampleRate: rate,
      smartDither: dither,
      highPass: highPass,
    );
    expect(target('mp3'), (format: 'MP3', detail: '256 kbps'));
    expect(
      target('flac').detail,
      '16-bit · 48 kHz · ${l10n.trackConvertDitherTriangular}',
    );
    expect(
      target('flac', highPass: true).detail,
      endsWith(l10n.trackConvertDitherTriangularHp),
    );
    // No depth is lost, so nothing is dithered.
    expect(target('flac', depth: 24, rate: 192000).detail, '24-bit · 96 kHz');
    expect(target('flac', dither: false).detail, '16-bit · 48 kHz');
  });

  test('the fallback order puts the chosen service first', () {
    const providers = [
      (id: 'a', name: 'A'),
      (id: 'b', name: 'B'),
      (id: 'c', name: 'C'),
    ];
    expect(fallbackOrderNames(providers, 'b', (_) => true), ['B', 'A', 'C']);
    expect(fallbackOrderNames(providers, 'c', (id) => id == 'a'), ['C', 'A']);
  });
}
