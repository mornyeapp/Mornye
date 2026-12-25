import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/rendering.dart' show RenderImage;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/conversion_size.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/convert_size_bars.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/soft_cover.dart';

import 'support/fixed_settings.dart';

class _Loved extends Notifier<bool> {
  @override
  bool build() => false;
  void turn() => state = !state;
}

final _loved = NotifierProvider<_Loved, bool>(_Loved.new);

void main() {
  late List<String> ran;

  List<List<ContextMenuAction>> groups(BuildContext context) => [
    [
      ContextMenuAction(
        icon: Icons.play_arrow,
        label: 'Play song',
        kind: MenuKind.play,
        onSelected: () => ran.add('play'),
      ),
      ContextMenuAction(
        icon: Icons.playlist_play,
        label: 'Play next',
        kind: MenuKind.playNext,
        onSelected: () => ran.add('next'),
      ),
      ContextMenuAction(
        icon: Icons.favorite_border,
        label: 'Add to Loved',
        kind: MenuKind.love,
        live: (ref) => ContextMenuAction(
          icon: Icons.favorite_border,
          label: 'Add to Loved',
          kind: MenuKind.love,
          stays: true,
          checked: ref.watch(_loved),
          onSelected: () => ref.read(_loved.notifier).turn(),
        ),
        stays: true,
        onSelected: () {},
      ),
    ],
    [
      ContextMenuAction(
        icon: Icons.album_outlined,
        label: 'Go to album',
        short: 'Tidewater',
        kind: MenuKind.album,
        onSelected: () => ran.add('album'),
      ),
      ContextMenuAction(
        icon: Icons.info_outline,
        label: 'Song details',
        onSelected: () => ran.add('details'),
      ),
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
              ConversionSource(format: 'FLAC', bytes: 60000000, seconds: 240),
            ],
            onConvert: (format, _, _, _, _) {
              ran.add(format);
              Navigator.pop(sheet);
            },
          ),
        ),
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
  ];

  Future<void> open(
    WidgetTester tester, {
    Offset at = const Offset(300, 200),
    Size size = const Size(1280, 800),
    bool computer = true,
    bool still = false,
    TextDirection direction = TextDirection.ltr,
  }) async {
    ran = [];
    if (computer) {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
    }
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: Directionality(textDirection: direction, child: child!),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.bottomLeft,
                child: TextButton(
                  onPressed: () => showContextMenu(
                    context,
                    position: at,
                    subject: const MenuSubject(
                      title: 'Harbor Lights',
                      subtitle: 'Mara Lindqvist',
                      icon: Icons.music_note,
                    ),
                    groups: groups(context),
                  ),
                  child: const Text('More'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
  }

  /// The surface that holds [label].
  Rect panelOf(WidgetTester tester, String label) => tester.getRect(
    find
        .ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.elevation == 8,
          ),
        )
        .first,
  );

  Future<TestGesture> mouse(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(1200, 700));
    return mouse;
  }

  group('on a computer', () {
    testWidgets('the menu hangs at the pointer with its cover and rows', (
      tester,
    ) async {
      await open(tester);
      expect(find.byType(BottomSheet), findsNothing);
      final panel = panelOf(tester, 'Harbor Lights');
      expect(panel.topLeft, const Offset(300, 200));
      expect(panel.width, inInclusiveRange(304, 380));
      // The row names what it does, and where it leads at its end.
      expect(find.text('Go to album'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Tidewater')).dy,
        moreOrLessEquals(tester.getCenter(find.text('Go to album')).dy),
      );
      expect(find.byKey(const ValueKey('song-menu-play')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('song-menu-play')));
      await tester.pumpAndSettle();
      expect(ran, ['play']);
      expect(find.text('Harbor Lights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a page that knows only the position still lifts the cover of '
        'the row under it', (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final picture = await tester.runAsync(
        () => createTestImage(width: 48, height: 48, cache: false),
      );
      addTearDown(picture!.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: AppTheme.dark(),
            home: Builder(
              builder: (page) => Scaffold(
                body: ListView(
                  children: [
                    for (final name in ['First', 'Second'])
                      DesktopContextMenuRegion(
                        onContextMenu: (position) => showContextMenu(
                          page,
                          position: position,
                          subject: MenuSubject(title: '$name song'),
                          groups: [
                            [
                              ContextMenuAction(
                                icon: Icons.open_in_new,
                                label: 'Open',
                                onSelected: () {},
                              ),
                            ],
                          ],
                        ),
                        child: Row(
                          children: [
                            SoftCover(
                              radius: 12,
                              outline: SoftShape.cookie9,
                              shaped: false,
                              child: SizedBox.square(
                                dimension: 48,
                                child: RawImage(
                                  key: ValueKey(name),
                                  image: picture,
                                ),
                              ),
                            ),
                            Text(name),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Animation<double>? opacity(String name) =>
          tester.renderObject<RenderImage>(find.byKey(ValueKey(name))).opacity;

      await tester.tap(find.text('Second'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('Second song'), findsOneWidget);
      expect(opacity('Second')?.value, 0);
      expect(opacity('First'), isNull);
      await tester.tapAt(const Offset(780, 580));
      await tester.pumpAndSettle();
      expect(find.text('Second song'), findsNothing);
      expect(opacity('Second'), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('love answers in place and the menu stays', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('song-menu-love')));
      await tester.pumpAndSettle();
      expect(find.text('Loved'), findsOneWidget);
      expect(find.text('Harbor Lights'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pointer at rest opens a page beside the menu, and one on '
        'another row closes it', (tester) async {
      await open(tester);
      final pointer = await mouse(tester);
      await pointer.moveTo(tester.getCenter(find.text('Edit and convert')));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Edit details'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Edit details'), findsOneWidget);
      final (menu, side) = (
        panelOf(tester, 'Harbor Lights'),
        panelOf(tester, 'Edit details'),
      );
      expect(side.left, moreOrLessEquals(menu.right, epsilon: 8));
      expect(
        tester.getCenter(find.text('Edit details')).dy,
        moreOrLessEquals(
          tester.getCenter(find.text('Edit and convert')).dy,
          epsilon: 2,
        ),
      );

      await pointer.moveTo(tester.getCenter(find.text('Song details')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Edit details'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Edit details'), findsNothing);
      expect(find.text('Harbor Lights'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Convert turns the page of the same panel', (tester) async {
      await open(tester);
      final pointer = await mouse(tester);
      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Convert song'), findsOneWidget);
      expect(find.byType(ConvertSizeBars), findsOneWidget);
      expect(find.text('Harbor Lights'), findsOneWidget);

      // A pointer that passes over the menu does not lose the choices.
      await pointer.moveTo(tester.getCenter(find.text('Song details')));
      await tester.pumpAndSettle(const Duration(milliseconds: 300));
      expect(find.text('Convert song'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Convert song'), findsNothing);
      expect(find.text('Edit details'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Edit details'), findsNothing);
      expect(find.text('Harbor Lights'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(ran, ['MP3']);
      expect(find.text('Harbor Lights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a removal asks in the place of its row', (tester) async {
      await open(tester);
      await tester.tap(find.text('Delete file'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('Delete this song?'), findsOneWidget);
      expect(find.text('Delete file'), findsNothing);
      expect(find.text('Song details'), findsOneWidget);
      // The keys stand on the answer that changes nothing.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(ran, ['delete: false']);
      expect(find.text('Delete file'), findsOneWidget);

      await tester.tap(find.text('Delete file'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(ran, ['delete: false', 'delete: true']);
      expect(find.text('Harbor Lights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the keys walk the rows, open a page and come back', (
      tester,
    ) async {
      await open(tester);
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      // What is typed finds its row.
      await press(LogicalKeyboardKey.keyE);
      await press(LogicalKeyboardKey.arrowRight);
      expect(find.text('Edit details'), findsOneWidget);
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(find.text('Edit details'), findsNothing);
      expect(find.text('Harbor Lights'), findsOneWidget);

      // From there a line up, which is Song details.
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.enter);
      expect(ran, ['details']);
      expect(find.text('Harbor Lights'), findsNothing);

      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.escape);
      expect(find.text('Harbor Lights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a click beside it closes it from any page', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(1200, 700));
      await tester.pumpAndSettle();
      expect(find.text('Harbor Lights'), findsNothing);
      expect(find.text('Edit details'), findsNothing);
      expect(ran, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('it stays in the window, its page on the side with room', (
      tester,
    ) async {
      await open(tester, at: const Offset(1270, 790));
      final menu = panelOf(tester, 'Harbor Lights');
      expect(menu.right, lessThanOrEqualTo(1272));
      expect(menu.bottom, lessThanOrEqualTo(792));
      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pumpAndSettle();
      final side = panelOf(tester, 'Edit details');
      expect(side.right, moreOrLessEquals(menu.left, epsilon: 8));
      expect(side.bottom, lessThanOrEqualTo(792));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a short window scrolls the rows', (tester) async {
      await open(tester, size: const Size(700, 260), at: const Offset(20, 20));
      final menu = panelOf(tester, 'Harbor Lights');
      expect(menu.bottom, lessThanOrEqualTo(252));
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Delete this song?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without motion it opens and closes at once', (tester) async {
      await open(tester, still: true);
      expect(find.text('Harbor Lights'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Edit details'), findsOneWidget);
      await tester.tap(find.text('Edit details'));
      await tester.pumpAndSettle();
      expect(ran, ['edit']);
      expect(find.text('Harbor Lights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('it is mirrored for a language read from the right', (
      tester,
    ) async {
      await open(
        tester,
        at: const Offset(800, 200),
        direction: TextDirection.rtl,
      );
      final menu = panelOf(tester, 'Harbor Lights');
      expect(menu.topRight, const Offset(800, 200));
      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pumpAndSettle();
      expect(
        panelOf(tester, 'Edit details').right,
        moreOrLessEquals(menu.left, epsilon: 8),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('on a tablet', () {
    const tablet = Size(1194, 834);

    testWidgets('the menu is a card beside the finger, whose pages turn in '
        'it', (tester) async {
      await open(tester, computer: false, size: tablet);
      expect(find.byType(BottomSheet), findsNothing);
      final card = panelOf(tester, 'Harbor Lights');
      expect(card.width, 400);
      expect(card.left, greaterThan(300));
      expect(card.top, greaterThanOrEqualTo(16));
      expect(card.bottom, lessThanOrEqualTo(818));

      await tester.tap(find.byKey(const ValueKey('song-menu-tools')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert'));
      await tester.pumpAndSettle();
      expect(find.byType(ConvertSizeBars), findsOneWidget);
      expect(panelOf(tester, 'Convert song').width, 400);
      // The system's back turns one page back.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Edit details'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Delete file'), findsOneWidget);

      await tester.tap(find.text('Delete file'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this song?'), findsOneWidget);
      // A tap beside the card closes it whatever page it is on.
      await tester.tapAt(const Offset(1100, 800));
      await tester.pumpAndSettle();
      expect(find.text('Harbor Lights'), findsNothing);
      expect(ran, ['delete: false']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('where the right has no room it stands on the left', (
      tester,
    ) async {
      await open(
        tester,
        computer: false,
        size: tablet,
        at: const Offset(1100, 800),
      );
      final card = panelOf(tester, 'Harbor Lights');
      expect(card.right, lessThan(1100));
      expect(card.bottom, lessThanOrEqualTo(818));
      expect(tester.takeException(), isNull);
    });
  });
}
