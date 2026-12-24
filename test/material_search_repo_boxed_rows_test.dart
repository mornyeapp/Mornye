import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/animation_utils.dart' show SkeletonBox;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/scroll_rebuilds.dart';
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
  _Repo({this.loading = false});

  /// Still fetching the catalog, with nothing listed yet.
  final bool loading;

  @override
  RepoState build() => RepoState(
    isInitialized: true,
    isLoading: loading,
    registryUrls: const ['https://example.com/registry.json'],
    extensions: loading
        ? const []
        : [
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
  bool loading = false,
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
        repoProvider.overrideWith(() => _Repo(loading: loading)),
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

class _NoFeed extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Recents extends RecentAccessNotifier {
  @override
  RecentAccessState build() => RecentAccessState(
    isLoaded: true,
    items: [
      for (var i = 0; i < 3; i++)
        RecentAccessItem(
          id: 'recent-$i',
          name: 'Recent $i',
          type: RecentAccessType.artist,
          accessedAt: DateTime(2026, 1, 20 - i),
          providerId: 'example',
        ),
    ],
  );
}

/// Search on a Material phone with nothing typed, no feed and three
/// recents.
Future<void> _pumpRecents(
  WidgetTester tester, {
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              searchProvider: 'example',
              hasSearchedBefore: true,
            ),
          ),
        ),
        extensionProvider.overrideWith(() => SearchFixtureExtensions()),
        exploreProvider.overrideWith(_NoFeed.new),
        downloadHistoryProvider.overrideWith(_History.new),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => <String>{},
        ),
        downloadQueueLookupProvider.overrideWith(
          (ref) => DownloadQueueState().lookup,
        ),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(null),
        ),
        recentAccessProvider.overrideWith(_Recents.new),
        trackProvider.overrideWith(SearchFixtureResults.new),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: HomeTab(mode: HomeTabMode.search)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The row that holds [title]: the nearest [InkWell] above it.
Finder _rowOf(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first;

/// The box of a connected run around the row holding [title]: a filled
/// [Material] with rounded corners.
Material _boxOf(WidgetTester tester, String title) => tester.widget<Material>(
  find
      .ancestor(
        of: find.text(title),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Material &&
              w.color != null &&
              (w.shape is RoundedRectangleBorder || w.borderRadius != null),
        ),
      )
      .first,
);

/// Expects the row holding [title] boxed in the quiet group fill, with the
/// corners of its place in the run.
void _expectBoxed(
  WidgetTester tester,
  String title, {
  required bool first,
  required bool last,
}) {
  final context = tester.element(find.text(title));
  final box = _boxOf(tester, title);
  final shape = box.shape;
  expect(box.color, settingsGroupColor(context));
  expect(
    shape is RoundedRectangleBorder ? shape.borderRadius : box.borderRadius,
    connectedRowRadius(context, first: first, last: last),
  );
}

void main() {
  testWidgets('Material phone search results are boxed connected runs', (
    tester,
  ) async {
    await pumpSearchFixture(
      tester,
      size: const Size(393, 852),
      mornye: false,
      results: _PreviewResults(),
    );
    // Each section is one run: large corners at its ends, small between.
    _expectBoxed(tester, 'Found artist 0', first: true, last: false);
    _expectBoxed(tester, 'Found artist 1', first: false, last: true);
    final gap =
        tester.getTopLeft(_rowOf('Found artist 1')).dy -
        tester.getBottomLeft(_rowOf('Found artist 0')).dy;
    expect(gap, 2);
    // Navigation rows keep their quiet arrow.
    expect(
      find.descendant(
        of: _rowOf('Found album 0'),
        matching: find.byWidgetPredicate(
          (w) => w is AppIcon && w.icon == Icons.chevron_right,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material phone song result keeps one trailing control', (
    tester,
  ) async {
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
    // Quality is plain text in the one supporting line.
    expect(
      find.descendant(of: row, matching: find.textContaining('24-bit/96kHz')),
      findsOneWidget,
    );
    _expectBoxed(tester, 'Found track 0', first: true, last: false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Material tablet takes the phone boxed runs', (tester) async {
    await pumpSearchFixture(
      tester,
      size: const Size(800, 1280),
      mornye: false,
      results: _PreviewResults(),
    );
    _expectBoxed(tester, 'Found album 0', first: true, last: false);
    expect(
      find.descendant(
        of: _rowOf('Found album 0'),
        matching: find.byWidgetPredicate(
          (w) => w is AppIcon && w.icon == Icons.chevron_right,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, mornye) in [
    ('Mornye phone', const Size(393, 852), true),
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

  testWidgets('Material phone recent searches are one boxed run', (
    tester,
  ) async {
    await _pumpRecents(tester);
    _expectBoxed(tester, 'Recent 0', first: true, last: false);
    _expectBoxed(tester, 'Recent 1', first: false, last: false);
    _expectBoxed(tester, 'Recent 2', first: false, last: true);
    // Dismiss stays the row's one control.
    final row = find.ancestor(
      of: find.text('Recent 0'),
      matching: find.byType(ConnectedGroupRow),
    );
    expect(
      find.descendant(of: row, matching: find.byType(AppIconButton)),
      findsOneWidget,
    );
    expect(
      tester
          .widget<AppIconButton>(
            find.descendant(of: row, matching: find.byType(AppIconButton)),
          )
          .tooltip,
      'Dismiss',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling keeps the recent search rows until columns change', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pumpRecents(tester, size: const Size(1000, 300));
    final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final first = find.text('Recent 0');
    final second = find.text('Recent 1');
    expect(tester.getTopLeft(first).dy, tester.getTopLeft(second).dy);
    final initial = tester.getTopLeft(first);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is ConnectedGroupRow) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var frame = 1; frame <= 10; frame++) {
      list.position.jumpTo(frame * 2);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.getTopLeft(first).dy, lessThan(initial.dy));
    expect(builds, 0);
    tester.view.physicalSize = const Size(800, 300);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(second).dy,
      greaterThan(tester.getTopLeft(first).dy),
    );
  });

  for (final desktop in [true, false]) {
    testWidgets('recent searches run side by side, read across, on a wide '
        'computer pane, not a tablet (desktop: $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _pumpRecents(tester, size: const Size(1000, 800));
      Rect box(String title) => tester.getRect(
        find
            .ancestor(
              of: find.text(title),
              matching: find.byType(ConnectedGroupRow),
            )
            .first,
      );
      Rect fill(String title) => tester.getRect(
        find
            .ancestor(of: find.text(title), matching: find.byType(Material))
            .first,
      );
      if (desktop) {
        // Two runs 16 apart: Recent 1 beside Recent 0, Recent 2 under it.
        expect(box('Recent 1').top, box('Recent 0').top);
        expect(fill('Recent 1').left - fill('Recent 0').right, 16);
        expect(box('Recent 2').left, box('Recent 0').left);
        expect(box('Recent 2').top, greaterThan(box('Recent 0').top));
        _expectBoxed(tester, 'Recent 0', first: true, last: false);
        _expectBoxed(tester, 'Recent 1', first: true, last: true);
        _expectBoxed(tester, 'Recent 2', first: false, last: true);
      } else {
        expect(box('Recent 1').left, box('Recent 0').left);
        expect(box('Recent 1').top, greaterThan(box('Recent 0').top));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('scrolling the Material Store keeps mounted titles', (
    tester,
  ) async {
    await _pumpRepo(tester, mornye: false, size: const Size(393, 360));
    await expectStableTitlesWhileScrolling(tester, {
      'Example metadata',
      'Example lyrics',
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Material phone Repo row is boxed, with a plain version', (
    tester,
  ) async {
    await _pumpRepo(tester, mornye: false);
    expect(find.byType(ExtensionRow), findsNWidgets(2));
    expect(find.byType(SliverSettingsGroup), findsOneWidget);
    _expectBoxed(tester, 'Example metadata', first: true, last: false);
    _expectBoxed(tester, 'Example lyrics', first: false, last: true);
    // Install stays the row's compact tonal pill.
    expect(find.widgetWithText(FilledButton, 'Install'), findsOneWidget);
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

  /// Expects the phone's row content: a plain version, a compact tonal
  /// Install and a quiet Installed.
  void expectPhoneRows(WidgetTester tester) {
    final install = find.widgetWithText(FilledButton, 'Install');
    expect(install, findsOneWidget);
    expect(tester.getSize(install).height, 48);
    final version = find.descendant(
      of: find.ancestor(
        of: find.text('Example metadata'),
        matching: find.byType(ExtensionRow),
      ),
      matching: find.text('v1.0.0'),
    );
    expect(
      find.ancestor(
        of: version,
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.decoration is BoxDecoration,
        ),
      ),
      findsNothing,
    );
    expect(find.text('Installed'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
  }

  testWidgets('a portrait Material tablet Repo takes the phone rows in one '
      'run', (tester) async {
    await _pumpRepo(tester, mornye: false, size: const Size(800, 1280));
    expect(find.byType(SliverSettingsGroup), findsOneWidget);
    _expectBoxed(tester, 'Example metadata', first: true, last: false);
    _expectBoxed(tester, 'Example lyrics', first: false, last: true);
    expectPhoneRows(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a landscape Material tablet Repo sets two runs side by side', (
    tester,
  ) async {
    await _pumpRepo(tester, mornye: false, size: const Size(1280, 800));
    expect(find.byType(SliverSettingsGroup), findsNWidgets(2));
    _expectBoxed(tester, 'Example metadata', first: true, last: true);
    _expectBoxed(tester, 'Example lyrics', first: true, last: true);
    final left = tester.getTopLeft(_rowOf('Example metadata'));
    final right = tester.getTopLeft(_rowOf('Example lyrics'));
    expect(right.dy, left.dy);
    expect(right.dx, greaterThan(left.dx + 400));
    expectPhoneRows(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Material computer Repo keeps its grid of phone rows', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await _pumpRepo(tester, mornye: false, size: const Size(1280, 800));
    expect(find.byKey(const ValueKey('store-desktop-grid')), findsOneWidget);
    final left = tester.getTopLeft(_rowOf('Example metadata'));
    final right = tester.getTopLeft(_rowOf('Example lyrics'));
    expect(right.dy, left.dy);
    expectPhoneRows(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a landscape Material tablet Repo loads in two runs', (
    tester,
  ) async {
    await _pumpRepo(
      tester,
      mornye: false,
      size: const Size(1280, 800),
      loading: true,
    );
    final runs = find.descendant(
      of: find.byType(Row),
      matching: find.byType(SettingsGroup),
    );
    expect(runs, findsNWidgets(2));
    expect(tester.getTopLeft(runs.first).dy, tester.getTopLeft(runs.last).dy);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mornye in [false, true]) {
    testWidgets('a ${mornye ? 'Mornye' : 'Material'} phone Repo loads with '
        'the loaded rows\' action', (tester) async {
      await _pumpRepo(tester, mornye: mornye, loading: true);
      Finder box(double width, double height) => find.byWidgetPredicate(
        (w) => w is SkeletonBox && w.width == width && w.height == height,
      );
      // No full-size button block: the phone row's compact pill (Material)
      // or small capsule (Mornye).
      expect(box(108, 48), findsNothing);
      expect(box(mornye ? 72 : 76, mornye ? 30 : 36), findsNWidgets(6));
      if (!mornye) {
        // The plain version follows the name, as the loaded row's does.
        final name = tester.getRect(box(110, 16).first);
        final version = tester.getRect(box(36, 12).first);
        expect(version.left - name.right, lessThan(16));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a Mornye phone Repo keeps its rows on the page', (tester) async {
    await _pumpRepo(tester, mornye: true);
    expect(find.byType(ExtensionRow), findsNWidgets(2));
    expect(find.byType(SliverSettingsGroup), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
