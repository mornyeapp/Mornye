import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/saf_download_tree.dart';
import 'package:mornye/widgets/folder_sheet.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

import 'support/pump_frames.dart';
import 'support/reduced_motion.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    FolderSheet sheet, {
    bool animate = false,
    Size screen = const Size(400, 860),
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (!animate) reduceMotion(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(),
      ),
    );
    unawaited(
      showPictureSheet<void>(
        context: tester.element(find.byType(Scaffold)),
        dismissible: !sheet.lost,
        builder: (_) => sheet,
      ),
    );
    if (animate) {
      await pumpFrames(tester);
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Enter never starts a second folder picker while busy', (
    tester,
  ) async {
    final choice = Completer<String?>();
    var opened = 0;
    await show(
      tester,
      FolderSheet(
        lost: false,
        folder: '',
        onChoose: () {
          opened++;
          return choice.future;
        },
      ),
      screen: const Size(1200, 840),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
    // A second key can arrive before the busy state has been painted.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
    await tester.pump();
    expect(tester.widget<SheetKeys>(find.byType(SheetKeys)).confirm, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    expect(opened, 1);
    choice.complete(null);
    await tester.pumpAndSettle();
    expect(tester.widget<SheetKeys>(find.byType(SheetKeys)).confirm, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, 2);
  });

  testWidgets('a lost folder is named, chosen again and confirmed', (
    tester,
  ) async {
    final answers = <Future<String?> Function()>[
      () async => null,
      () async => throw const FormatException('No access'),
      () async => 'Music/New',
    ];
    await show(
      tester,
      FolderSheet(
        lost: true,
        folder: 'Music/Old',
        onChoose: () => answers.removeAt(0)(),
        onLetChoose: () => fail('Not asked for'),
      ),
    );
    expect(find.textContaining('Music/Old'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(FolderSheet), findsOneWidget);

    // Backed out of the system's page: nothing has changed.
    await tester.tap(find.text('Choose the Folder'));
    await tester.pumpAndSettle();
    expect(find.text('Your folder is out of reach'), findsOneWidget);

    await tester.tap(find.text('Choose the Folder'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No access'), findsOneWidget);

    await tester.tap(find.text('Choose the Folder'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Back in its place'), findsOneWidget);
    expect(find.textContaining('Music/New'), findsOneWidget);
    expect(find.text('Choose the Folder'), findsNothing);
    await tester.pump(FolderSheet.farewell);
    await tester.pumpAndSettle();
    expect(find.byType(FolderSheet), findsNothing);
  });

  testWidgets('the app may choose one itself', (tester) async {
    var chosen = 0;
    await show(
      tester,
      FolderSheet(
        lost: true,
        onChoose: () async => fail('Not asked for'),
        onLetChoose: () => chosen++,
      ),
    );
    await tester.tap(find.text('Let Mornye choose'));
    await tester.pump(FolderSheet.farewell);
    await tester.pumpAndSettle();
    expect(chosen, 1);
    expect(find.byType(FolderSheet), findsNothing);
  });

  testWidgets('a folder to choose once more can wait', (tester) async {
    await show(tester, FolderSheet(lost: false, onChoose: () async => null));
    expect(find.text('Let Mornye choose'), findsNothing);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(FolderSheet), findsNothing);
  });

  for (final back in [true, false]) {
    final action = back ? 'Back' : 'another prompt';
    testWidgets('the folder farewell after $action only closes its own sheet', (
      tester,
    ) async {
      await show(
        tester,
        FolderSheet(lost: false, onChoose: () async => 'Music'),
        animate: true,
      );
      final home = tester.element(find.byType(Scaffold));
      await tester.tap(find.text('Choose the Folder'));
      await tester.pump();
      const remaining = Duration(milliseconds: 40);
      await tester.pump(FolderSheet.farewell - remaining);
      expect(find.text('That was all'), findsOneWidget);

      if (back) {
        final route = ModalRoute.of(tester.element(find.byType(FolderSheet)))!;
        await tester.binding.handlePopRoute();
        expect(route.animation!.status, AnimationStatus.reverse);
      }
      unawaited(
        showPictureSheet<void>(
          context: home,
          builder: (_) => const Text('Next prompt'),
        ),
      );
      await tester.pump();
      expect(find.byType(FolderSheet), findsOneWidget);
      await tester.pump(remaining);
      await pumpFrames(tester);
      expect(find.text('Next prompt'), findsOneWidget);
      expect(find.byType(FolderSheet, skipOffstage: false), findsNothing);
    });
  }

  test('a folder is named without its storage', () {
    expect(
      downloadFolderName('/storage/emulated/0/Music/Mornye'),
      'Music/Mornye',
    );
    expect(downloadFolderName('/storage/1A2B-3C4D/Music/'), 'Music');
    expect(downloadFolderName('/storage/emulated/0'), '');
    expect(downloadFolderName('Mornye'), 'Mornye');
    expect(downloadFolderName(''), '');
    expect(
      downloadFolderName(
        'content://com.android.externalstorage.documents/tree/'
        'primary%3AMusic%2FMornye',
      ),
      'Music/Mornye',
    );
  });
}
