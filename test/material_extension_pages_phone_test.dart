import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/repo/extension_details_screen.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

const _phone = Size(393, 852);
const _tablet = Size(800, 1280);

RepoExtension _store(
  String id,
  String name, {
  bool installed = false,
  String description = 'An example extension',
  String updatedAt = '',
}) => RepoExtension(
  id: id,
  name: id,
  displayName: name,
  version: '1.0.0',
  description: description,
  category: RepoCategory.metadata,
  updatedAt: updatedAt,
  isInstalled: installed,
  installedVersion: installed ? '1.0.0' : null,
  registryUrl: 'https://example.com/registry.json',
  registryName: 'Example Repository',
);

class _Repo extends RepoNotifier {
  @override
  RepoState build() => RepoState(
    isInitialized: true,
    registryUrls: const ['https://example.com/registry.json'],
    extensions: [
      _store('ext-a', 'Example metadata'),
      _store('ext-b', 'Example lyrics', installed: true),
    ],
  );

  @override
  Future<void> initialize(String cacheDir) async {}

  @override
  Future<void> refresh({bool forceRefresh = false}) async {}
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    isInitialized: true,
    extensions: [
      Extension(
        id: 'ext-b',
        name: 'ext-b',
        displayName: 'Example lyrics',
        version: '1.0.0',
        description: 'An example extension',
        enabled: true,
        status: 'loaded',
        hasMetadataProvider: true,
      ),
    ],
  );

  @override
  void refreshEnabledExtensionHealth({bool force = false}) {}
}

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  Size size = _phone,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(paths, (_) async => '/tmp/mornye-test');
  messenger.setMockMethodCallHandler(
    backend,
    (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
  );
  addTearDown(() {
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(backend, null);
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        repoProvider.overrideWith(_Repo.new),
        extensionProvider.overrideWith(_Extensions.new),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('a long description folds behind More', (tester) async {
    await _pump(
      tester,
      ExtensionDetailsScreen(
        extension: _store(
          'ext-long',
          'Example long',
          description: List.filled(40, 'Example words').join(' '),
        ),
      ),
    );
    expect(find.text('More'), findsOneWidget);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('More'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size) in [('phone', _phone), ('tablet', _tablet)]) {
    testWidgets('a $name lists installed extensions before the priorities', (
      tester,
    ) async {
      await _pump(tester, const ExtensionsPage(), size: size);
      expect(
        _top(tester, 'Installed Extensions'),
        lessThan(_top(tester, 'Install Extension')),
      );
      await tester.scrollUntilVisible(
        find.text('Provider Priority'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        _top(tester, 'Install Extension'),
        lessThan(_top(tester, 'Provider Priority')),
      );
      // Install stays the page's one filled action; its warning is a line.
      expect(find.byType(AppActionButton), findsOneWidget);
      expect(find.byType(SettingsInfoCard), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
