import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/extension_details_screen.dart';
import 'package:mornye/screens/repo/repo_desktop_catalog.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/extension_repo_card.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/widgets/radio/radio_common.dart';

import 'support/tooltip_finder.dart';

RepoExtension _ext(
  String id,
  String name,
  String category, {
  bool installed = false,
  bool update = false,
}) => RepoExtension(
  id: id,
  name: id,
  displayName: name,
  version: '1.0.0',
  description: 'An example extension',
  category: category,
  updatedAt: '',
  isInstalled: installed,
  installedVersion: installed ? '1.0.0' : null,
  hasUpdate: update,
  registryUrl: 'https://example.com/registry.json',
  registryName: 'Example Repository',
);

final _extensions = [
  _ext('ext-a', 'Example metadata', RepoCategory.metadata),
  _ext(
    'ext-b',
    'Example download',
    RepoCategory.download,
    installed: true,
    update: true,
  ),
  _ext('ext-c', 'Example lyrics', RepoCategory.lyrics, installed: true),
];

class _Repo extends RepoNotifier {
  _Repo(this.entries);

  final List<RepoExtension> entries;
  final installed = <String>[];
  final updated = <String>[];

  @override
  RepoState build() => RepoState(
    isInitialized: true,
    registryUrls: const ['https://example.com/registry.json'],
    extensions: entries,
  );

  @override
  Future<void> initialize(String cacheDir) async {}

  @override
  Future<void> refresh({bool forceRefresh = false}) async {}

  @override
  Future<bool> installExtensionToDefaultPaths(
    String extensionId, {
    String? registryUrl,
  }) async {
    installed.add(extensionId);
    return true;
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

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

Future<_Repo> _pump(
  WidgetTester tester,
  Widget home, {
  required bool mornye,
  required bool desktop,
  List<RepoExtension>? entries,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = desktop
      ? const Size(1400, 1000)
      : const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(paths, (_) async => '/tmp/mornye-test');
  addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
  final repo = _Repo(entries ?? _extensions);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repoProvider.overrideWith(() => repo),
        extensionProvider.overrideWith(_Extensions.new),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  return repo;
}

void main() {
  testWidgets('Mornye desktop store lists rows in one list with small '
      'capsules and no cards', (tester) async {
    final repo = await _pump(
      tester,
      const RepoTab(),
      mornye: true,
      desktop: true,
    );

    expect(find.byType(RepoDesktopRow), findsNWidgets(3));
    expect(find.byType(ExtensionRow), findsNothing);
    expect(find.byType(ExtensionRepoCard), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(find.byKey(const ValueKey('store-toolbar-search')), findsOneWidget);
    // One list: a row names its category in its gray line, with no
    // heading per category.
    expect(find.byKey(const ValueKey('store-desktop-list')), findsOneWidget);
    expect(find.byType(RadioSectionHeading), findsNothing);
    for (final category in ['Metadata', 'Download', 'Lyrics']) {
      expect(
        find.descendant(
          of: find.byType(RepoDesktopRow),
          matching: find.textContaining('$category · v'),
        ),
        findsOneWidget,
        reason: category,
      );
    }
    final row = find.byType(RepoDesktopRow).first;
    expect(tester.getSize(row).height, RepoDesktopRow.height);
    final name = tester.widget<Text>(
      find.descendant(of: row, matching: find.text('Example metadata')),
    );
    expect(name.style?.fontSize, 13);
    final capsule = find.widgetWithText(RepoStoreCapsule, 'Install');
    expect(tester.getSize(capsule).height, RepoStoreCapsule.height);
    expect(find.widgetWithText(RepoStoreCapsule, 'Update'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(RepoDesktopRow).last,
        matching: find.text('Installed'),
      ),
      findsOneWidget,
    );

    await tester.tap(capsule);
    await tester.tap(find.widgetWithText(RepoStoreCapsule, 'Update'));
    await tester.pump();
    expect(repo.installed, ['ext-a']);
    expect(repo.updated, ['ext-b']);

    // A click on the row opens the extension's page.
    await tester.tap(find.text('Example lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(ExtensionDetailsScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye phone store keeps its rows and full search field', (
    tester,
  ) async {
    await _pump(tester, const RepoTab(), mornye: true, desktop: false);
    expect(find.byType(ExtensionRow), findsNWidgets(3));
    expect(find.byType(RepoDesktopRow), findsNothing);
    expect(find.byKey(const ValueKey('store-toolbar-search')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Material desktop store keeps its card grid and searches from '
      'the toolbar', (tester) async {
    await _pump(
      tester,
      const RepoTab(),
      mornye: false,
      desktop: true,
      entries: [
        ..._extensions,
        for (var i = 0; i < 30; i++)
          _ext('ext-$i', 'Example source $i', RepoCategory.utility),
      ],
    );
    expect(find.byKey(const ValueKey('store-desktop-grid')), findsOneWidget);
    expect(find.byType(RepoDesktopRow), findsNothing);
    // The short field ends the toolbar; the phone's bar under the title is
    // gone.
    final field = find.byKey(const ValueKey('store-toolbar-search'));
    expect(field, findsOneWidget);
    expect(find.byType(AppSearchField), findsOneWidget);
    final rest = tester.getRect(field);
    expect(rest.width, 220);
    expect(rest.height, AppSearchField.compactHeight);
    expect(rest.bottom, lessThan(tester.getRect(find.text('All')).top));

    final editable = find.descendant(
      of: field,
      matching: find.byType(EditableText),
    );
    await tester.tap(editable, kind: PointerDeviceKind.mouse);
    await tester.enterText(editable, 'lyrics');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Example lyrics'), findsWidgets);
    expect(find.text('Example metadata'), findsNothing);

    await tester.tap(findByTooltip('Clear'), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Example metadata'), findsWidgets);

    // The field stays where it is while the page scrolls under it.
    final page = tester.getCenter(find.text('Example source 3'));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: page, scrollDelta: const Offset(0, 400)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Example metadata'), findsNothing);
    expect(tester.getRect(field), rest);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mornye in [true, false]) {
    testWidgets('phone store builds visible rows on demand (Mornye $mornye)', (
      tester,
    ) async {
      final entries = [
        for (var i = 0; i < 100; i++)
          _ext('ext-$i', 'Example $i', RepoCategory.utility),
      ];
      await _pump(
        tester,
        const RepoTab(),
        mornye: mornye,
        desktop: false,
        entries: entries,
      );
      final rows = find.byType(ExtensionRow);
      expect(rows.evaluate().length, inExclusiveRange(0, 20));
      expect(find.text('Example 25'), findsNothing);
      final list = find
          .descendant(
            of: find.byType(CustomScrollView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Example 25'),
        500,
        scrollable: list,
      );
      expect(find.text('Example 25'), findsOneWidget);
      expect(rows.evaluate().length, lessThan(20));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Mornye desktop extension page sets a 26 pt name on the page '
      'with its actions in reach', (tester) async {
    await _pump(
      tester,
      ExtensionDetailsScreen(extension: _extensions[2]),
      mornye: true,
      desktop: true,
    );
    final title = tester.widget<Text>(find.text('Example lyrics'));
    expect(title.style?.fontSize, 26);
    expect(find.byType(ExtensionRepoCard), findsNothing);
    expect(find.byType(Card), findsNothing);
    expect(findByTooltip('Uninstall'), findsOneWidget);
    // Plain section headings at 15 pt.
    final about = tester.widget<Text>(find.text('About'));
    expect(about.style?.fontSize, 15);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye desktop extension page installs from its pill', (
    tester,
  ) async {
    final repo = await _pump(
      tester,
      ExtensionDetailsScreen(extension: _extensions[0]),
      mornye: true,
      desktop: true,
    );
    await tester.tap(find.text('Install'));
    await tester.pump();
    expect(repo.installed, ['ext-a']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye phone extension page keeps its card layout', (
    tester,
  ) async {
    await _pump(
      tester,
      ExtensionDetailsScreen(extension: _extensions[2]),
      mornye: true,
      desktop: false,
    );
    expect(find.byType(ExtensionRepoCard), findsWidgets);
    final bar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
    expect(bar.expandedHeight, 200);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
