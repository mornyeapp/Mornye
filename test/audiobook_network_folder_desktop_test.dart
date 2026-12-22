import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/audiobooks/audiobook_network_folder_screen.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/audiobooks/audiobook_add_folder.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart';

class _Storage extends NetworkStorageService {
  _Storage({this.fail = false, this.locked = false});

  final bool fail;

  /// The saved servers cannot be read.
  bool locked;

  @override
  Future<List<NetworkConnection>> connections() async {
    if (locked) throw StateError('storage is locked');
    return [
      for (var index = 0; index < 2; index++)
        NetworkConnection(
          id: 'server-$index',
          name: 'Server $index',
          protocol: NetworkProtocol.webdav,
          address: 'https://nas$index.test/books/',
        ),
    ];
  }

  @override
  Future<List<NetworkEntry>> list(
    NetworkConnection c, [
    String path = '',
  ]) async {
    if (fail) throw const NetworkListingException();
    return [
      for (var index = 0; index < 3; index++)
        NetworkEntry('$path/shelf-$index/', 'Shelf $index', directory: true),
      const NetworkEntry('notes.txt', 'notes.txt'),
    ];
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required bool desktop,
  _Storage? storage,
}) async {
  debugDesktopPlatformOverride = desktop;
  tester.view.physicalSize = const Size(1100, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    debugDesktopPlatformOverride = null;
    tester.view.reset();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        audiobookNetworkStorageProvider.overrideWithValue(
          storage ?? _Storage(),
        ),
      ],
      child: MaterialApp(
        theme: MornyeTheme.build(Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AudiobookNetworkFolderScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a Mornye computer lists servers and folders as plain rows', (
    tester,
  ) async {
    await _pump(tester, desktop: true);

    expect(find.byType(SettingsGroup), findsNothing);
    expect(find.byType(DesktopPlainRow), findsNWidgets(2));
    final row = tester.getRect(find.byType(DesktopPlainRow).first);
    expect(row.left, 25);
    expect(find.text('nas0.test'), findsOneWidget);

    await tester.tap(find.text('Server 1'));
    await tester.pumpAndSettle();
    // Folders only, with the place in gray beside the one accent capsule.
    expect(find.byType(DesktopPlainRow), findsNWidgets(3));
    expect(find.text('notes.txt'), findsNothing);
    expect(find.byType(ExpressiveButton), findsNothing);
    final use = tester.widget<DesktopPushButton>(
      find.byType(DesktopPushButton),
    );
    expect(use.accent, isTrue);
    expect(use.onPressed, isNotNull);
    expect(find.text('nas1.test/'), findsOneWidget);

    await tester.tap(find.text('Shelf 2'));
    await tester.pumpAndSettle();
    expect(find.text('nas1.test//shelf-2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a folder that fails to list says so with a small Retry', (
    tester,
  ) async {
    await _pump(tester, desktop: true, storage: _Storage(fail: true));
    await tester.tap(find.text('Server 0'));
    await tester.pumpAndSettle();

    expect(find.byType(DesktopPlainRow), findsNothing);
    // Use this folder is off, Retry is a plain capsule.
    final buttons = tester
        .widgetList<DesktopPushButton>(find.byType(DesktopPushButton))
        .toList();
    expect(buttons, hasLength(2));
    expect(buttons.first.onPressed, isNull);
    expect(buttons.last.accent, isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [false, true]) {
    testWidgets('servers that cannot be read say so (desktop: $desktop)', (
      tester,
    ) async {
      final storage = _Storage(locked: true);
      await _pump(tester, desktop: desktop, storage: storage);
      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.audiobookNetworkServersFailed), findsOneWidget);
      expect(find.text(l10n.audiobookNetworkNoConnectionsTitle), findsNothing);

      storage.locked = false;
      await tester.tap(find.text(l10n.dialogRetry));
      await tester.pumpAndSettle();
      expect(find.text('Server 0'), findsOneWidget);
    });
  }

  testWidgets('a Mornye phone keeps its grouped rows', (tester) async {
    await _pump(tester, desktop: false);

    expect(find.byType(DesktopPlainRow), findsNothing);
    expect(find.byType(SettingsGroup), findsOneWidget);
    await tester.tap(find.text('Server 0'));
    await tester.pumpAndSettle();
    expect(find.byType(ExpressiveButton), findsOneWidget);
    expect(find.byType(DesktopPushButton), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
