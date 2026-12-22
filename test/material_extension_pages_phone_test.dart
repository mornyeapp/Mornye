import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/repo/extension_details_screen.dart';
import 'package:mornye/screens/settings/extension_detail_page.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderFilledButton;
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
  testWidgets('a store page on a Material phone has one filled Install', (
    tester,
  ) async {
    await _pump(
      tester,
      ExtensionDetailsScreen(extension: _store('ext-a', 'Example metadata')),
    );
    expect(find.byType(HeaderFilledButton), findsOneWidget);
    expect(
      tester.widget<HeaderFilledButton>(find.byType(HeaderFilledButton)).label,
      'Install',
    );
    // The facts are one connected group; an extension not installed has no
    // Uninstall.
    expect(
      find.ancestor(
        of: find.text('ext-a'),
        matching: find.byType(SettingsGroup),
      ),
      findsOneWidget,
    );
    expect(find.text('Uninstall'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a store page counts calendar days since the update', (
    tester,
  ) async {
    final now = DateTime.now();
    for (final (date, label) in [
      (DateTime(now.year, now.month, now.day - 1, 23, 59, 59), 'Yesterday'),
      (DateTime(now.year, now.month, now.day - 8), '1 week ago'),
      (DateTime(2020, 3, 4), 'Mar 4, 2020'),
    ]) {
      await _pump(
        tester,
        ExtensionDetailsScreen(
          key: ValueKey(label),
          extension: _store(
            'ext-c',
            'Example artwork',
            updatedAt: date.toIso8601String(),
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('an installed extension opens its settings and ends with a '
      'quiet Uninstall', (tester) async {
    await _pump(
      tester,
      ExtensionDetailsScreen(
        extension: _store('ext-b', 'Example lyrics', installed: true),
      ),
    );
    final uninstall = find.text('Uninstall');
    await tester.scrollUntilVisible(
      uninstall,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // Last on the page, as a row of its own group, not a red button.
    expect(
      _top(tester, 'Uninstall'),
      greaterThan(_top(tester, 'Capabilities')),
    );
    expect(
      find.ancestor(of: uninstall, matching: find.byType(SettingsItem)),
      findsOneWidget,
    );
    await tester.tap(uninstall);
    await tester.pumpAndSettle();
    expect(find.text('Uninstall Extension?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Settings'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(ExtensionDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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

  testWidgets('the installed page lists what the extension provides and '
      'removes from a last row', (tester) async {
    await _pump(tester, const ExtensionDetailPage(extensionId: 'ext-b'));
    expect(find.text('Metadata Provider'), findsOneWidget);
    expect(find.text('Download Provider'), findsNothing);
    final remove = find.text('Remove Extension');
    await tester.scrollUntilVisible(
      remove,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.ancestor(of: remove, matching: find.byType(SettingsItem)),
      findsOneWidget,
    );
    expect(find.byType(OutlinedButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tablet names the version once, under the name', (
    tester,
  ) async {
    await _pump(
      tester,
      const ExtensionDetailPage(extensionId: 'ext-b'),
      size: _tablet,
    );
    expect(find.text('v1.0.0'), findsOneWidget);
    expect(find.textContaining('Version'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a phone lists installed extensions before the priorities', (
    tester,
  ) async {
    await _pump(tester, const ExtensionsPage());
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

  testWidgets('a tablet keeps the priorities first and the warning card', (
    tester,
  ) async {
    await _pump(tester, const ExtensionsPage(), size: _tablet);
    expect(
      _top(tester, 'Provider Priority'),
      lessThan(_top(tester, 'Installed Extensions')),
    );
    expect(find.byType(SettingsInfoCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
