import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/rendering.dart' show RenderImage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/conversion_size.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/convert_size_bars.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/mini_player_handoff.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';
import 'package:mornye/widgets/song_menu/menu_buttons.dart';

import 'support/fixed_settings.dart';

class _Loved extends Notifier<bool> {
  @override
  bool build() => false;
  void turn() => state = !state;
}

final _loved = NotifierProvider<_Loved, bool>(_Loved.new);

class _RedCover extends PlayerArtworkPalette {
  static final scheme = ColorScheme.fromSeed(
    seedColor: Colors.red,
    brightness: Brightness.dark,
  );

  @override
  ColorScheme? peek(String source, Brightness brightness) => scheme;

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) =>
      SynchronousFuture(scheme);
}

void main() {
  late List<String> ran;
  late int reads;

  Future<void> open(
    WidgetTester tester, {
    MaterialMotionTier tier = MaterialMotionTier.flagship,
    bool withCover = false,
    String? art,
    bool rowInLayout = false,
    bool settle = true,
    ContextMenuAction Function(WidgetRef)? liveNext,
  }) async {
    ran = [];
    reads = 0;
    tester.view
      ..physicalSize = const Size(411, 890)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final row = GlobalKey();
    final cover = withCover
        ? await tester.runAsync(
            () => createTestImage(width: 48, height: 48, cache: false),
          )
        : null;
    if (cover != null) addTearDown(cover.dispose);
    ContextMenuAction love(WidgetRef ref) {
      reads++;
      return ContextMenuAction(
        icon: Icons.favorite_border,
        label: 'Add to Loved',
        kind: MenuKind.love,
        stays: true,
        checked: ref.watch(_loved),
        onSelected: () => ref.read(_loved.notifier).turn(),
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          builder: (_, child) => MaterialMotionScope(tier: tier, child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showContextMenu(
                  context,
                  position: Offset.zero,
                  coverFrom: row.currentContext,
                  subject: MenuSubject(
                    title: 'Harbor Lights',
                    subtitle: 'Mara Lindqvist',
                    art: art,
                  ),
                  groups: [
                    [
                      ContextMenuAction(
                        icon: Icons.playlist_play,
                        label: 'Play next',
                        kind: MenuKind.playNext,
                        live: liveNext,
                        onSelected: () => ran.add('next'),
                      ),
                      ContextMenuAction(
                        icon: Icons.favorite_border,
                        label: 'Add to Loved',
                        kind: MenuKind.love,
                        live: love,
                        stays: true,
                        onSelected: () {},
                      ),
                    ],
                    [
                      ContextMenuAction(
                        icon: Icons.edit_outlined,
                        label: 'Edit details',
                        kind: MenuKind.editDetails,
                        onSelected: () => ran.add('edit'),
                      ),
                      ContextMenuAction(
                        icon: Icons.swap_horiz,
                        label: 'Convert',
                        kind: MenuKind.convert,
                        onSelected: () => showAppModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (sheet) => BatchConvertSheet(
                            formats: const ['MP3', 'FLAC'],
                            title: 'Convert song',
                            confirmLabel: 'Go',
                            sources: const [
                              ConversionSource(
                                format: 'FLAC',
                                bytes: 60000000,
                                seconds: 240,
                              ),
                            ],
                            onConvert: (format, _, _, _, _) {
                              ran.add(format);
                              Navigator.pop(sheet);
                            },
                          ),
                        ),
                      ),
                      ContextMenuAction(
                        icon: Icons.folder_open,
                        label: 'Choose a folder',
                        kind: MenuKind.asks,
                        onSelected: () async => ran.add('folder'),
                      ),
                      ContextMenuAction(
                        icon: Icons.delete_outline,
                        label: 'Delete file',
                        kind: MenuKind.asks,
                        destructive: true,
                        onSelected: () async {
                          final yes = await showAppConfirmDialog(
                            context,
                            title: 'Delete this song?',
                            message: 'It cannot be undone.',
                            confirmLabel: 'Delete',
                            destructive: true,
                          );
                          ran.add('delete: $yes');
                        },
                      ),
                    ],
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (cover != null)
                      Consumer(
                        key: row,
                        builder: (_, ref, _) {
                          final loved = ref.watch(_loved);
                          Widget picture() =>
                              RawImage(image: cover, debugImageLabel: '$loved');
                          // A LayoutBuilder builds while the page lays out.
                          return rowInLayout
                              ? LayoutBuilder(builder: (_, _) => picture())
                              : picture();
                        },
                      ),
                    const Text('More'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('More'));
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets('love answers in place and the menu stays', (tester) async {
    await open(tester);
    expect(find.text('Love'), findsOneWidget);
    final before = reads;
    await tester.tap(find.byKey(const ValueKey('song-menu-love')));
    await tester.pumpAndSettle();
    expect(find.text('Loved'), findsOneWidget);
    expect(reads - before, 1);
    expect(find.text('Harbor Lights'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a queue check stays put until its one answer', (tester) async {
    await open(tester);
    final button = find.byKey(const ValueKey('song-menu-playNext'));
    final mark = find.descendant(
      of: button,
      matching: find.byType(MenuPopIcon),
    );
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final check = tester.widget<MenuPopIcon>(mark);
    expect(check.icon, Icons.check_rounded);
    await tester.tap(button);
    var replaced = 0;
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (!identical(tester.widget<MenuPopIcon>(mark), check)) replaced++;
    }
    expect(ran, isEmpty);
    await tester.pumpAndSettle();
    expect(ran, ['next']);
    expect(replaced, 0);
  });

  testWidgets('a replaced queue button cancels its pending answer', (
    tester,
  ) async {
    await open(
      tester,
      liveNext: (ref) => ref.watch(_loved)
          ? ContextMenuAction(
              icon: Icons.queue_music,
              label: 'Add to queue',
              kind: MenuKind.addToQueue,
              onSelected: () => ran.add('queue'),
            )
          : ContextMenuAction(
              icon: Icons.playlist_play,
              label: 'Play next',
              kind: MenuKind.playNext,
              onSelected: () => ran.add('next'),
            ),
    );
    final next = find.byKey(const ValueKey('song-menu-playNext'));
    final container = ProviderScope.containerOf(
      tester.element(next),
      listen: false,
    );
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 30));
    container.read(_loved.notifier).turn();
    await tester.pump();
    expect(next, findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    expect(ran, isEmpty);
    await tester.tap(find.byKey(const ValueKey('song-menu-addToQueue')));
    await tester.pumpAndSettle();
    expect(ran, ['queue']);
  });

  testWidgets('a live answer changes once while the tools are open', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.text('Convert')),
      listen: false,
    );
    final before = reads;
    container.read(_loved.notifier).turn();
    await tester.pump();
    expect(reads - before, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Loved'), findsOneWidget);
  });

  testWidgets('reducing motion keeps the answer to a pending queue check', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('song-menu-playNext')));
    await tester.pump(const Duration(milliseconds: 40));
    expect(ran, isEmpty);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    await tester.pump();
    expect(ran, ['next']);
    await tester.pump(const Duration(milliseconds: 500));
    expect(ran, ['next']);
  });

  testWidgets('back before the queue check leaves the page in place', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('song-menu-playNext')));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(ran, isEmpty);
    expect(find.text('More'), findsOneWidget);
  });

  testWidgets('an inner question cancels a pending queue check', (
    tester,
  ) async {
    await open(tester);
    final button = find.byKey(const ValueKey('song-menu-playNext'));
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(find.text('Delete file'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ran, isEmpty);
    expect(find.text('Delete this song?'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(ran, ['delete: false']);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(ran, ['delete: false', 'next']);
  });

  testWidgets('a dialog over the opening menu leaves its cover in place', (
    tester,
  ) async {
    await open(tester, withCover: true, settle: false);
    final dialog = showDialog<void>(
      context: tester.element(find.text('More')),
      builder: (_) => const AlertDialog(title: Text('Paused')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Paused'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await dialog;
    final cover = tester.widget<CoverFlight>(find.byType(CoverFlight));
    expect(cover.flight.value, 1);
    expect(find.text('Harbor Lights'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RawImage, skipOffstage: false), findsOneWidget);
  });

  for (final tier in MaterialMotionTier.values) {
    testWidgets('a row lends its cover only to a flight (${tier.name})', (
      tester,
    ) async {
      await open(tester, tier: tier, withCover: true);
      final row = tester.renderObject<RenderImage>(
        find.descendant(
          of: find.widgetWithText(Row, 'More'),
          matching: find.byType(RawImage),
        ),
      );
      final lent = tier.index >= MaterialMotionTier.high.index;
      expect(row.opacity?.value ?? 1, lent ? 0 : 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(row.opacity?.value ?? 1, 1);
    });
  }

  testWidgets('a row built again keeps its lent cover away', (tester) async {
    await open(tester, withCover: true);
    final row = tester.renderObject<RenderImage>(
      find.descendant(
        of: find.widgetWithText(Row, 'More'),
        matching: find.byType(RawImage),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('song-menu-love')));
    await tester.pump();
    expect(row.debugImageLabel, 'true');
    expect(row.opacity?.value, 0);
    await tester.pumpAndSettle();
    expect(row.opacity?.value, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(row.opacity, isNull);
  });

  testWidgets('a row built during layout keeps its lent cover away', (
    tester,
  ) async {
    await open(tester, withCover: true, rowInLayout: true);
    final row = tester.renderObject<RenderImage>(
      find.descendant(
        of: find.widgetWithText(Row, 'More'),
        matching: find.byType(RawImage),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('song-menu-love')));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(row.debugImageLabel, 'true');
    await tester.pump();
    expect(row.opacity?.value, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(row.opacity, isNull);
  });

  testWidgets('a late first frame does not skip the turn of a page', (
    tester,
  ) async {
    await open(tester, withCover: true);
    final cover = find.descendant(
      of: find.byType(CoverFlight),
      matching: find.byType(RawImage),
    );
    Future<double> firstWidth(Duration elapsed) async {
      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pump();
      await tester.pump(elapsed);
      final width = tester.getRect(cover).width;
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      return width;
    }

    // One frame on the test display at 60 Hz.
    final normal = await firstWidth(const Duration(microseconds: 16667));
    expect(normal, inExclusiveRange(48, 84));
    expect(
      await firstWidth(const Duration(milliseconds: 120)),
      closeTo(normal, .01),
    );
  });

  for (final tier in [MaterialMotionTier.mid, MaterialMotionTier.high]) {
    testWidgets('queuing uses the right cover motion on ${tier.name}', (
      tester,
    ) async {
      const target = Rect.fromLTWH(34, 800, 44, 44);
      final owner = Object();
      MiniPlayerHandoff.attachSlot(owner, (bounds: () => target, radius: 8));
      addTearDown(() => MiniPlayerHandoff.detachSlot(owner));
      await open(tester, tier: tier, withCover: true);
      await tester.tap(find.byKey(const ValueKey('song-menu-playNext')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pump();
      expect(ran, ['next']);
      final hop = find.byKey(const ValueKey('song-menu-hop'));
      if (tier == MaterialMotionTier.high) {
        final painter = tester.widget<CustomPaint>(hop).painter!;
        Rect drawn() {
          final canvas = TestRecordingCanvas();
          painter.paint(canvas, tester.getSize(hop));
          final frame = canvas.invocations.singleWhere(
            (call) => call.invocation.memberName == #drawImageRect,
          );
          return frame.invocation.positionalArguments[2] as Rect;
        }

        final start = drawn();
        expect(start.width, 84);
        await tester.pump(const Duration(milliseconds: 260));
        expect(tester.widget<CustomPaint>(hop).painter, same(painter));
        expect(drawn().width, inExclusiveRange(target.width, start.width));
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pump();
        await tester.pump();
      }
      expect(hop, findsNothing);
      await tester.pumpAndSettle();
      expect(find.byType(RawImage, skipOffstage: false), findsOneWidget);
    });
  }

  testWidgets('a download fills from the start without moving its box', (
    tester,
  ) async {
    Future<void> fill(double to) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Center(
            child: SizedBox(
              width: 120,
              height: 44,
              child: MenuFill(progress: to, color: Colors.blue),
            ),
          ),
        ),
      ),
    );
    await fill(.25);
    final box = tester.getRect(find.byType(MenuFill));
    final paint = find.descendant(
      of: find.byType(MenuFill),
      matching: find.byType(ColoredBox),
    );
    expect(tester.getSize(paint), box.size);
    expect(tester.getRect(paint).right, box.right);
    expect(tester.getRect(paint).width, 30);
    await fill(.75);
    await tester.pumpAndSettle();
    expect(tester.getSize(paint), box.size);
    expect(tester.getRect(paint).right, box.right);
    expect(tester.getRect(paint).width, 90);
  });

  testWidgets('a low tier turns pages and queues without waiting', (
    tester,
  ) async {
    await open(tester, tier: MaterialMotionTier.low);
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pump();
    expect(find.text('Edit details'), findsOneWidget);
    expect(find.text('Love'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Love'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('song-menu-playNext')));
    await tester.pump();
    expect(ran, ['next']);
    await tester.pumpAndSettle();
    expect(ran, ['next']);
  });

  testWidgets('reducing motion during a turn leaves one page and its cover', (
    tester,
  ) async {
    await open(tester, withCover: true);
    final cover = find.byType(CoverFlight);
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(cover).width, inExclusiveRange(48, 84));
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expect(find.text('Love'), findsNothing);
    expect(find.text('Edit details'), findsOneWidget);
    expect(tester.getRect(cover).width, closeTo(48, .1));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Love'), findsOneWidget);
    expect(find.text('Edit details'), findsNothing);
    expect(tester.getRect(cover).width, closeTo(84, .1));
  });

  testWidgets('Convert is a page of the same sheet, with a way back', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Convert song'), findsOneWidget);
    expect(find.byType(ConvertSizeBars), findsOneWidget);
    expect(find.text('About 9.2 MB'), findsOneWidget);
    await tester.tap(find.text('128k'));
    await tester.pumpAndSettle();
    expect(find.text('About 3.7 MB'), findsOneWidget);

    // Back twice: the tools, then the menu, all in the one sheet.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Edit details'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Delete file'), findsOneWidget);

    // Asked again it opens again, and its answer closes the whole sheet.
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(ran, ['MP3']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removal asks inside the sheet', (tester) async {
    await open(tester);
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Delete this song?'), findsOneWidget);
    // Turning back is a no, and the menu is there again.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(ran, ['delete: false']);
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(ran, ['delete: false', 'delete: true']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a menu has the accents of its cover on the ground of the app', (
    tester,
  ) async {
    PlayerArtworkTheme.debugPalette = _RedCover();
    addTearDown(() => PlayerArtworkTheme.debugPalette = null);
    await open(tester, art: '/covers/red.jpg');
    final menu = Theme.of(tester.element(find.text('Delete file')));
    final app = AppTheme.dark().colorScheme;
    expect(menu.colorScheme.primary, _RedCover.scheme.primary);
    expect(menu.colorScheme.surfaceContainerHigh, app.surfaceContainerHigh);
    expect(menu.colorScheme.onSurface, app.onSurface);
    expect(menu.dialogTheme.backgroundColor, app.surfaceContainerHigh);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row that opens nothing here closes the menu', (tester) async {
    // Its future says that no page will come.
    await open(tester);
    await tester.tap(find.text('Choose a folder'));
    await tester.pump();
    await tester.pump();
    expect(ran, ['folder']);
    final sheet = ModalRoute.of(tester.element(find.byType(BottomSheet)))!;
    expect(sheet.isActive, isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);

    // One that says nothing gets a moment.
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit details'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(ran, ['folder', 'edit']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
