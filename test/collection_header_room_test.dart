import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_header_actions.dart';

const _cover = ValueKey('cover');
const _actions = ValueKey('actions');

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);

  void replace(LibraryCollectionsState value) => state = value;
}

class _Loved extends LibraryCollectionsState {
  _Loved() : super(loved: []);

  int checks = 0;

  @override
  bool isLoved(Track track) {
    checks++;
    return true;
  }
}

final _tracks = [
  for (var i = 0; i < 10; i++)
    Track(
      id: 'example-$i',
      name: 'Song $i',
      artistName: 'Example Artist',
      albumName: 'Example Album',
      duration: 180,
    ),
];

/// The floating player and navigation bar a phone or tablet page scrolls
/// under, as the shell passes them on.
const _chrome = 170.0;

/// The header's own title, not the bar's.
final _title = find.byWidgetPredicate(
  (widget) =>
      widget is Text && widget.data == 'Example Album' && widget.maxLines == 3,
);

/// A collection page in a window of [size] dp. Phones and tablets get the
/// status bar and the floating chrome as padding.
Future<void> _pump(
  WidgetTester tester,
  Size size, {
  bool computer = false,
  bool coverless = false,
  bool mornye = false,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  if (!computer) {
    tester.view.padding = const FakeViewPadding(top: 24, bottom: _chrome);
  }
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    ProviderScope(
      overrides: [libraryCollectionsProvider.overrideWith(_Collections.new)],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              AlbumDetailHeader(
                title: 'Example Album',
                subtitle: const Text('Example Artist'),
                expandedHeight: 534,
                showTitleInAppBar: false,
                background: const ColoredBox(color: Colors.transparent),
                blurAndScrimBackground: !coverless,
                coverBuilder: (context, size) =>
                    const SizedBox.expand(key: _cover),
                actions: CollectionHeaderActions(
                  key: _actions,
                  tracks: _tracks,
                  onLoveAll: () {},
                  downloadIcon: Icons.download_rounded,
                  onDownloadAll: () async {},
                  addToPlaylistIcon: Icons.add_rounded,
                  onAddToPlaylist: () {},
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 2000)),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a header rebuild reuses the current favorite check', (
    tester,
  ) async {
    await _pump(tester, const Size(430, 920));
    final header = tester.element(find.byKey(_actions));
    bool? favorite() => tester
        .widgetList<HeaderCircleButton>(
          find.descendant(
            of: find.byKey(_actions),
            matching: find.byType(HeaderCircleButton),
          ),
        )
        .singleWhere((button) => button.selected != null)
        .selected;
    final collections =
        ProviderScope.containerOf(
              header,
              listen: false,
            ).read(libraryCollectionsProvider.notifier)
            as _Collections;
    final loved = _Loved();
    collections.replace(loved);
    await tester.pump();
    expect(favorite(), isTrue);
    expect(loved.checks, _tracks.length);
    header.markNeedsBuild();
    await tester.pump();
    expect(loved.checks, _tracks.length);
    collections.replace(LibraryCollectionsState());
    await tester.pump();
    expect(favorite(), isFalse);
  });

  testWidgets('a landscape tablet sets the details beside the cover, '
      'above the floating chrome', (tester) async {
    // A landscape tablet at the largest interface size.
    await _pump(tester, const Size(820, 513));
    await tester.pump();
    final cover = tester.getRect(find.byKey(_cover));
    final title = tester.getRect(_title);
    expect(title.left, greaterThan(cover.right));
    expect(cover.width, lessThanOrEqualTo(513 * 0.4));
    expect(
      tester.getRect(find.byKey(_actions)).bottom,
      lessThanOrEqualTo(513 - _chrome),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short portrait page gives way with its cover', (tester) async {
    await _pump(tester, const Size(360, 560));
    await tester.pump();
    final cover = tester.getRect(find.byKey(_cover));
    // The details stay under the cover, and the actions above the chrome.
    expect(tester.getRect(_title).top, greaterThan(cover.bottom));
    expect(cover.width, lessThan(200));
    expect(
      tester.getRect(find.byKey(_actions)).bottom,
      lessThanOrEqualTo(560 - _chrome),
    );
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(393, 852), const Size(820, 513)]) {
    testWidgets('a coverless header keeps the bar circles apart from it '
        '(${size.width.toInt()} dp wide)', (tester) async {
      await _pump(tester, size, coverless: true);
      await tester.pump();
      final back = find.byType(BarBackButton);
      expect(back, findsOneWidget);
      final circle = tester
          .widget<Material>(
            find.descendant(of: back, matching: find.byType(Material)).first,
          )
          .color!;
      // The backdrop is the first layer of the header's space.
      final backdrop = tester
          .widget<ColoredBox>(
            find
                .descendant(
                  of: find.byType(FlexibleSpaceBar),
                  matching: find.byType(ColoredBox),
                )
                .first,
          )
          .color;
      final lighter = circle.computeLuminance() > backdrop.computeLuminance()
          ? (circle, backdrop)
          : (backdrop, circle);
      final ratio =
          (lighter.$1.computeLuminance() + 0.05) /
          (lighter.$2.computeLuminance() + 0.05);
      expect(ratio, greaterThan(1.25));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tall phone keeps its full cover', (tester) async {
    await _pump(tester, const Size(393, 852));
    await tester.pump();
    final cover = tester.getRect(find.byKey(_cover));
    expect(cover.width, materialHeaderCoverSize(393));
    expect(tester.getRect(_title).top, greaterThan(cover.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the smallest computer window keeps the header actions whole', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    // The page beside the sidebar of an 800 x 600 window at the largest
    // interface size.
    await _pump(tester, const Size(519, 461), computer: true);
    await tester.pump();
    expect(tester.takeException(), isNull);
    final add = find.byWidgetPredicate(
      (widget) =>
          widget is HeaderCircleButton && widget.tooltip == 'Add to Playlist',
    );
    expect(add, findsOneWidget);
    expect(tester.getRect(add).right, lessThanOrEqualTo(519));
    expect(
      tester.getSize(find.byKey(_cover)).height,
      lessThanOrEqualTo(461 * 0.4),
    );
  });

  // The pane of the smallest window at the default size, then at the
  // largest interface size.
  for (final (width, below) in [(592.0, false), (519.0, true)]) {
    testWidgets('a Mornye computer header ${below ? 'sets its actions under '
                  'the cover' : 'keeps its actions beside the cover'} '
        '($width dp pane)', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await _pump(tester, Size(width, 461), computer: true, mornye: true);
      await tester.pump();
      expect(tester.takeException(), isNull);
      final cover = tester.getRect(find.byKey(_cover));
      final actions = tester.getRect(find.byKey(_actions));
      if (below) {
        expect(actions.top, greaterThan(cover.bottom));
      } else {
        expect(actions.left, greaterThan(cover.right));
      }
      expect(actions.right, lessThanOrEqualTo(width));
    });
  }
}
