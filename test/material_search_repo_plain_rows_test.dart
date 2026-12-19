import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/search_results_fixture.dart';

/// Songs with a preview and a quality, so a row could show every control.
class _PreviewResults extends SearchFixtureResults {
  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) async {
    await super.customSearch(
      extensionId,
      query,
      options: options,
      selectedFilter: selectedFilter,
      allowVerificationRetry: allowVerificationRetry,
    );
    state = state.copyWith(
      tracks: [
        for (final track in state.tracks)
          track.isCollection
              ? track
              : track.copyWith(
                  previewUrl: 'https://example.com/preview.mp3',
                  audioQuality: '24-bit/96kHz',
                ),
      ],
    );
  }
}

RepoExtension _ext(String id, String name, {bool installed = false}) =>
    RepoExtension(
      id: id,
      name: id,
      displayName: name,
      version: '1.0.0',
      description: 'An example extension',
      category: RepoCategory.utility,
      updatedAt: '',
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
      _ext('ext-a', 'Example metadata'),
      _ext('ext-b', 'Example lyrics', installed: true),
    ],
  );

  @override
  Future<void> initialize(String cacheDir) async {}

  @override
  Future<void> refresh({bool forceRefresh = false}) async {}
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

Future<void> _pumpRepo(
  WidgetTester tester, {
  required bool mornye,
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(paths, (_) async => '/tmp/mornye-test');
  addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repoProvider.overrideWith(_Repo.new),
        extensionProvider.overrideWith(_Extensions.new),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const RepoTab(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

/// The row that holds [title]: the nearest [InkWell] above it.
Finder _rowOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first;

void main() {
  testWidgets('a Material phone song result is plain with one trailing '
      'control', (tester) async {
    await pumpSearchFixture(
      tester,
      size: const Size(393, 852),
      mornye: false,
      results: _PreviewResults(),
    );
    await tester.scrollUntilVisible(
      find.text('Found track 0'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final row = _rowOf('Found track 0');
    final titleLeft = tester.getTopLeft(find.text('Found track 0')).dx;
    final trailing = find
        .descendant(of: row, matching: find.byType(IconButton))
        .evaluate()
        .where(
          (e) => tester.getTopLeft(find.byWidget(e.widget)).dx > titleLeft,
        );
    expect(trailing, hasLength(1));
    // The preview sits on the cover, before the title.
    expect(
      find.descendant(of: row, matching: find.byTooltip('Play preview')),
      findsOneWidget,
    );
    // Quality is plain text, and no row draws a fill of its own.
    expect(
      find.descendant(of: row, matching: find.textContaining('24-bit/96kHz')),
      findsOneWidget,
    );
    final filled = find.ancestor(
      of: row,
      matching: find.byWidgetPredicate(
        (w) => w is Container && w.decoration is BoxDecoration,
      ),
    );
    expect(filled, findsNothing);
    // Collection rows open their page without a chevron.
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, mornye) in [
    ('Mornye phone', const Size(393, 852), true),
    ('Material tablet', const Size(800, 1280), false),
  ]) {
    testWidgets('$name search results keep their grouped rows', (tester) async {
      await pumpSearchFixture(
        tester,
        size: size,
        mornye: mornye,
        results: _PreviewResults(),
      );
      if (!mornye) {
        expect(find.byIcon(Icons.chevron_right), findsWidgets);
      }
      final groupFill = find.byWidgetPredicate(
        (w) =>
            (w is Container && w.decoration is BoxDecoration) ||
            (w is Material && w.color != null && w.color!.a > 0),
      );
      expect(
        find.ancestor(of: _rowOf('Found album 0'), matching: groupFill),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material phone Repo row has no version pill or filled group', (
    tester,
  ) async {
    await _pumpRepo(tester, mornye: false);
    expect(find.byType(ExtensionRow), findsNWidgets(2));
    expect(find.byType(SliverSettingsGroup), findsNothing);
    for (final name in ['Example metadata', 'Example lyrics']) {
      final row = find.ancestor(
        of: find.text(name),
        matching: find.byType(ExtensionRow),
      );
      final version = find.descendant(of: row, matching: find.text('v1.0.0'));
      expect(version, findsOneWidget);
      expect(
        find.ancestor(
          of: version,
          matching: find.byWidgetPredicate(
            (w) => w is Container && w.decoration is BoxDecoration,
          ),
        ),
        findsNothing,
      );
    }
    // Installed is a quiet check, not an outlined button.
    expect(find.text('Installed'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Material tablet Repo keeps its grouped rows', (tester) async {
    await _pumpRepo(tester, mornye: false, size: const Size(800, 1280));
    expect(find.byType(SliverSettingsGroup), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
