import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/metadata_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';

import 'support/settings_part_page.dart';

const _phone = Size(390, 844);
const _tags = SettingsPartPage(SettingsPart.tags);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  bool mornye = false,
  AppSettings settings = const AppSettings(),
  Size size = _phone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [initialSettingsProvider.overrideWithValue(settings)],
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
  final tagTitles = [
    l10n.editMetadataFieldComment,
    l10n.editMetadataFieldGenre,
    l10n.editMetadataFieldComposer,
    l10n.editMetadataFieldLabel,
    l10n.editMetadataFieldCopyright,
    l10n.editMetadataFieldIsrc,
    l10n.editMetadataFieldUpc,
  ];

  for (final entry in SettingsSearchCatalog(l10n).metadata) {
    final label = entry.targetLabel;
    testWidgets('a search for "$label" lands on it on a phone', (tester) async {
      await _pump(tester, SettingsPartPage(SettingsPart.tags, target: label));
      // A search for the tags lands on their first switch, Comment.
      final found = find.text(
        label == l10n.downloadMetadataTags
            ? l10n.editMetadataFieldComment
            : label,
      );
      expect(found, findsWidgets);
      final rect = tester.getRect(found.last);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(_phone.height));
    });
  }

  testWidgets('a search for a tag shows the tag switches', (tester) async {
    await _pump(
      tester,
      SettingsPartPage(SettingsPart.tags, target: l10n.downloadMetadataTags),
    );
    expect(find.text(l10n.editMetadataFieldComment), findsWidgets);
    await _scrollTo(tester, find.text(l10n.editMetadataFieldUpc).last);
    expect(find.text(l10n.editMetadataFieldUpc), findsWidgets);
  });

  testWidgets('a tag switch leaves its tag out', (tester) async {
    final container = await _pump(tester, _tags);
    final comment = find.widgetWithText(
      SettingsSwitchItem,
      l10n.editMetadataFieldComment,
    );
    await _scrollTo(tester, comment);
    expect(tester.widget<SettingsSwitchItem>(comment).value, isTrue);
    await tester.tap(comment);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).excludedDownloadTags, ['comment']);
    expect(tester.widget<SettingsSwitchItem>(comment).value, isFalse);
  });

  testWidgets('without Embed only the switch and the other sections stay', (
    tester,
  ) async {
    await _pump(
      tester,
      _tags,
      settings: const AppSettings(embedMetadata: false),
    );
    expect(find.text(l10n.optionsEmbedMetadata), findsOneWidget);
    for (final title in [
      l10n.optionsEmbeddedCoverSize,
      l10n.optionsReplayGain,
      l10n.optionsArtistTagMode,
      l10n.metadataSeparators,
      l10n.downloadMetadataTags,
      ...tagTitles,
    ]) {
      expect(find.text(title), findsNothing, reason: title);
    }
    for (final title in [
      l10n.metadataProvidersTitle,
      l10n.downloadDeduplication,
      l10n.downloadQualityVariants,
    ]) {
      await _scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  // Every option is a row of the part itself; nothing waits to be opened.
  for (final size in [_phone, const Size(1200, 1600)]) {
    testWidgets('every option shows by scrolling alone (${size.width})', (
      tester,
    ) async {
      await _pump(tester, _tags, size: size);
      for (final title in [
        l10n.optionsEmbedMetadata,
        l10n.optionsEmbeddedCoverSize,
        l10n.optionsReplayGain,
        l10n.optionsArtistTagMode,
        l10n.metadataSeparators,
        l10n.downloadMetadataTags,
        ...tagTitles,
        l10n.metadataProvidersTitle,
        l10n.downloadDeduplication,
        l10n.downloadQualityVariants,
      ]) {
        final row = find.text(title);
        await _scrollTo(tester, row);
        expect(row, findsOneWidget, reason: title);
      }
    });
  }

  testWidgets('a Mornye phone keeps the Metadata page without previews', (
    tester,
  ) async {
    await _pump(tester, const MetadataSettingsPage(), mornye: true);
    expect(find.byType(SettingsPreviewRow), findsNothing);
    for (final title in [l10n.downloadMetadataTags, ...tagTitles]) {
      await _scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('the part meets tap target, label and contrast guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _tags, size: const Size(412, 2400));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    handle.dispose();
  });
}
