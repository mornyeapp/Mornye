import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_library.dart';

import 'support/preview_ink.dart';

/// Every Local Library drawing in each state it rests in, at the height
/// its page gives it.
final _drawings = <(String, double, Widget)>[
  for (final view in [...libraryPreviewPages, 'singles'])
    (
      'opening view $view',
      LibraryOpenViewPreview.height,
      LibraryOpenViewPreview(view: view),
    ),
  for (final mode in [
    AppSettings.libraryQualityLabelBitDepthOnly,
    AppSettings.libraryQualityLabelBitDepth,
    AppSettings.libraryQualityLabelBitDepthBitrate,
    AppSettings.libraryQualityLabelBitrate,
    AppSettings.libraryQualityLabelFileFormat,
    AppSettings.libraryQualityLabelSimple,
  ])
    (
      'song label $mode',
      SongQualityLabelPreview.height,
      SongQualityLabelPreview(mode: mode),
    ),
  for (final format in [false, true])
    for (final time in AlbumTrackTime.values)
      (
        'album row format $format, ${time.name}',
        AlbumRowPreview.height,
        AlbumRowPreview(showFormat: format, time: time),
      ),
  for (final on in [false, true]) ...[
    (
      'artist pictures $on',
      ArtistPicturesPreview.height,
      ArtistPicturesPreview(on: on),
    ),
    ('swipe to queue $on', QueueSwipePreview.height, QueueSwipePreview(on: on)),
    (
      'in library mark $on',
      InLibraryMarkPreview.height,
      InLibraryMarkPreview(on: on),
    ),
  ],
  for (final plays in [false, true])
    (
      'song tap plays $plays',
      SongTapPreview.height,
      SongTapPreview(plays: plays),
    ),
];

void main() {
  for (final width in [360.0, 412.0]) {
    testWidgets('every drawing fits its box at ${width.round()} dp', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (name, height, drawing) in _drawings) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SettingsGroup(
                connected: true,
                children: [
                  SettingsPreviewRow(
                    key: ValueKey(name),
                    height: height,
                    child: drawing,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ink = await previewInk(tester, find.byType(SettingsPreviewRow));
        expectPreviewFits(ink, reason: name);
      }
    });
  }
}
