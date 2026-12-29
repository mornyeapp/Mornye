import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/update_download.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';
import 'package:mornye/widgets/release_notes_page.dart';
import 'package:mornye/widgets/update_dialog.dart';
import 'package:mornye/widgets/update_sheet.dart';

import 'support/pump_frames.dart';
import 'support/reduced_motion.dart';
import 'support/tooltip_finder.dart';

const _notes =
    "## What's New\n\n"
    '### Added\n- **Radio**: Stations from your country.\n'
    '- **Rewind**: Your year in songs.\n'
    '### Fixed\n- Covers load again\n';
const _mb = 1024 * 1024;

UpdateInfo _info({bool desktop = false, bool far = false}) => UpdateInfo(
  version: '9.0.0',
  changelog: _notes,
  downloadUrl: 'https://example.com/release',
  apkDownloadUrl: desktop ? null : 'https://example.com/app.apk',
  size: 100 * _mb,
  releasesBehind: far ? 4 : 1,
  missed: [
    (version: '9.0.0', notes: _notes),
    if (far) (version: '8.9.0', notes: '### Added\n- Playlists as pockets'),
    if (far) (version: '8.8.0', notes: ''),
  ],
  installKind: desktop
      ? UpdateInstallKind.windowsInstaller
      : UpdateInstallKind.apk,
  assetName: desktop ? 'App-Setup.exe' : null,
  assetUrl: desktop ? 'https://example.com/App-Setup.exe' : null,
  assetSha256: desktop ? 'a' * 64 : null,
);

void main() {
  final download = UpdateDownload.instance;
  Future<String?> skipped() async => (await SharedPreferences.getInstance())
      .getString('update_skipped_version');

  setUpAll(
    () => (FontLoader(
      AppTheme.bundledFontFamily,
    )..addFont(rootBundle.load('assets/fonts/GoogleSansFlex.ttf'))).load(),
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    download.debugSet(null, UpdatePhase.offer);
    debugDesktopPlatformOverride = null;
  });

  Future<void> show(
    WidgetTester tester, {
    UpdateInfo? info,
    Size size = const Size(400, 860),
    bool forced = false,
    bool quiet = false,
    bool animate = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (!animate) reduceMotion(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: AppNavigationService.rootNavigatorKey,
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    unawaited(
      showUpdateDialog(
        tester.element(find.byType(Scaffold)),
        updateInfo: info ?? _info(),
        onDisableUpdates: () {},
        forced: forced,
        quiet: quiet,
      ),
    );
    if (animate) {
      await tester.pump();
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets('a phone lists what is new, with all of it one page away', (
    tester,
  ) async {
    await show(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(UpdateDialog), findsNothing);
    expect(find.textContaining('100 MB'), findsOneWidget);
    expect(find.text('Radio'), findsOneWidget);
    // The main action spans the sheet above the quiet choices.
    final main = tester.getRect(find.text('Download'));
    expect(tester.getRect(find.text('Later')).top, greaterThan(main.bottom));

    await tester.tap(find.textContaining('See all 3'));
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseNotesPage), findsOneWidget);
    expect(find.text('Fixed 1'), findsOneWidget);
    // Back leads to the sheet first, then closes it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ReleaseNotesPage), findsNothing);
    expect(find.byType(UpdateSheet), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
    expect(await skipped(), isNull);
  });

  testWidgets('a version can be skipped', (tester) async {
    await show(tester);
    await tester.tap(find.text('Skip this version'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
    expect(await skipped(), '9.0.0');
  });

  Future<Completer<bool>> requestRelease(WidgetTester tester) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final opened = Completer<bool>();
    var launches = 0;
    messenger.setMockMethodCallHandler(launcher, (_) {
      launches++;
      return opened.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    const release = UpdateInfo(
      version: '8.9.0',
      changelog: _notes,
      downloadUrl: 'https://example.com/release',
    );
    await show(tester, info: release, animate: true);
    await pumpFrames(tester);
    await tester.tap(find.text('View Release'));
    await tester.pump();
    expect(launches, 1);
    return opened;
  }

  testWidgets('opening a release link closes its own update sheet', (
    tester,
  ) async {
    final opened = await requestRelease(tester);
    opened.complete(true);
    await pumpFrames(tester);
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('a late release link cannot close the next update sheet', (
    tester,
  ) async {
    final opened = await requestRelease(tester);
    final first = ModalRoute.of(tester.element(find.byType(UpdateSheet)))!;
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 16));
    expect(first.animation!.status, AnimationStatus.reverse);

    final home = tester.element(find.byType(Scaffold));
    unawaited(showUpdateSheet(home, info: _info()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final next = ModalRoute.of(tester.element(find.text('Download')))!;
    expect(next.isCurrent, isTrue);
    expect(first.animation!.status, AnimationStatus.reverse);
    opened.complete(true);
    await pumpFrames(tester);
    expect(next.isCurrent, isTrue);
    expect(find.text('Download').hitTestable(), findsOneWidget);
  });

  testWidgets('a late release link leaves newly opened notes in place', (
    tester,
  ) async {
    final opened = await requestRelease(tester);
    await tester.tap(find.textContaining('See all 3'));
    await tester.pump();
    expect(find.byType(ReleaseNotesPage), findsOneWidget);
    opened.complete(true);
    await pumpFrames(tester);
    expect(find.byType(ReleaseNotesPage), findsOneWidget);
  });

  testWidgets('a late release link cannot pop a route above its sheet', (
    tester,
  ) async {
    final opened = await requestRelease(tester);
    final navigator = Navigator.of(tester.element(find.byType(UpdateSheet)));
    final above = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Another page')),
    );
    unawaited(navigator.push(above));
    await tester.pump();
    opened.complete(true);
    await pumpFrames(tester);
    expect(above.isCurrent, isTrue);
    navigator.pop();
    await pumpFrames(tester);
    expect(find.text('View Release').hitTestable(), findsOneWidget);
  });

  testWidgets('one that is far behind has no way out', (tester) async {
    await show(tester, info: _info(far: true), forced: true);
    expect(find.text('Later'), findsNothing);
    expect(find.text('Skip this version'), findsNothing);
    // The versions between, but not one that says nothing of itself.
    expect(find.textContaining('9.0.0'), findsWidgets);
    expect(find.textContaining('8.9.0'), findsOneWidget);
    expect(find.textContaining('8.8.0'), findsNothing);
    // Not the scrim, a drag down or the back gesture.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Time to catch up'), const Offset(0, 700));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
  });

  testWidgets('the download, its end and a break each say what comes next', (
    tester,
  ) async {
    final info = _info();
    download.debugSet(
      info,
      UpdatePhase.downloading,
      received: 25 * _mb,
      total: 100 * _mb,
    );
    await show(tester, info: info);
    expect(find.text('Downloading 9.0.0'), findsOneWidget);
    expect(find.text('25 of 100 MB'), findsOneWidget);
    expect(find.text('Run in Background'), findsOneWidget);

    download.debugSet(
      info,
      UpdatePhase.failed,
      received: 40 * _mb,
      total: 100 * _mb,
      kept: 40 * _mb,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('40 of 100 MB'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);

    // Nothing was kept, so it says that it starts anew.
    download.debugSet(info, UpdatePhase.failed, total: 100 * _mb);
    await tester.pumpAndSettle();
    expect(find.textContaining('of 100 MB'), findsNothing);

    download.debugSet(
      info,
      UpdatePhase.ready,
      received: 100 * _mb,
      total: 100 * _mb,
      path: '/tmp/none.apk',
    );
    await tester.pumpAndSettle();
    expect(find.text('Install'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a computer asks at the end of one row', (tester) async {
    debugDesktopPlatformOverride = true;
    await show(tester, info: _info(desktop: true), size: const Size(1280, 800));
    expect(find.byType(BottomSheet), findsNothing);
    final row = [
      'Skip this version',
      'Later',
      'Download',
    ].map((label) => tester.getCenter(find.text(label))).toList();
    expect(row.map((point) => point.dy.round()).toSet(), hasLength(1));
    expect(row[0].dx < row[1].dx && row[1].dx < row[2].dx, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('everything stays within a low window', (tester) async {
    debugDesktopPlatformOverride = true;
    await show(tester, info: _info(desktop: true), size: const Size(770, 440));
    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.byType(PictureCard));
    expect(card.top, greaterThanOrEqualTo(0));
    expect(card.bottom, lessThanOrEqualTo(440));
    expect(find.text('Download').hitTestable(), findsOneWidget);
  });

  testWidgets('a computer is told in the corner, and the page stays free', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    final info = _info(desktop: true);
    await show(tester, info: info, size: const Size(1280, 800), quiet: true);
    final card = tester.getRect(find.byType(PictureCard));
    expect(card.left, greaterThan(640));
    expect(card.top, greaterThan(400));
    expect(find.byType(ModalBarrier).hitTestable(), findsNothing);

    // It leads to the whole sheet and goes.
    await tester.tap(find.text("What's New"));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsOneWidget);
    expect(tester.getRect(find.byType(PictureCard)).center.dx, 640);
    expect(find.text('Radio'), findsOneWidget);

    // Closed over a download, the card comes back once that has ended.
    download.debugSet(info, UpdatePhase.downloading, total: 100 * _mb);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run in Background'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
    download.debugSet(info, UpdatePhase.ready, path: '/tmp/none.exe');
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsOneWidget);
    expect(find.text('Restart Now'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('a download finishing while closing shows the corner card', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    final info = _info(desktop: true);
    download.debugSet(info, UpdatePhase.downloading, total: 100 * _mb);
    await show(tester, info: info, size: const Size(1280, 800), animate: true);
    await pumpFrames(tester);

    final route = ModalRoute.of(tester.element(find.byType(UpdateSheet)))!;
    await tester.tap(find.text('Run in Background'));
    await tester.pump(const Duration(milliseconds: 16));
    expect(route.animation!.status, AnimationStatus.reverse);
    download.debugSet(info, UpdatePhase.ready, path: '/tmp/none.exe');
    await pumpFrames(tester);

    expect(find.text('Restart Now').hitTestable(), findsOneWidget);
    final card = find.byType(PictureCard);
    final bounds = tester.getRect(card);
    expect(bounds.left, greaterThan(640));

    // Once fully open, the card still slides out at a constant speed.
    await tester.tap(find.text('Later'));
    await tester.pump();
    const step = Duration(milliseconds: 40);
    await tester.pump(step);
    final moved = tester.getTopLeft(card).dy - bounds.top;
    expect(moved, greaterThan(0));
    await tester.pump(step);
    expect(tester.getTopLeft(card).dy - bounds.top, closeTo(2 * moved, .01));
    await pumpFrames(tester, 6);
    expect(find.byType(UpdateSheet), findsNothing);
  });

  testWidgets('closing the corner card mid-entry keeps its position', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    await show(
      tester,
      info: _info(desktop: true),
      size: const Size(1280, 800),
      quiet: true,
      animate: true,
    );
    final card = find.byType(PictureCard);
    final motion = AppMotion.surface(tester.element(card));
    await tester.pump(motion.duration ~/ 3);
    final top = tester.getTopLeft(card).dy;
    await tester.tap(findByTooltip('Close'));
    await tester.pump();
    expect(tester.getTopLeft(card).dy, closeTo(top, .01));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getTopLeft(card).dy, greaterThan(top));
    await pumpFrames(tester, 6);
    expect(card, findsNothing);
  });

  testWidgets('a closing corner card retires its held news button', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    await show(
      tester,
      info: _info(desktop: true),
      size: const Size(1280, 800),
      quiet: true,
      animate: true,
    );
    await pumpFrames(tester);
    final news = find.text("What's New");
    final focus = Focus.of(tester.element(news));
    expect(focus.canRequestFocus, isTrue);
    final held = await tester.startGesture(tester.getCenter(news));
    await tester.tap(findByTooltip('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(focus.canRequestFocus, isFalse);
    await held.up();
    await pumpFrames(tester);
    expect(find.byType(UpdateSheet), findsNothing);
  });
}
