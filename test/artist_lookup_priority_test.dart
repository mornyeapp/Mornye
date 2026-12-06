import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

/// Shaped like a 22 character catalog ID; nothing says which catalog.
const _artistId = 'A1b2C3d4E5f6G7h8I9j0K1';

Extension _catalog(String id) => Extension.fromJson({
  'id': id,
  'name': id,
  'enabled': true,
  'has_metadata_provider': true,
  'search_behavior': {'enabled': true},
});

/// The second catalog is installed first, the first one leads the
/// Metadata Priority.
class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [_catalog('catalog-b'), _catalog('catalog-a')],
    metadataProviderPriority: const ['catalog-a', 'catalog-b'],
  );

  @override
  Future<void> ensureInitialized() async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

Future<List<String>> _open(
  WidgetTester tester, {
  required String artist,
  required List<Map<String, Object?>> Function(String) results,
}) async {
  final asked = <String>[];
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(backend, (call) async {
    if (call.method != 'customSearchWithExtension') return null;
    final id = (call.arguments as Map)['extension_id'] as String;
    asked.add(id);
    return jsonEncode(results(id));
  });
  addTearDown(() => messenger.setMockMethodCallHandler(backend, null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(listeningStatisticsEnabled: false),
          ),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        downloadHistoryProvider.overrideWith(_History.new),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              // As the player asks: a name and an ID, no provider.
              onPressed: () => navigateToArtist(
                context,
                artistName: artist,
                artistId: _artistId,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  return asked;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an artist without a provider opens in the Metadata Priority '
      'leader, whatever its ID looks like', (tester) async {
    final asked = await _open(
      tester,
      artist: 'Ana Priority',
      results: (id) => [
        {'id': '$id-ana', 'name': 'Ana Priority'},
      ],
    );

    expect(asked.first, 'catalog-a');
    expect(find.byType(ArtistScreen), findsNothing);
    final page = tester.widget<ExtensionArtistScreen>(
      find.byType(ExtensionArtistScreen),
    );
    expect(page.extensionId, 'catalog-a');
    expect(page.artistId, 'catalog-a-ana');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('of two artists with the name, the one with its ID opens', (
    tester,
  ) async {
    await _open(
      tester,
      artist: 'Ana Twin',
      results: (_) => [
        {'id': 'someone-else', 'name': 'Ana Twin'},
        {'id': _artistId, 'name': 'Ana Twin'},
      ],
    );

    final page = tester.widget<ExtensionArtistScreen>(
      find.byType(ExtensionArtistScreen),
    );
    expect(page.extensionId, 'catalog-a');
    expect(page.artistId, _artistId);
    await tester.pumpWidget(const SizedBox());
  });
}
