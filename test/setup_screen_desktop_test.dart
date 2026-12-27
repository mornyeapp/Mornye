import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_flow.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_extension_backend.dart';
import 'support/fixed_settings.dart';
import 'support/pump_frames.dart';

class _Settings extends FixedSettingsNotifier {
  @override
  Future<void> ensureLoaded() async {}
}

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
    return LocalLibrarySource(id: path, path: path, displayName: displayName);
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
  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('mornye-setup-');
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    debugDesktopMusicDirectoryOverride = root.path;
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopMusicDirectoryOverride = null;
    root.deleteSync(recursive: true);
  });

  Directory folder(String name, {int songs = 0}) {
    final made = Directory('${root.path}/$name')..createSync();
    for (var i = 0; i < songs; i++) {
      File('${made.path}/$i.flac').createSync();
    }
    return made;
  }

  void resumeAtFolder({String? directory, List<String> more = const []}) =>
      SharedPreferences.setMockInitialValues({
        'setup_progress_v1': jsonEncode({
          'page': OnboardingPage.folder.name,
          'directory': directory,
          'more': more,
        }),
      });

  /// Looks at the disk need real time, which a test does not run by itself.
  Future<void> pumpWithDisk(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await pumpFrames(tester, 8);
    }
  }

  Future<ProviderContainer> pumpSetup(
    WidgetTester tester, {
    bool mornye = false,
    _Library? library,
    Future<void>? backend,
  }) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(() => FakeExtensionBackend(backend)),
          localLibraryProvider.overrideWith(() => library ?? _Library()),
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
    await pumpWithDisk(tester);
    return ProviderScope.containerOf(tester.element(find.byType(SetupScreen)));
  }

  Finder step(String title) => find.bySemanticsLabel(RegExp('^$title'));

  for (final mornye in [true, false]) {
    testWidgets('a computer starts at the welcome and offers its own folder '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final library = _Library();
      final container = await pumpSetup(
        tester,
        mornye: mornye,
        library: library,
      );
      expect(find.byType(OnboardingFlow), findsOneWidget);
      expect(step('Welcome to Mornye'), findsOneWidget);
      // Past the languages, whose page speaks one after the other.
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await pumpWithDisk(tester);
      }
      expect(step('Give your music a home'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpWithDisk(tester);
      expect(step('Add what you need'), findsOneWidget);
      // The folder is made, but one without music is no Library folder.
      final settings = container.read(settingsProvider);
      expect(settings.downloadDirectory, '${root.path}/Mornye');
      expect(Directory('${root.path}/Mornye').existsSync(), isTrue);
      expect(library.added, isEmpty);
      expect(settings.isFirstLaunch, isTrue);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      expect(tester.takeException(), isNull);
    }, variant: mac);

    testWidgets('a computer adds a folder the person chose to the Library '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      final chosen = folder('Chosen');
      resumeAtFolder(directory: chosen.path);
      final library = _Library();
      final container = await pumpSetup(
        tester,
        mornye: mornye,
        library: library,
      );
      expect(step('Give your music a home'), findsOneWidget);
      expect(find.textContaining('Chosen'), findsWidgets);

      await tester.tap(find.text('Next'));
      await pumpWithDisk(tester);
      expect(library.added, [(chosen.path, chosen.path)]);
      expect(library.scanned, [chosen.path]);
      final settings = container.read(settingsProvider);
      expect(settings.localLibraryEnabled, isTrue);
      expect(settings.downloadDirectory, chosen.path);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
    }, variant: mac);
  }

  testWidgets('all dropped folders join the Library and the first one keeps '
      'new songs', (tester) async {
    final first = folder('First', songs: 2);
    final second = folder('Second', songs: 1);
    resumeAtFolder(directory: first.path, more: [second.path]);
    final library = _Library();
    final container = await pumpSetup(tester, library: library);
    final setup = tester.state(find.byType(SetupScreen)) as OnboardingSetup;
    expect(await tester.runAsync(() => setup.countSongs().last), 3);

    await tester.tap(find.text('Next'));
    await pumpWithDisk(tester);
    expect(library.added, [
      (first.path, first.path),
      (second.path, second.path),
    ]);
    expect(library.scanned, [first.path, second.path]);
    expect(container.read(settingsProvider).downloadDirectory, first.path);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  }, variant: mac);

  testWidgets('the scan waits for a backend that starts late', (tester) async {
    final chosen = folder('Chosen', songs: 1);
    resumeAtFolder(directory: chosen.path);
    final library = _Library();
    final ready = Completer<void>();
    await pumpSetup(tester, library: library, backend: ready.future);
    await tester.tap(find.text('Next'));
    await pumpWithDisk(tester);
    expect(library.added, hasLength(1));
    expect(library.scanned, isEmpty);
    // Setup may be over by then.
    await tester.pumpWidget(const SizedBox());
    ready.complete();
    await tester.pump(const Duration(seconds: 7));
    expect(library.scanned, [chosen.path]);
  }, variant: mac);

  testWidgets('the offered folder joins the Library when it holds songs', (
    tester,
  ) async {
    final offered = folder('Mornye', songs: 2);
    resumeAtFolder();
    final library = _Library();
    await pumpSetup(tester, library: library);
    await tester.tap(find.text('Next'));
    await pumpWithDisk(tester);
    expect(library.added, [(offered.path, offered.path)]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 7));
  }, variant: mac);
}
