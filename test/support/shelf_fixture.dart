import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixed_settings.dart';

const shelfPhone = Size(412, 915);
const shelfTablet = Size(1280, 800);
const shelfUpright = Size(800, 1280);
const shelfComputer = Size(1100, 760);

const shelfRegistry = 'https://example.com/registry.json';

/// What a repository offers under the name [name].
RepoExtension shelfOffer(
  String name,
  List<String> tags, {
  String version = '1.4.0',
  String? installed,
  String description = 'An example of what an extension says about itself.',
  String minAppVersion = '',
  bool sourceMissing = false,
  List<RepoExtension> sources = const [],
}) => RepoExtension(
  id: name.toLowerCase().replaceAll(' ', '-'),
  name: name.toLowerCase(),
  displayName: name,
  version: version,
  description: description,
  category: tags.first,
  tags: tags,
  updatedAt: '',
  minAppVersion: minAppVersion,
  isInstalled: installed != null,
  installedVersion: installed,
  hasUpdate: installed != null && installed != version,
  registryUrl: shelfRegistry,
  registryName: 'Example Repository',
  sourceMissing: sourceMissing,
  sources: sources,
);

/// The installed copy of [offer].
Extension shelfCopy(
  RepoExtension offer, {
  bool enabled = true,
  bool download = false,
  bool lyrics = false,
  bool metadata = false,
  bool health = false,
  String status = 'loaded',
  String? error,
  List<ExtensionSetting> settings = const [],
  List<String> permissions = const [],
}) => Extension(
  id: offer.id,
  name: offer.name,
  displayName: offer.displayName,
  version: offer.installedVersion ?? offer.version,
  description: offer.description,
  enabled: enabled,
  status: status,
  errorMessage: error,
  hasDownloadProvider: download,
  hasLyricsProvider: lyrics,
  hasMetadataProvider: metadata,
  settings: settings,
  permissions: permissions,
  serviceHealth: health ? const [ExtensionServiceHealthCheck()] : const [],
);

final shelfNorth = shelfOffer(
  'North Songs',
  ['download', 'lossless'],
  version: '2.1.0',
  installed: '2.0.3',
  description:
      'Finds songs and albums and saves them in the best quality there is. '
      'Playlists from a link come over with their covers.',
);
final shelfVerse = shelfOffer('Verse', [
  'lyrics',
  'karaoke',
], installed: '1.4.0');
final shelfWeekly = shelfOffer('Weekly', [
  'homefeed',
  'charts',
], installed: '1.4.0');

final shelfOffers = [
  shelfNorth,
  shelfVerse,
  shelfWeekly,
  shelfOffer('Harbour', ['download', 'metadata'], version: '3.0.1'),
  shelfOffer('Second Line', ['lyrics']),
  shelfOffer('Sleeve', ['metadata', 'covers']),
  shelfOffer('Fresh Friday', ['new-releases']),
  shelfOffer('Mixtape', ['playlist']),
  shelfOffer('Quarry', ['download'], minAppVersion: '99.0.0'),
];

final shelfCopies = [
  shelfCopy(
    shelfNorth,
    download: true,
    metadata: true,
    lyrics: true,
    health: true,
    settings: const [
      ExtensionSetting(
        key: 'explicit',
        label: 'Prefer explicit versions',
        type: 'boolean',
        defaultValue: true,
      ),
    ],
    permissions: const ['network:api.example.com', 'network:img.example.com'],
  ),
  shelfCopy(shelfVerse, lyrics: true, health: true),
  shelfCopy(shelfWeekly, enabled: false),
];

class ShelfRepo extends RepoNotifier {
  ShelfRepo(this.initial);

  final RepoState initial;

  bool _installSucceeds = true;
  final installed = <(String, String?)>[];
  final updated = <String>[];
  final refreshes = <bool>[];

  void failInstalls() => _installSucceeds = false;

  @override
  RepoState build() => initial;

  void put(RepoState next) => state = next;

  @override
  Future<void> initializeToDefaultPaths() async {}

  /// Finds out what is no longer installed, as the real one does.
  @override
  Future<void> refresh({bool forceRefresh = false}) async {
    refreshes.add(forceRefresh);
    final here = {
      for (final copy in ref.read(extensionProvider).extensions) copy.id,
    };
    state = state.copyWith(
      extensions: [
        for (final offer in state.extensions)
          offer.isInstalled && !here.contains(offer.id)
              ? shelfOffer(
                  offer.displayName,
                  offer.tags,
                  version: offer.version,
                )
              : offer,
      ],
    );
  }

  @override
  Future<RepoAddResult> addRegistryUrl(String url) async =>
      state.registryUrls.contains(url)
      ? RepoAddResult(RepoAddStatus.duplicate, registryUrl: url)
      : const RepoAddResult(
          RepoAddStatus.failed,
          error: 'registry URL is invalid',
        );

  @override
  Future<bool> installExtensionToDefaultPaths(
    String extensionId, {
    String? registryUrl,
  }) async {
    installed.add((extensionId, registryUrl));
    return _installSucceeds;
  }

  @override
  Future<bool> updateExtensionToDefaultPaths(
    String extensionId, {
    bool quiet = false,
  }) async {
    updated.add(extensionId);
    return true;
  }
}

class ShelfInstalled extends ExtensionNotifier {
  ShelfInstalled(this.initial);

  final ExtensionState initial;
  final asked = <String>[];
  final switched = <(String, bool)>[];
  final removed = <String>[];

  @override
  ExtensionState build() => initial;

  @override
  void refreshEnabledExtensionHealth({bool force = false}) {}

  @override
  Future<void> refreshExtensions() async {}

  @override
  Future<ExtensionHealthStatus?> checkExtensionHealth(
    String extensionId, {
    bool force = false,
  }) async {
    if (force) asked.add(extensionId);
    return state.healthStatuses[extensionId];
  }

  @override
  Future<void> setExtensionEnabled(String extensionId, bool enabled) async {
    switched.add((extensionId, enabled));
    state = state.copyWith(
      extensions: [
        for (final copy in state.extensions)
          copy.id == extensionId ? copy.copyWith(enabled: enabled) : copy,
      ],
    );
  }

  @override
  Future<bool> removeExtension(String extensionId) async {
    removed.add(extensionId);
    state = state.copyWith(
      extensions: [
        for (final copy in state.extensions)
          if (copy.id != extensionId) copy,
      ],
    );
    return true;
  }
}

const _answers = ExtensionHealthStatus(
  status: 'online',
  checks: [
    ExtensionHealthCheckStatus(id: 'api', status: 'online', latencyMs: 142),
  ],
);

/// Shows [page] with a repository of made-up extensions.
Future<(ShelfRepo, ShelfInstalled)> pumpShelf(
  WidgetTester tester,
  Widget page, {
  Size size = shelfPhone,
  bool computer = false,
  bool dark = true,
  bool mornye = false,
  bool still = true,
  double text = 1,
  double ratio = 1,
  EdgeInsets padding = EdgeInsets.zero,
  Locale locale = const Locale('en'),
  RepoState? repo,
  List<Extension>? copies,
  Map<String, ExtensionHealthStatus> health = const {'north-songs': _answers},
}) async {
  tester.view.physicalSize = size * ratio;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  tester.platformDispatcher
    ..textScaleFactorTestValue = text
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: still,
    );
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  if (computer) {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
  }
  SharedPreferences.setMockInitialValues({});
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(paths, (_) async => '/tmp/mornye-test')
    ..setMockMethodCallHandler(
      backend,
      (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
    );
  addTearDown(
    () => messenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(backend, null),
  );
  final store = ShelfRepo(
    repo ??
        RepoState(
          isInitialized: true,
          registryUrls: const [shelfRegistry],
          sources: const [
            RepoSource(
              registryUrl: shelfRegistry,
              name: 'Example Repository',
              extensionCount: 9,
            ),
          ],
          extensions: shelfOffers,
        ),
  );
  final installed = ShelfInstalled(
    ExtensionState(
      isInitialized: true,
      extensions: copies ?? shelfCopies,
      healthStatuses: health,
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        repoProvider.overrideWith(() => store),
        extensionProvider.overrideWith(() => installed),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: locale,
        theme: mornye
            ? MornyeTheme.build(dark ? Brightness.dark : Brightness.light)
            : (dark ? AppTheme.dark() : AppTheme.light()),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(padding: padding, viewPadding: padding),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  return (store, installed);
}
