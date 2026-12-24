import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/metadata_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_download.dart';

const _phone = Size(390, 844);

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

/// The matches of [finder] in rows, leaving out the tag card's own labels.
Iterable<Element> _outsidePreviews(Finder finder) => finder.evaluate().where(
  (element) =>
      element.findAncestorWidgetOfExactType<SettingsPreviewRow>() == null,
);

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
      await _pump(
        tester,
        SettingsSearchHighlightScope(
          targetLabel: label,
          child: const MetadataSettingsPage(),
        ),
      );
      // A search for the tags lands on their first switch, Comment.
      final found = find.text(
        label == l10n.downloadMetadataTags
            ? l10n.editMetadataFieldComment
            : label,
      );
      expect(_outsidePreviews(found), isNotEmpty);
      final rect = tester.getRect(found.last);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(_phone.height));
    });
  }

  testWidgets('a search for a tag shows the tag switches', (tester) async {
    await _pump(
      tester,
      SettingsSearchHighlightScope(
        targetLabel: l10n.downloadMetadataTags,
        child: const MetadataSettingsPage(),
      ),
    );
    expect(find.text(l10n.editMetadataFieldComment), findsWidgets);
    await _scrollTo(tester, find.text(l10n.editMetadataFieldUpc).last);
    expect(find.text(l10n.editMetadataFieldUpc), findsWidgets);
  });

  testWidgets('the tag card follows the tag switches', (tester) async {
    final container = await _pump(tester, const MetadataSettingsPage());
    MetadataTagPreview card() => tester.widget<MetadataTagPreview>(
      find.byType(MetadataTagPreview, skipOffstage: false),
    );
    expect(card().embed, isTrue);
    expect(card().tags.every((tag) => tag.on || tag.key == 'replaygain'), true);
    expect(card().coverLabel, l10n.trackConvertOriginal);
    final comment = find.widgetWithText(
      SettingsSwitchItem,
      l10n.editMetadataFieldComment,
    );
    await _scrollTo(tester, comment);
    await tester.tap(comment);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).excludedDownloadTags, ['comment']);
    expect(card().tags.singleWhere((tag) => tag.key == 'comment').on, isFalse);

    container.read(settingsProvider.notifier).setEmbeddedCoverMaxDimension(500);
    container.read(settingsProvider.notifier).setEmbedReplayGain(true);
    await tester.pumpAndSettle();
    expect(card().coverDimension, 500);
    expect(card().coverLabel, '500 × 500 px');
    expect(card().tags.singleWhere((tag) => tag.key == 'replaygain').on, true);
  });

  testWidgets('without Embed only the switch and the other sections stay', (
    tester,
  ) async {
    await _pump(
      tester,
      const MetadataSettingsPage(),
      settings: const AppSettings(embedMetadata: false),
    );
    expect(
      tester.widget<MetadataTagPreview>(find.byType(MetadataTagPreview)).embed,
      isFalse,
    );
    for (final title in [
      l10n.optionsEmbeddedCoverSize,
      l10n.optionsReplayGain,
      l10n.optionsArtistTagMode,
      l10n.metadataSeparators,
      l10n.downloadMetadataTags,
      ...tagTitles,
    ]) {
      expect(_outsidePreviews(find.text(title)), isEmpty, reason: title);
    }
    expect(find.byType(ArtistTagPreview), findsNothing);
    for (final title in [
      l10n.metadataProvidersTitle,
      l10n.downloadDeduplication,
      l10n.downloadQualityVariants,
    ]) {
      await _scrollTo(tester, find.text(title));
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('the artist card writes what the mode and separator give', (
    tester,
  ) async {
    await _pump(
      tester,
      const MetadataSettingsPage(),
      settings: const AppSettings(artistTagMode: artistTagModePrimary),
    );
    await _scrollTo(tester, find.byType(ArtistTagPreview));
    final preview = tester.widget<ArtistTagPreview>(
      find.byType(ArtistTagPreview),
    );
    expect(preview.values, [preview.first]);
  });

  // Every option is a row on the page itself; nothing waits to be opened.
  for (final size in [_phone, const Size(1200, 1600)]) {
    testWidgets('every option shows by scrolling alone (${size.width})', (
      tester,
    ) async {
      await _pump(tester, const MetadataSettingsPage(), size: size);
      if (size != _phone) {
        // A tablet takes the phone's page, drawings included.
        expect(find.byType(MetadataTagPreview), findsOneWidget);
      }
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
        // The tag card shows some of these titles too; find the row's.
        final row = find.byElementPredicate(
          (element) =>
              element.widget is Text &&
              (element.widget as Text).data == title &&
              element.findAncestorWidgetOfExactType<SettingsPreviewRow>() ==
                  null,
        );
        await _scrollTo(tester, row.first);
        expect(row, findsWidgets, reason: title);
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

  testWidgets(
    'the phone page meets tap target, label and contrast guidelines',
    (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        const MetadataSettingsPage(),
        size: const Size(412, 2400),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    },
  );

  test('artist tag values follow the writers', () {
    const credit = 'A, B';
    expect(artistTagPreviewValues(credit, artistTagModeJoined, ''), ['A, B']);
    expect(artistTagPreviewValues(credit, artistTagModePrimary, ''), ['A']);
    expect(artistTagPreviewValues(credit, artistTagModeSplitVorbis, ''), [
      'A',
      'B',
    ]);
    // A custom separator keeps one joined value, even in split mode.
    expect(artistTagPreviewValues(credit, artistTagModeSplitVorbis, ' / '), [
      'A / B',
    ]);
    expect(artistTagPreviewValues(credit, artistTagModeJoined, '; '), ['A; B']);
  });

  test('a smaller embedded cover takes a smaller share of the slot', () {
    expect(embeddedCoverShare(0), 1);
    expect(embeddedCoverShare(2000), 1);
    expect(embeddedCoverShare(1000), 0.5);
    expect(embeddedCoverShare(100), 0.2);
  });
}
