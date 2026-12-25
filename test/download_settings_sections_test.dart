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
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_previews.dart';

import 'support/settings_part_page.dart';

const _phone = Size(390, 844);
const _quality = SettingsPartPage(SettingsPart.quality);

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
        SettingsPartPage(SettingsPart.quality, target: label),
      );
      final found = find.text(label);
      expect(found, findsWidgets);
      final rect = tester.getRect(found.first);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(_phone.height));
    });
  }

  testWidgets('a search for a rare fix lands on it on a tablet', (
    tester,
  ) async {
    await _pump(
      tester,
      SettingsPartPage(
        SettingsPart.quality,
        target: l10n.downloadAllowLocalNetwork,
      ),
      size: const Size(1200, 1600),
    );
    expect(find.text(l10n.settingsTroubleshooting), findsOneWidget);
    final rect = tester.getRect(find.text(l10n.downloadAllowLocalNetwork));
    expect(rect.bottom, lessThanOrEqualTo(1600));
  });

  testWidgets('quality rows show while Ask is off', (tester) async {
    final container = await _pump(tester, _quality);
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

  testWidgets('converting reveals the rows of the chosen format', (
    tester,
  ) async {
    // Tall enough to build every row.
    final container = await _pump(
      tester,
      _quality,
      size: const Size(390, 4000),
    );
    expect(find.text(l10n.downloadAutoConvertFormat), findsNothing);

    await tester.tap(find.text(l10n.downloadAutoConvert));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).autoConvertDownloads, isTrue);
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

    // The dither type matters only while Smart Dither is on.
    container.read(settingsProvider.notifier).setAutoConvertSmartDither(false);
    await tester.pumpAndSettle();
    expect(find.text(l10n.trackConvertDitherSmartType), findsNothing);

    await _scrollTo(tester, find.text(l10n.downloadRedownloadFakeHiRes));
    await tester.tap(find.text(l10n.downloadRedownloadFakeHiRes));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).redownloadFakeHiRes, isTrue);
  });

  testWidgets('the rare fixes come last under Troubleshooting', (tester) async {
    await _pump(tester, _quality, size: const Size(390, 4000));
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

  for (final (name, size) in [
    ('phone', _phone),
    ('tablet', const Size(1200, 1600)),
  ]) {
    testWidgets('every option shows by scrolling alone on a $name', (
      tester,
    ) async {
      await _pump(tester, _quality, size: size);
      for (final title in [
        l10n.sectionService,
        l10n.downloadAskBeforeDownload,
        l10n.sectionSearchSource,
        l10n.optionsPrimaryProvider,
        l10n.optionsDefaultSearchTab,
        l10n.downloadPartConverting,
        l10n.downloadAutoConvert,
        l10n.downloadRedownloadFakeHiRes,
        l10n.settingsDownloadNetwork,
        l10n.settingsConcurrentDownloads,
        l10n.downloadPartFallback,
        l10n.optionsAutoFallback,
        l10n.downloadFallbackExtensions,
        l10n.settingsAutoExportFailed,
        l10n.settingsTroubleshooting,
        l10n.downloadNetworkCompatibilityMode,
        l10n.downloadAllowLocalNetwork,
        l10n.downloadSongLinkRegion,
      ]) {
        await _scrollTo(tester, find.text(title));
        expect(find.text(title), findsOneWidget, reason: title);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the fallback list hides while fallback is off', (tester) async {
    final container = await _pump(
      tester,
      _quality,
      settings: const AppSettings(
        defaultService: 'example.two',
        downloadFallbackExtensionIds: ['example.three'],
      ),
    );
    await _scrollTo(tester, find.text(l10n.downloadFallbackExtensions));
    expect(find.text(l10n.downloadFallbackExtensions), findsOneWidget);

    await _scrollTo(tester, find.text(l10n.optionsAutoFallback));
    await tester.tap(find.text(l10n.optionsAutoFallback));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).autoFallback, isFalse);
    expect(find.text(l10n.downloadFallbackExtensions), findsNothing);
    expect(find.text(l10n.settingsAutoExportFailed), findsOneWidget);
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
    });
  }

  for (final ask in [true, false]) {
    testWidgets('the part meets tap target, label and contrast guidelines '
        '(ask for the quality: $ask)', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        _quality,
        settings: AppSettings(
          defaultService: 'example.one',
          askQualityBeforeDownload: ask,
          autoConvertDownloads: !ask,
        ),
        size: const Size(412, 4000),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  }
}
