import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/download_from/download_from_sheet.dart';
import 'package:mornye/widgets/download_from/last_quality.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';

import 'support/shelf_fixture.dart';

Extension _source(
  String name,
  List<String> qualities, {
  bool enabled = true,
  bool health = false,
}) =>
    shelfCopy(
      shelfOffer(name, ['download'], installed: '1.4.0'),
      enabled: enabled,
      download: true,
      health: health,
    ).copyWith(
      qualityOptions: [
        for (final quality in qualities)
          QualityOption(id: quality.toLowerCase(), label: quality),
      ],
    );

final _two = [
  _source('First', ['Full', 'Middle', 'Small'], health: true),
  _source('Second', ['Tape', 'Disc'], health: true),
];

const _repo = RepoState(isInitialized: true, registryUrls: [shelfRegistry]);

Finder _line(String id) => find.byKey(ValueKey('download-from-$id'));

void main() {
  final picked = <(String, String)>[];

  Future<(ShelfRepo, ShelfInstalled)> page(
    WidgetTester tester, {
    List<Extension>? copies,
    RepoState repo = _repo,
    Size size = shelfPhone,
    bool computer = false,
    bool still = false,
    double text = 1,
    Locale locale = const Locale('en'),
    Widget Function(BuildContext context, VoidCallback open)? row,
    Iterable<String?>? covers,
    Map<String, ExtensionHealthStatus> health = const {},
  }) async {
    picked.clear();
    void open(BuildContext context) => DownloadServicePicker.show(
      context,
      trackName: 'Quiet line',
      artistName: 'Kite Weather',
      covers: covers,
      onSelect: (quality, service) => picked.add((quality, service)),
    );
    final providers = await pumpShelf(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => row == null
              ? Center(
                  child: TextButton(
                    onPressed: () => open(context),
                    child: const Text('Open'),
                  ),
                )
              : row(context, () => open(context)),
        ),
      ),
      copies: copies ?? _two,
      repo: repo,
      size: size,
      computer: computer,
      still: still,
      text: text,
      locale: locale,
      health: health,
    );
    return providers;
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a pick shows before the sheet closes, and once only', (
    tester,
  ) async {
    await page(tester);
    await open(tester);
    expect(find.text('Quiet line'), findsOneWidget);
    expect(find.text('Kite Weather'), findsOneWidget);
    expect(find.text('Download from First'), findsOneWidget);
    final marked = tester.widget<Material>(_line('full')).color;
    expect(tester.widget<Material>(_line('middle')).color, isNot(marked));
    await tester.tap(_line('middle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byType(DownloadFromSheet), findsOneWidget);
    expect(picked, isEmpty);
    // The marked line stays the marked one until the sheet is gone.
    expect(tester.widget<Material>(_line('full')).color, marked);
    await tester.tap(_line('small'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadFromSheet), findsNothing);
    expect(picked, [('middle', 'first')]);
  });

  testWidgets('a pick counts when the sheet is closed before it shows', (
    tester,
  ) async {
    await page(tester);
    await open(tester);
    await tester.tap(_line('small'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DownloadFromSheet), findsNothing);
    expect(picked, [('small', 'first')]);
  });

  testWidgets('every line of a long list comes up', (tester) async {
    await page(
      tester,
      copies: [
        _source('First', [for (var i = 0; i < 16; i++) 'Quality $i']),
      ],
    );
    await open(tester);
    final last = _line('quality 15');
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    final shown = tester.widgetList<Opacity>(
      find.ancestor(of: last, matching: find.byType(Opacity)),
    );
    expect(shown.map((it) => it.opacity), everyElement(1));
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(picked, [('quality 15', 'first')]);
  });

  testWidgets('another extension brings its own qualities', (tester) async {
    await page(tester);
    await open(tester);
    final tall = tester.getSize(find.byType(DownloadFromSheet)).height;
    await tester.tap(find.text('Second'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // The old words are still on their way out.
    expect(find.text('Full'), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('Full'), findsNothing);
    expect(find.text('Download from Second'), findsOneWidget);
    expect(
      tester.getSize(find.byType(DownloadFromSheet)).height,
      lessThan(tall),
    );
    await tester.tap(_line('disc'));
    await tester.pumpAndSettle();
    expect(picked, [('disc', 'second')]);
  });

  testWidgets('many extensions keep their names whole', (tester) async {
    const names = [
      'Example Radio',
      'Two',
      'Three',
      'Four',
      'Five',
      'Sixth One',
    ];
    await page(
      tester,
      copies: [
        for (final name in names) _source(name, ['Full']),
      ],
    );
    await open(tester);
    for (final name in names) {
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(name), matching: find.byType(RichText)),
      );
      expect(text.didExceedMaxLines, isFalse, reason: name);
    }
    // The icons stand in one line, whether a name takes one line or two.
    final icons = find.byType(ShelfIconBox);
    expect(icons, findsNWidgets(names.length));
    final top = tester.getTopLeft(icons.first).dy;
    for (var i = 1; i < names.length; i++) {
      expect(tester.getTopLeft(icons.at(i)).dy, top);
    }
  });

  testWidgets('a long description gets its second line without a jump', (
    tester,
  ) async {
    await page(
      tester,
      copies: [
        _two.first,
        _two.last.copyWith(
          qualityOptions: [
            const QualityOption(
              id: 'tape',
              label: 'Tape',
              description:
                  'The best this service has, saved as it comes, or the next '
                  'best one where a song does not have it',
            ),
          ],
        ),
      ],
    );
    await open(tester);
    double height(String id) => tester.getSize(_line(id)).height;
    final short = height('full');
    await tester.tap(find.text('Second'));
    var last = short;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final now = height('tape');
      expect(now - last, inInclusiveRange(-.01, 8));
      last = now;
    }
    await tester.pumpAndSettle();
    expect(height('tape'), last);
    expect(last, greaterThan(short + 10));
  });

  testWidgets('the quality picked last from an extension is the marked one', (
    tester,
  ) async {
    await page(tester);
    Color ground(String id) => tester.widget<Material>(_line(id)).color!;
    await open(tester);
    final strong = ground('full');
    expect(ground('small'), isNot(strong));
    await tester.tap(_line('small'));
    await tester.pumpAndSettle();
    await open(tester);
    expect(ground('small'), strong);
    expect(ground('full'), isNot(strong));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DownloadFromSheet)),
    );
    expect(container.read(lastQualityProvider), {'first': 'small'});
    // It is still known after a restart.
    final next = ProviderContainer();
    addTearDown(next.dispose);
    next.read(lastQualityProvider);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect(next.read(lastQualityProvider), {'first': 'small'});
  });

  testWidgets(
    'it opens on one that answers, and says so of one that does not',
    (tester) async {
      await page(
        tester,
        health: const {'first': ExtensionHealthStatus(status: 'offline')},
      );
      await open(tester);
      expect(find.text('Download from Second'), findsOneWidget);
      expect(_line('tape'), findsOneWidget);
      await tester.tap(find.text('First'));
      await tester.pumpAndSettle();
      final note = find.text('First is not answering');
      expect(
        tester.widget<Text>(note).style?.color,
        Theme.of(tester.element(note)).colorScheme.error,
      );
      // The check can be wrong, so it can still be tried.
      await tester.tap(_line('full'));
      await tester.pumpAndSettle();
      expect(picked, [('full', 'first')]);
    },
  );

  testWidgets('with nobody answering it opens on the usual one', (
    tester,
  ) async {
    await page(
      tester,
      health: const {
        'first': ExtensionHealthStatus(status: 'offline'),
        'second': ExtensionHealthStatus(status: 'offline'),
      },
    );
    await open(tester);
    expect(find.text('First is not answering'), findsOneWidget);
  });

  testWidgets('each icon says whether its service is up', (tester) async {
    final semantics = tester.ensureSemantics();
    final (_, installed) = await page(
      tester,
      copies: [
        ..._two,
        _source('Third', ['Wide'], health: true),
        _source('Fourth', ['Deep']),
      ],
    );
    await open(tester);
    String said(String name) =>
        tester.getSemantics(find.text(name)).getSemanticsData().value;
    expect(said('First'), 'Service status unknown');
    expect(said('Fourth'), isEmpty);
    installed.state = installed.state.copyWith(
      healthStatuses: const {
        'first': ExtensionHealthStatus(status: 'offline'),
        'second': ExtensionHealthStatus(status: 'online'),
        'third': ExtensionHealthStatus(status: 'degraded'),
      },
    );
    await tester.pumpAndSettle();
    expect(said('First'), 'Service offline');
    expect(said('Second'), 'Service online');
    expect(said('Third'), 'Service degraded');
    Finder sign(IconData icon) => find.byWidgetPredicate(
      (widget) => widget is AppIcon && widget.icon == icon,
    );
    expect(sign(Icons.close_rounded), findsOneWidget);
    expect(sign(Icons.priority_high_rounded), findsOneWidget);
    // An answer that comes late moves nothing from under the thumb.
    expect(find.text('First is not answering'), findsOneWidget);
    expect(_line('full'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a service that turns out silent fades its icon', (tester) async {
    final (_, installed) = await page(tester);
    await open(tester);
    double shown() => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.byType(ShelfIconBox).first,
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    expect(shown(), 1);
    installed.state = installed.state.copyWith(
      healthStatuses: const {'first': ExtensionHealthStatus(status: 'offline')},
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(shown(), inExclusiveRange(.4, 1));
    await tester.pumpAndSettle();
    expect(shown(), .4);
  });

  testWidgets('the note stands for no cover, not for one that loads', (
    tester,
  ) async {
    final note = find.descendant(
      of: find.byType(DownloadFromSheet),
      matching: find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == Icons.music_note,
      ),
    );
    await page(tester, covers: ['https://example.com/cover.jpg']);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(DownloadFromSheet), findsOneWidget);
    expect(note, findsNothing);
    await tester.pumpWidget(const SizedBox());
    // The palette of the cover gives up.
    await tester.pump(const Duration(seconds: 5));
    await page(tester);
    await open(tester);
    expect(note, findsOneWidget);
  });

  testWidgets('without a source, one is added here and brings its qualities', (
    tester,
  ) async {
    final (repo, installed) = await page(
      tester,
      copies: [
        _source('Asleep', ['Full'], enabled: false),
      ],
      repo: _repo.copyWith(
        extensions: [
          shelfOffer('Asleep', ['download'], installed: '1.4.0'),
          for (final name in ['Harbour', 'Crate', 'Tape Club'])
            shelfOffer(name, ['download']),
          shelfOffer('Verse', ['lyrics']),
          shelfOffer('Quarry', ['download'], minAppVersion: '99.0.0'),
        ],
      ),
    );
    await open(tester);
    expect(find.text('Add an extension to download'), findsOneWidget);
    expect(find.text('Switched off'), findsOneWidget);
    expect(find.text('Harbour'), findsOneWidget);
    expect(find.text('Verse'), findsNothing);
    expect(find.text('Quarry'), findsNothing);
    // Three at most, then the page with all of them.
    expect(find.text('Tape Club'), findsNothing);
    expect(find.text('All extensions'), findsOneWidget);
    await tester.tap(find.text('Harbour'));
    await tester.pumpAndSettle();
    expect(repo.installed.single.$1, 'harbour');
    await tester.tap(find.text('Asleep'));
    await tester.pumpAndSettle();
    expect(installed.switched, [('asleep', true)]);
    expect(find.text('Download from Asleep'), findsOneWidget);
    await tester.tap(_line('full'));
    await tester.pumpAndSettle();
    expect(picked, [('full', 'asleep')]);
  });

  testWidgets('the plus fades out as the ring comes', (tester) async {
    final (repo, _) = await page(
      tester,
      copies: const [],
      repo: _repo.copyWith(
        extensions: [
          shelfOffer('Harbour', ['download']),
        ],
      ),
    );
    await open(tester);
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    repo.put(repo.initial.copyWith(busyIds: {'harbour'}));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byIcon(Icons.add_rounded), findsNothing);
  });

  testWidgets('an extension that cannot be added says why', (tester) async {
    final (repo, _) = await page(
      tester,
      copies: const [],
      repo: _repo.copyWith(
        extensions: [
          shelfOffer('Harbour', ['download']),
        ],
      ),
    );
    repo.failInstalls();
    await open(tester);
    await tester.tap(find.text('Harbour'));
    await tester.pumpAndSettle();
    expect(find.text('Failed to install Harbour'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a repository there is one thing to do', (tester) async {
    await page(tester, copies: const [], repo: const RepoState());
    await open(tester);
    expect(find.text('Add an extension'), findsOneWidget);
    expect(find.text('All extensions'), findsNothing);
  });

  for (final (name, size, computer, text, locale) in [
    ('small phone, large text', const Size(320, 568), false, 2.0, 'en'),
    ('phone on its side', const Size(844, 390), false, 1.0, 'de'),
    ('phone, right to left', shelfPhone, false, 1.0, 'ar'),
    ('upright tablet', shelfUpright, false, 1.3, 'fr'),
    ('tablet', shelfTablet, false, 1.0, 'en'),
    ('computer', shelfComputer, true, 1.0, 'en'),
    ('narrow computer window', const Size(480, 600), true, 1.0, 'en'),
  ]) {
    testWidgets('fits and works: $name', (tester) async {
      final semantics = tester.ensureSemantics();
      await page(
        tester,
        size: size,
        computer: computer,
        text: text,
        locale: Locale(locale),
      );
      await open(tester);
      expect(tester.takeException(), isNull);
      // The tallest list only holds the room, for nobody to hear.
      expect(find.semantics.byLabel(RegExp('Full')).evaluate(), hasLength(1));
      await tester.tap(find.text('Second'));
      await tester.pumpAndSettle();
      final disc = find.text('Disc');
      await tester.ensureVisible(disc);
      await tester.pumpAndSettle();
      await tester.tap(disc);
      await tester.pumpAndSettle();
      expect(picked, [('disc', 'second')]);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('a computer keeps the lines under the pointer, and its keys', (
    tester,
  ) async {
    await page(tester, size: shelfComputer, computer: true);
    await open(tester);
    final height = tester.getSize(find.byType(DownloadFromSheet)).height;
    final first = tester.getTopLeft(_line('full'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Download from Second'), findsOneWidget);
    expect(tester.getSize(find.byType(DownloadFromSheet)).height, height);
    expect(tester.getTopLeft(_line('tape')), first);
    Focus.of(tester.element(find.text('Disc'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, [('disc', 'second')]);
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadFromSheet), findsNothing);
  });

  testWidgets('with reduced motion it closes at the tap', (tester) async {
    await page(tester, still: true);
    await open(tester);
    await tester.tap(find.text('Second'));
    await tester.pump();
    expect(find.text('Full'), findsNothing);
    await tester.tap(_line('disc'));
    await tester.tap(_line('tape'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(picked, [('disc', 'second')]);
    expect(find.byType(DownloadFromSheet), findsNothing);
  });

  testWidgets('several songs show a fan of covers', (tester) async {
    await page(
      tester,
      covers: [
        'https://example.com/a.jpg',
        null,
        'https://example.com/a.jpg',
        'https://example.com/b.jpg',
        'https://example.com/c.jpg',
        'https://example.com/d.jpg',
      ],
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final sheet = tester.widget<DownloadFromSheet>(
      find.byType(DownloadFromSheet),
    );
    expect(sheet.covers, [
      'https://example.com/a.jpg',
      'https://example.com/b.jpg',
      'https://example.com/c.jpg',
    ]);
    expect(sheet.lifted, isNull);
    // The colour of a cover waits a while for one that does not come.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  group('the cover', () {
    /// A row with a cover; the page opens the sheet for it.
    Future<RenderImage> row(
      WidgetTester tester, {
      bool menu = false,
      bool still = false,
    }) async {
      final image = (await tester.runAsync(
        () => createTestImage(width: 56, height: 56, cache: false),
      ))!;
      addTearDown(image.dispose);
      await page(
        tester,
        still: still,
        row: (page, open) => Align(
          alignment: Alignment.topCenter,
          child: Builder(
            builder: (row) => InkWell(
              onTap: () => !menu
                  ? LiftedCover.opening(row, open)
                  : showContextMenu(
                      row,
                      position: Offset.zero,
                      subject: const MenuSubject(title: 'Quiet line'),
                      groups: [
                        [
                          ContextMenuAction(
                            icon: Icons.download_outlined,
                            label: 'Get it',
                            onSelected: open,
                          ),
                        ],
                      ],
                    ),
              child: Row(
                children: [
                  RawImage(image: image, width: 56, height: 56),
                  const Text('A song'),
                ],
              ),
            ),
          ),
        ),
      );
      return tester.renderObject<RenderImage>(find.byType(RawImage).first);
    }

    testWidgets('leaves its row and comes home', (tester) async {
      final picture = await row(tester);
      await tester.tap(find.text('A song'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(picture.opacity?.value, 0);
      await tester.pumpAndSettle();
      expect(picture.opacity?.value, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(picture.opacity, isNull);
    });

    testWidgets('stays in its row without a flight', (tester) async {
      final picture = await row(tester, still: true);
      await tester.tap(find.text('A song'));
      await tester.pumpAndSettle();
      expect(find.byType(DownloadFromSheet), findsOneWidget);
      expect(picture.opacity?.value ?? 1, 1);
    });

    testWidgets('goes on from a menu and still comes home', (tester) async {
      final picture = await row(tester, menu: true);
      await tester.tap(find.text('A song'));
      await tester.pumpAndSettle();
      expect(picture.opacity?.value, 0);
      await tester.tap(find.text('Get it'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // Only the new sheet has it now, while the menu is still leaving.
      final flights = tester
          .widgetList<CoverFlight>(
            find.byType(CoverFlight, skipOffstage: false),
          )
          .where((cover) => cover.flight.value != 1);
      expect(flights, hasLength(1));
      await tester.pumpAndSettle();
      expect(find.byType(DownloadFromSheet), findsOneWidget);
      expect(picture.opacity?.value, 0);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(picture.opacity, isNull);
    });
  });
}
