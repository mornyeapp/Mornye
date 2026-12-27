import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Settings extends FixedSettingsNotifier {
  @override
  Future<void> ensureLoaded() async {}
}

const _libraryNote = 'Music already in this folder is added to your Library.';

/// Records the folders setup hands to the Library and the scans it starts.
class _Library extends LocalLibraryNotifier {
  final added = <(String path, String name)>[];
  final scanned = <String>[];

  @override
  LocalLibraryState build() => LocalLibraryState();

  @override
  Future<LocalLibrarySource> addSource({
    required String path,
    required String displayName,
    String? bookmark,
    String? volumeId,
    bool isRemovable = false,
  }) async {
    added.add((path, displayName));
    return LocalLibrarySource(
      id: 'setup',
      path: path,
      displayName: displayName,
    );
  }

  @override
  Future<void> startSourceScan(
    String sourceId, {
    bool forceFullScan = false,
    bool notify = true,
    bool waitForCurrentScan = false,
  }) async => scanned.add(sourceId);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    debugDesktopMusicDirectoryOverride = '/Users/listener/Music';
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopMusicDirectoryOverride = null;
  });

  Future<void> pumpSetup(
    WidgetTester tester, {
    required bool mornye,
    _Library? library,
  }) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          if (library != null) localLibraryProvider.overrideWith(() => library),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SetupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder pushButton(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(CupertinoButton),
  );

  testWidgets('a Mornye computer shows setup as a small centered panel', (
    tester,
  ) async {
    await pumpSetup(tester, mornye: true);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(AppProgressIndicator), findsNothing);
    expect(find.text('1/3'), findsNothing);

    // Next is one 28 pt accent capsule, at the panel's bottom right.
    final next = pushButton('Next');
    expect(tester.getSize(next).height, 28);
    expect(
      tester.widget<CupertinoButton>(next).color,
      MornyeTheme.build(Brightness.dark).colorScheme.primary,
    );
    expect(tester.getTopRight(next).dx, lessThanOrEqualTo(700 + 220));
    final title = tester.widget<Text>(find.text('Mornye'));
    expect(title.style?.fontSize, 26);

    await tester.tap(next);
    await tester.pumpAndSettle();
    final heading = tester.widget<Text>(find.text('Choose Language'));
    expect(heading.style?.fontSize, 17);
    expect(pushButton('Back'), findsOneWidget);
    // The languages sit behind one pop-up instead of a list of filled rows.
    expect(find.text('English'), findsNothing);
    final button = tester.getRect(find.byType(SettingsFormPopUp));
    expect(button.width, greaterThanOrEqualTo(200));
    expect(button.height, 24);
    await tester.tap(find.text('System Default'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(CompactMenu)).dx,
      button.left + 10 - compactMenuCheckedTextStart,
    );
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SetupScreen)),
    );
    expect(container.read(settingsProvider).locale, 'de');

    await tester.tap(pushButton('Next'));
    await tester.pumpAndSettle();
    expect(find.text('/Users/listener/Music/Mornye'), findsOneWidget);
    expect(pushButton('Change folder'), findsOneWidget);
    expect(pushButton('Get Started'), findsOneWidget);
    expect(
      tester.widget<CupertinoButton>(pushButton('Get Started')).onPressed,
      isNotNull,
    );
    // No filled card around the chosen folder.
    expect(find.byType(ListTile), findsNothing);
    // The offered folder holds no music yet, so nothing is said of a scan.
    expect(find.text(_libraryNote), findsNothing);

    await tester.tap(pushButton('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Choose Language'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final mornye in [true, false]) {
    testWidgets('turning to another step keeps the buttons ready '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      await pumpSetup(tester, mornye: mornye);
      void ready(String label) {
        expect(
          mornye
              ? tester.widget<CupertinoButton>(pushButton(label)).onPressed
              : tester
                    .widget<FloatingActionButton>(
                      find.byType(FloatingActionButton),
                    )
                    .onPressed,
          isNotNull,
          reason: label,
        );
        expect(find.byType(AppLoadingIndicator), findsNothing);
      }

      for (final (from, to) in [('Next', 'Next'), ('Next', 'Get Started')]) {
        await tester.tap(find.text(from));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          ready(find.text(to).evaluate().isEmpty ? from : to);
        }
        // A second press on the way does not turn twice.
        if (to == 'Next') await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            to == 'Next' ? 'Choose Language' : '/Users/listener/Music/Mornye',
          ),
          findsOneWidget,
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  for (final mornye in [true, false]) {
    testWidgets('a computer adds a folder the person chose to the Library '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final chosen = Directory.systemTemp.createTempSync('mornye-setup-');
      addTearDown(() => chosen.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({
        'setup_progress_v1': jsonEncode({'step': 2, 'directory': chosen.path}),
      });
      final library = _Library();
      await pumpSetup(tester, mornye: mornye, library: library);
      expect(find.text(chosen.path), findsOneWidget);
      expect(find.text(_libraryNote), findsOneWidget);

      await tester.tap(find.text('Get Started'));
      // The folder is checked on disk, which fake time does not run.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(library.added, [(chosen.path, chosen.path)]);
      expect(library.scanned, ['setup']);
      final settings = ProviderScope.containerOf(
        tester.element(find.byType(SetupScreen)),
      ).read(settingsProvider);
      expect(settings.localLibraryEnabled, isTrue);
      expect(settings.downloadDirectory, chosen.path);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  testWidgets('Material computer setup keeps its wizard', (tester) async {
    await pumpSetup(tester, mornye: false);
    expect(find.text('1/3'), findsOneWidget);
    expect(find.byType(AppProgressIndicator), findsOneWidget);
    expect(
      FloatingActionButtonTheme.variantOf(
        tester.element(find.byType(FloatingActionButton)),
      ),
      StyleVariant.material3Expressive,
    );
    expect(find.byType(CupertinoButton), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
