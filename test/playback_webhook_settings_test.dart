import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/playback_webhook_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/playback_webhook_settings.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final secrets = <String, String>{};

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    secrets.clear();
    messenger.setMockMethodCallHandler(storageChannel, (call) async {
      final arguments = (call.arguments as Map?)?.cast<String, dynamic>();
      final key = arguments?['key'] as String?;
      final value = arguments?['value'] as String?;
      switch (call.method) {
        case 'read':
          return key == null ? null : secrets[key];
        case 'write':
          if (key != null && value != null) secrets[key] = value;
        case 'delete':
          if (key != null) secrets.remove(key);
      }
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(storageChannel, null);
  });

  testWidgets('server settings save, enable and survive a rebuild', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final service = PlaybackWebhookService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('', 204);
      }),
    );
    addTearDown(service.dispose);
    final player = BaseAudioHandler();
    service.bind(player);
    player.mediaItem.add(
      const MediaItem(id: 'private-id', title: 'Song', artist: 'Artist'),
    );
    player.playbackState.add(
      PlaybackState(
        playing: true,
        updatePosition: const Duration(seconds: 12),
        updateTime: DateTime.now(),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        musicPlayerRuntimeProvider.overrideWithValue(
          MusicPlayerRuntime(playbackWebhook: service),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: PlaybackWebhookSettings()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Playback webhook'), findsOneWidget);
    expect(find.byType(SettingsSwitchItem), findsOneWidget);

    await tester.tap(find.text('Configure server'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).first,
      'http://insecure.example/playback',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('valid HTTPS URL'), findsOneWidget);
    expect(requests, isEmpty);

    await tester.enterText(
      find.byType(TextField).first,
      'https://example.com/playback',
    );
    await tester.enterText(find.byType(TextField).last, 'secret');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.enabled.value, isTrue);
    expect(service.hasToken.value, isTrue);
    expect(secrets.values, contains('secret'));
    expect(requests, hasLength(1));
    expect(requests.single.headers['authorization'], 'Bearer secret');
    final body = requests.single.body;
    expect(body, contains('"positionMs"'));
    expect(body, isNot(contains('private-id')));

    await tester.tap(find.text('Configure server'));
    await tester.pumpAndSettle();
    expect(find.text('Leave blank to keep the saved token'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(service.hasToken.value, isTrue);
    expect(secrets.values, contains('secret'));

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool('playback_webhook_enabled'), isTrue);
    expect(
      preferences.getString('playback_webhook_url'),
      'https://example.com/playback',
    );
  });

  testWidgets('the server setting is discoverable from Settings search', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(),
      ),
    );
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    final entry = SettingsSearchCatalog(
      l10n,
    ).playback.singleWhere((entry) => entry.title == l10n.playbackWebhookTitle);
    expect(entry.targetLabel, l10n.playbackWebhookConfigure);
    expect(entry.matches(SettingsSearchQuery('server position')), isTrue);
    expect(
      SettingsSearchCatalog(
        l10n,
        builtInPlayer: false,
      ).playback.any((entry) => entry.title == l10n.playbackWebhookTitle),
      isFalse,
    );
  });
}
