import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/theme/app_theme.dart';

void main() {
  testWidgets('the editor opens on the cover the page already has', (
    tester,
  ) async {
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    final reading = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'extractCoverToFile') return null;
      await reading.future;
      return jsonEncode({'error': 'No cover'});
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view
      ..physicalSize = const Size(430, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: EditMetadataSheet(
                colorScheme: Theme.of(context).colorScheme,
                initialValues: const {'title': 'Song'},
                filePath: '/music/song.flac',
                durationMs: 0,
                artistTagMode: 'all',
                cover: const MetadataCoverPreview(
                  path: '/covers/song.jpg',
                  tempDir: '',
                  details: (width: 640, height: 480, bytes: 2048),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    bool shows(String path) => tester.any(
      find.byWidgetPredicate((widget) {
        if (widget is! Image) return false;
        final image = widget.image;
        final source = image is ResizeImage ? image.imageProvider : image;
        return source is FileImage && source.file.path == path;
      }),
    );
    expect(shows('/covers/song.jpg'), isTrue);
    expect(find.textContaining('640 × 480 px'), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // What the file itself holds has the last word.
    reading.complete();
    for (var i = 0; i < 50 && shows('/covers/song.jpg'); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(shows('/covers/song.jpg'), isFalse);
  });
}
