import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_download.dart';

import 'support/preview_ink.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));
const _names = ['Example One', 'Example Two', 'Example Three'];

/// Every drawing of the Download and Metadata pages in each state it rests
/// in, at the height its page gives it.
Map<String, (double, Widget)> _drawings() {
  final first = '${_l10n.trackArtist} A';
  final second = '${_l10n.trackArtist} B';
  final tags = [
    ('comment', _l10n.editMetadataFieldComment),
    ('genre', _l10n.editMetadataFieldGenre),
    ('composer', _l10n.editMetadataFieldComposer),
    ('label', _l10n.editMetadataFieldLabel),
    ('copyright', _l10n.editMetadataFieldCopyright),
    ('isrc', _l10n.editMetadataFieldIsrc),
    ('upc', _l10n.editMetadataFieldUpc),
    ('replaygain', _l10n.optionsReplayGain),
  ];
  AutoConvertPreview convert(bool on, String format) => AutoConvertPreview(
    on: on,
    source: autoConvertPreviewSource(),
    target: autoConvertPreviewTarget(
      _l10n,
      format: format,
      bitrate: '320k',
      maxBitDepth: 16,
      maxSampleRate: 48000,
      smartDither: true,
      highPass: true,
    ),
  );
  MetadataTagPreview card({
    bool embed = true,
    int cover = 0,
    bool all = true,
  }) => MetadataTagPreview(
    embed: embed,
    coverDimension: cover,
    coverLabel: cover > 0 ? '$cover px' : _l10n.trackConvertOriginal,
    tags: [
      for (final (index, (key, label)) in tags.indexed)
        (key: key, label: label, on: all || index.isEven),
    ],
  );
  ArtistTagPreview artist(String mode, [String separator = '']) =>
      ArtistTagPreview(
        first: first,
        second: second,
        values: artistTagPreviewValues('$first, $second', mode, separator),
      );
  return {
    'conversion off': (AutoConvertPreview.height, convert(false, 'mp3')),
    'conversion to a lossy file': (
      AutoConvertPreview.height,
      convert(true, 'mp3'),
    ),
    'conversion to a smaller lossless file': (
      AutoConvertPreview.height,
      convert(true, 'flac'),
    ),
    for (final count in [1, 2, 3])
      '$count downloads at once': (
        ConcurrentDownloadsPreview.height,
        ConcurrentDownloadsPreview(count: count),
      ),
    'downloads on any network': (
      DownloadNetworkPreview.height,
      const DownloadNetworkPreview(wifiOnly: false),
    ),
    'downloads on Wi-Fi only': (
      DownloadNetworkPreview.height,
      const DownloadNetworkPreview(wifiOnly: true),
    ),
    'Hi-Res check off': (
      FakeHiResPreview.height,
      const FakeHiResPreview(on: false),
    ),
    'Hi-Res check on': (
      FakeHiResPreview.height,
      const FakeHiResPreview(on: true),
    ),
    for (final on in [true, false])
      for (final count in [2, 3, 5])
        'fallback ${on ? 'on' : 'off'} with $count services': (
          FallbackOrderPreview.heightFor(count),
          FallbackOrderPreview(
            names: [
              for (var i = 0; i < count; i++)
                i < _names.length ? _names[i] : 'Example ${i + 1}',
            ],
            on: on,
          ),
        ),
    'every tag written': (MetadataTagPreview.height, card()),
    'some tags left out': (MetadataTagPreview.height, card(all: false)),
    'a smaller embedded cover': (MetadataTagPreview.height, card(cover: 600)),
    'no tags embedded': (MetadataTagPreview.height, card(embed: false)),
    'artists joined': (ArtistTagPreview.height, artist(artistTagModeJoined)),
    'artists split': (
      ArtistTagPreview.height,
      artist(artistTagModeSplitVorbis),
    ),
    'first artist only': (
      ArtistTagPreview.height,
      artist(artistTagModePrimary),
    ),
    'artists with a custom separator': (
      ArtistTagPreview.height,
      artist(artistTagModeSplitVorbis, ' / '),
    ),
  };
}

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
      ('Inter', 'assets/fonts/InterVariable.ttf'),
      (
        'packages/mornye_symbols/MornyeSymbolsRounded',
        'packages/mornye_symbols/fonts/MornyeSymbolsRounded.ttf',
      ),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  testWidgets('every drawing sits in the middle of its box and fills it', (
    tester,
  ) async {
    for (final width in [360.0, 412.0]) {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final MapEntry(key: name, value: (height, drawing))
          in _drawings().entries) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('$name $width'),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SettingsGroup(
                connected: true,
                children: [SettingsPreviewRow(height: height, child: drawing)],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ink = await previewInk(tester, find.byType(SettingsPreviewRow));
        expectPreviewFits(ink, reason: '$name at ${width.round()} dp');
      }
    }
  });
}
