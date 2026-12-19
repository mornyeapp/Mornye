import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Put only the card's thumbnail in memory. The album has to show that
/// exact image on its first visible frame, before any metadata arrives.
Future<void> checkOpeningCover(
  WidgetTester tester, {
  required int cacheWidth,
  required Future<void> Function(String url) open,
  bool pendingTitle = false,
}) async {
  const cover = 'https://images.example.test/choice.jpg';
  SharedPreferences.setMockInitialValues({});
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger = tester.binding.defaultBinaryMessenger;
  final response = Completer<String>();
  messenger.setMockMethodCallHandler(
    backend,
    (call) async =>
        call.method == 'getProviderMetadata' ? response.future : null,
  );
  final image = (await tester.runAsync(
    () => createTestImage(width: 12, height: 12),
  ))!;
  final provider = coverImageProvider(cover, cacheWidth: cacheWidth)!;
  final key = await provider.obtainKey(ImageConfiguration.empty);
  final cache = PaintingBinding.instance.imageCache;
  cache.putIfAbsent(
    key,
    () => OneFrameImageStreamCompleter(
      SynchronousFuture(ImageInfo(image: image.clone())),
    ),
  );
  addTearDown(() {
    if (!response.isCompleted) response.complete('{}');
    messenger.setMockMethodCallHandler(backend, null);
    cache.evict(key);
    image.dispose();
  });

  await open(cover);
  await tester.pump();
  // The first layout of a pushed route happens offstage.
  await tester.pump(const Duration(milliseconds: 16));
  final album = find.byType(ExtensionAlbumScreen);
  if (pendingTitle) {
    expect(
      find.descendant(of: album, matching: find.text('Album')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('collection-title-skeleton')),
      findsOneWidget,
    );
  }
  final artwork = find.descendant(
    of: album,
    matching: find.byWidgetPredicate(
      (w) => w is RawImage && (w.image?.isCloneOf(image) ?? false),
    ),
  );
  expect(artwork, findsWidgets);
  await tester.pump(const Duration(milliseconds: 450));
  expect(artwork, findsWidgets);
  await tester.pumpWidget(const SizedBox.shrink());
  response.complete('{}');
  await tester.pump(const Duration(seconds: 6));
  expect(tester.takeException(), isNull);
}
