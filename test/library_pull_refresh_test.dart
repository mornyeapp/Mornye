import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/library_pull_refresh.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(localLibraryEnabled: true);
}

/// How often the folders were looked through.
var _checks = 0;

class _Library extends LocalLibraryNotifier {
  _Library(this.folders, this.found);

  final bool folders;
  final Completer<int?> found;

  @override
  LocalLibraryState build() => LocalLibraryState(
    sources: [
      if (folders)
        const LocalLibrarySource(
          id: 'music',
          path: '/music',
          displayName: 'Music',
        ),
    ],
  );

  @override
  Future<int?> checkForNewSongs() {
    _checks++;
    return found.future;
  }
}

void main() {
  setUp(() => _checks = 0);

  Future<void> pull(
    WidgetTester tester, {
    bool folders = true,
    required Completer<int?> found,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          localLibraryProvider.overrideWith(() => _Library(folders, found)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            // As in the Library, whose tall head scrolls with its pages.
            body: NestedScrollView(
              headerSliverBuilder: (_, _) => const [
                SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
              body: LibraryPullRefresh(
                child: ListView.builder(
                  itemCount: 40,
                  itemBuilder: (_, index) =>
                      SizedBox(height: 60, child: Text('Song $index')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Song 2')),
    );
    for (var step = 0; step < 12; step++) {
      await finger.moveBy(const Offset(0, 25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
  }

  for (final (added, message) in const [
    (0, 'No new songs'),
    (1, '1 new song'),
    (1204, '1,204 new songs'),
  ]) {
    testWidgets('a pull says "$message"', (tester) async {
      final found = Completer<int?>();
      await pull(tester, found: found);
      expect(_checks, 1);
      expect(find.text(message), findsNothing);
      found.complete(added);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(message), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  }

  testWidgets('a long check lets the page go and still answers', (
    tester,
  ) async {
    final found = Completer<int?>();
    await pull(tester, found: found);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    found.complete(3);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('3 new songs'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('without folders the page does not pull', (tester) async {
    await pull(tester, folders: false, found: Completer<int?>());
    expect(_checks, 0);
    await tester.pumpAndSettle();
  });
}
