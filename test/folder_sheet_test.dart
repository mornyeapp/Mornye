import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/saf_download_tree.dart';
import 'package:mornye/widgets/folder_sheet.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

import 'support/reduced_motion.dart';

void main() {
  Future<void> show(WidgetTester tester, FolderSheet sheet) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    reduceMotion(tester);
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
    await tester.pumpAndSettle();
  }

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
