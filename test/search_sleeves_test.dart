import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_button.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_face.dart';
import 'package:mornye/widgets/search_sleeves/sleeve_stack.dart';

import 'support/search_results_fixture.dart';
import 'support/tooltip_finder.dart';

final _l10n = AppLocalizationsEn();

const _phone = Size(411, 900);
const _computer = Size(1280, 800);

const _settings = AppSettings(
  searchProvider: 'example',
  hasSearchedBefore: true,
  askQualityBeforeDownload: false,
  searchStrokeHintSeen: true,
  coverSearch: true,
);

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    isInitialized: true,
    extensions: [
      Extension(
        id: 'example',
        name: 'example',
        displayName: 'Example',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasMetadataProvider: true,
        hasDownloadProvider: true,
        searchBehavior: SearchBehavior(
          enabled: true,
          filters: searchFixtureAllFilters,
        ),
      ),
      Extension(
        id: 'other',
        name: 'other',
        displayName: 'Other example',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        hasMetadataProvider: true,
        searchBehavior: SearchBehavior(enabled: true),
      ),
    ],
  );
}

/// Takes songs in without downloading them.
class _Queue extends DownloadQueueNotifier {
  final asked = <List<String>>[];
  final dismissed = <String>[];

  @override
  DownloadQueueState build() => const DownloadQueueState();

  void set(List<DownloadItem> items) => state = state.copyWith(items: items);

  void _add(List<Track> tracks) {
    asked.add([for (final track in tracks) track.id]);
    set([
      ...state.items,
      for (final track in tracks)
        DownloadItem(
          id: 'item-${track.id}',
          track: track,
          service: 'example',
          createdAt: DateTime(2026),
        ),
    ]);
  }

  @override
  String addToQueue(
    Track track,
    String service, {
    String? qualityOverride,
    String? playlistName,
    int? playlistPosition,
    bool keepBoth = false,
  }) {
    _add([track]);
    return 'item-${track.id}';
  }

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) => _add(tracks);

  @override
  void dismissItem(String id) {
    dismissed.add(id);
    set([
      for (final item in state.items)
        if (item.id != id) item,
    ]);
  }
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();

  @override
  Future<DownloadHistoryItem?> findExistingTrackAsync(
    HistoryLookupRequest request,
  ) async => null;
}

final _recent = [
  for (final name in ['First visit', 'Second visit', 'Third visit'])
    RecentAccessItem(
      id: name,
      name: name,
      type: RecentAccessType.album,
      accessedAt: DateTime(2026),
      providerId: 'example',
    ),
];

Future<_Queue> _pump(
  WidgetTester tester, {
  Size size = _phone,
  bool desktop = false,
  bool mornye = false,
  bool search = true,
  AppSettings settings = _settings,
  SearchFixtureResults? results,
}) async {
  final queue = _Queue();
  await pumpSearchFixture(
    tester,
    size: size,
    mornye: mornye,
    desktop: desktop,
    settings: settings,
    results: results ?? SearchFixtureResults(songCount: 6),
    extensions: _Extensions.new,
    history: _History.new,
    recent: _recent,
    search: search,
    queue: (ref) => ref.watch(downloadQueueProvider.select((s) => s.lookup)),
    overrides: [downloadQueueProvider.overrideWith(() => queue)],
  );
  return queue;
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(HomeTab)));

/// The one button of the closed sleeve named [name].
Finder _button(String does, String name) => find.byWidgetPredicate(
  (w) => w is SleeveRoundButton && w.label == '$does: $name',
);

/// The stack of what was found; the songs opened last wait under it.
final _answers = find.byWidgetPredicate(
  (w) => w is SleeveStack && w.onPicked != null,
);

SleeveStack _stack(WidgetTester tester) => tester.widget(_answers);

/// Whether a touch on [name] reaches the sleeve it stands on.
bool _reachable(WidgetTester tester, String name) {
  for (final element in find.text(name).evaluate()) {
    final box = element.renderObject! as RenderBox;
    final hit = tester.hitTestOnBinding(
      box.localToGlobal(box.size.center(Offset.zero)),
    );
    final face = element.findAncestorWidgetOfExactType<SleeveFace>();
    if (hit.path.any(
      (entry) =>
          entry.target is RenderObject &&
          tester
              .renderObjectList(
                find.descendant(
                  of: find.byWidget(face!),
                  matching: find.byType(InkWell),
                ),
              )
              .contains(entry.target),
    )) {
      return true;
    }
  }
  return false;
}

void main() {
  testWidgets('the field opens the songs opened last, and Back leads home', (
    tester,
  ) async {
    await _pump(tester, search: false);
    expect(find.text(_l10n.mornyeSearch), findsOneWidget);
    expect(find.text('First visit'), findsOneWidget);
    final resting = tester.getRect(find.byType(TextField));

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(tester.getRect(find.byType(TextField)).top, lessThan(resting.top));
    expect(_reachable(tester, 'First visit'), isTrue);
    expect(find.text(_l10n.searchPasteLink), findsOneWidget);
    expect(find.text(_l10n.searchImportList), findsOneWidget);

    await tester.tap(findByTooltip(_l10n.actionDismiss).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('First visit'), findsNothing);
    expect(_reachable(tester, 'Second visit'), isTrue);

    await tester.tap(findByTooltip('Back'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.getRect(find.byType(TextField)), resting);
    expect(find.text(_l10n.searchPasteLink), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one sleeve stands open, and a touch opens another', (
    tester,
  ) async {
    await _pump(tester);
    expect(_stack(tester).axis, Axis.vertical);
    expect(_stack(tester).open, 0);
    expect(find.text(_l10n.dialogDownload).hitTestable(), findsOneWidget);
    final below = tester.getTopLeft(find.text('Found track 2')).dy;

    await tester.tap(find.text('Found track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(_stack(tester).open, 1);
    // The first closed, so the third still lies under the open one.
    expect(tester.getTopLeft(find.text('Found track 2')).dy, below);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the one button downloads, stops and tries again', (
    tester,
  ) async {
    final queue = await _pump(tester);
    await tester.tap(
      _button(_l10n.dialogDownload, 'Found track 1').hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(queue.asked, [
      ['track-1'],
    ]);
    // The sleeve itself says so.
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Found track 1'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.desktopDownloadsQueued), findsOneWidget);

    final item = queue.state.items.single;
    queue.set([
      item.copyWith(status: DownloadStatus.downloading, progress: .42),
    ]);
    // The fill runs in waves for as long as the song comes in.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('42%'), findsWidgets);
    queue.set([item.copyWith(status: DownloadStatus.failed)]);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.dialogRetry), findsOneWidget);

    queue.set([
      item.copyWith(status: DownloadStatus.downloading, progress: .5),
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(
      find
          .byWidgetPredicate(
            (w) => w is SleevePillButton && w.action == SleeveAction.loading,
          )
          .hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(queue.dismissed, ['item-track-1']);
    expect(find.text(_l10n.dialogDownload).hitTestable(), findsOneWidget);
  });

  testWidgets('a hold that slides takes several songs', (tester) async {
    final queue = await _pump(tester);
    final from = tester.getCenter(find.text('Found track 1'));
    final to = tester.getCenter(find.text('Found track 3'));
    final hand = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 1; i <= 8; i++) {
      await hand.moveTo(Offset.lerp(from, to, i / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('3'), findsOneWidget);
    await hand.up();
    await tester.pumpAndSettle();
    expect(queue.asked, [
      ['track-1', 'track-2', 'track-3'],
    ]);
    // The sleeves themselves say so.
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('says once that a stroke takes several', (tester) async {
    await _pump(
      tester,
      search: false,
      settings: _settings.copyWith(searchStrokeHintSeen: false),
    );
    bool seen() =>
        _container(tester).read(settingsProvider).searchStrokeHintSeen;
    await tester.enterText(find.byType(TextField), 'Example');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Found track 1'), findsOneWidget);
    expect(seen(), isFalse);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_l10n.searchHoldToTake), findsOneWidget);
    expect(seen(), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('a scrolled stack leaves as it stood', (tester) async {
    await _pump(tester, results: SearchFixtureResults(count: 30));
    await tester.drag(_answers, const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Back'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    expect(_answers, findsOneWidget);
    await tester.pumpAndSettle();
    expect(_answers, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing found leads to the other extension', (tester) async {
    await _pump(tester, results: SearchFixtureResults(count: 0, songCount: 0));
    expect(find.text(_l10n.searchTryProvider('Other example')), findsOneWidget);
    await tester.tap(find.text(_l10n.searchTryProvider('Other example')));
    await tester.pumpAndSettle();
    expect(_container(tester).read(settingsProvider).searchProvider, 'other');
  });

  testWidgets('a search that runs shows one turning shape', (tester) async {
    await _pump(tester, results: SearchFixtureResults(holdLoading: true));
    expect(find.byType(AppLoadingIndicator), findsOneWidget);
    expect(_answers, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a computer sets the sleeves side by side and works by keys', (
    tester,
  ) async {
    final queue = await _pump(tester, size: _computer, desktop: true);
    expect(_stack(tester).axis, Axis.horizontal);
    expect(find.text(_l10n.searchKeyChoose), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(_stack(tester).open, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_stack(tester).open, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(queue.asked, [
      ['track-1'],
    ]);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_l10n.searchKeyChoose), findsNothing);
    expect(find.text('Found track 1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the keys under the sleeves say what they do', (tester) async {
    await _pump(tester, size: _computer, desktop: true);
    Finder enterDoes(String what) => find.descendant(
      of: find.ancestor(of: find.text('Enter'), matching: find.byType(Row)),
      matching: find.text(what),
    );
    expect(enterDoes(_l10n.dialogDownload), findsOneWidget);
    // These songs have no preview.
    expect(find.text('Space'), findsNothing);

    // Past the six songs stand the artists, whose button opens them.
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    expect(find.text('Found artist 0').hitTestable(), findsOneWidget);
    expect(enterDoes(_l10n.desktopMenuOpen), findsOneWidget);
    expect(enterDoes(_l10n.dialogDownload), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(enterDoes(_l10n.dialogDownload), findsOneWidget);
  });

  testWidgets('a mouse takes several songs by dragging', (tester) async {
    final queue = await _pump(tester, size: _computer, desktop: true);
    final from = tester.getCenter(find.text('Found track 1'));
    final to = tester.getCenter(find.text('Found track 3'));
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 8; i++) {
      await mouse.moveTo(Offset.lerp(from, to, i / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('3'), findsOneWidget);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(queue.asked, [
      ['track-1', 'track-2', 'track-3'],
    ]);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.desktop());

  for (final (form, size, axis) in [
    ('a tablet on its side', const Size(1180, 820), Axis.horizontal),
    ('a tablet held upright', const Size(820, 1180), Axis.vertical),
    ('a phone on its side', const Size(850, 392), Axis.vertical),
    ('a small phone', const Size(320, 568), Axis.vertical),
  ]) {
    testWidgets('fits $form, also with large text', (tester) async {
      for (final scale in [1.0, 1.8]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pump(tester, size: size);
        expect(_stack(tester).axis, axis);
        expect(find.text('Found track 1'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$form at $scale');
      }
    });
  }

  testWidgets('without motion everything stands at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester);
    await tester.tap(find.text('Found track 1'), warnIfMissed: false);
    await tester.pump();
    await tester.pump();
    expect(_stack(tester).open, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the setting, and in Mornye, there are no sleeves', (
    tester,
  ) async {
    await _pump(tester, settings: _settings.copyWith(coverSearch: false));
    expect(find.byType(SleeveStack), findsNothing);
    expect(find.textContaining('Found'), findsWidgets);

    await _pump(tester, mornye: true);
    expect(find.byType(SleeveStack), findsNothing);
    expect(find.textContaining('Found'), findsWidgets);
  });
}
