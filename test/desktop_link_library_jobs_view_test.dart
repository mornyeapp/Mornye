import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_library_jobs_host.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/desktop/desktop_link_library_jobs_view.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/link/link_library_actions.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/tooltip_finder.dart';

class _Host extends LinkDesktopHost {
  _Host(this.jobs);

  final List<LinkHostedLibraryJob> jobs;
  final cancelled = <String>[];

  @override
  LinkDesktopHostState build() => LinkDesktopHostState(
    devices: const [
      LinkPairedDevice(deviceId: 'phone-a', name: 'Pixel', platform: 'android'),
      LinkPairedDevice(deviceId: 'phone-b', name: 'iPhone', platform: 'ios'),
    ],
    libraryJobs: jobs,
  );

  @override
  void cancelLibraryJob(String deviceId, String id) =>
      cancelled.add('$deviceId:$id');
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets(
      'desktop file changes show requesting phones and results ($mornye)',
      (tester) async {
        final host = _Host([
          (
            deviceId: 'phone-a',
            job: const LinkLibraryJob(
              id: 'metadata',
              action: LinkLibraryAction.editMetadata,
              status: LinkLibraryJobStatus.completed,
              total: 1,
              finished: 1,
              succeeded: 1,
              results: [
                {'title': 'Renamed song'},
              ],
            ),
          ),
          (
            deviceId: 'phone-b',
            job: const LinkLibraryJob(
              id: 'convert',
              action: LinkLibraryAction.convert,
              status: LinkLibraryJobStatus.running,
              total: 2,
              currentTitle: 'Converting song',
            ),
          ),
          (
            deviceId: 'phone-a',
            job: const LinkLibraryJob(
              id: 'delete',
              action: LinkLibraryAction.delete,
              status: LinkLibraryJobStatus.completed,
              total: 1,
              finished: 1,
              results: [
                {'title': 'Missing song', 'error': 'operation_failed'},
              ],
            ),
          ),
          (
            deviceId: 'phone-b',
            job: const LinkLibraryJob(
              id: 'read',
              action: LinkLibraryAction.readMetadata,
              status: LinkLibraryJobStatus.completed,
              total: 1,
            ),
          ),
        ]);
        tester.view.physicalSize = const Size(1000, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [linkDesktopHostProvider.overrideWith(() => host)],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 560,
                    child: DesktopLinkLibraryJobsView(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rows = tester
            .widgetList<LinkLibraryJobRow>(find.byType(LinkLibraryJobRow))
            .toList();
        expect(rows.map((row) => row.job.id), [
          'delete',
          'convert',
          'metadata',
        ]);
        expect(rows.map((row) => row.deviceName), ['Pixel', 'iPhone', 'Pixel']);
        expect(find.text('Renamed song'), findsOneWidget);
        expect(find.textContaining('Missing song:'), findsOneWidget);
        expect(find.textContaining('From iPhone'), findsOneWidget);
        await tester.tap(findByTooltip('Stop after the current song'));
        expect(host.cancelled, ['phone-b:convert']);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Material: a computer lists file changes on the sheet edges', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final host = _Host([
      (
        deviceId: 'phone-b',
        job: const LinkLibraryJob(
          id: 'convert',
          action: LinkLibraryAction.convert,
          status: LinkLibraryJobStatus.running,
          total: 2,
          currentTitle: 'Converting song',
        ),
      ),
    ]);
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [linkDesktopHostProvider.overrideWith(() => host)],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: Center(
              child: SizedBox(width: 560, child: DesktopLinkLibraryJobsView()),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    // The box takes the inset every settings group has, nothing more.
    final view = find.byType(DesktopLinkLibraryJobsView);
    final row = find.byType(SettingsItem);
    expect(
      tester.getTopLeft(row).dx - tester.getTopLeft(view).dx,
      settingsHorizontalInset(tester.element(view), 560),
    );
    // The computer stops after the current song; the row says it heard.
    final spinner = find.descendant(
      of: row,
      matching: find.byType(AppLoadingIndicator),
    );
    expect(spinner, findsNothing);
    await tester.tap(findByTooltip('Stop after the current song'));
    await tester.pump();
    expect(host.cancelled, ['phone-b:convert']);
    expect(spinner, findsOneWidget);
  });

  group('Mornye on a computer', () {
    setUp(() => debugDesktopPlatformOverride = true);
    tearDown(() => debugDesktopPlatformOverride = null);

    Future<void> pump(WidgetTester tester, _Host host) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [linkDesktopHostProvider.overrideWith(() => host)],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: Center(
                child: SizedBox(
                  width: 560,
                  child: DesktopLinkLibraryJobsView(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('file changes are plain rows that still stop', (tester) async {
      final host = _Host([
        (
          deviceId: 'phone-b',
          job: const LinkLibraryJob(
            id: 'convert',
            action: LinkLibraryAction.convert,
            status: LinkLibraryJobStatus.running,
            total: 2,
            currentTitle: 'Converting song',
          ),
        ),
      ]);
      await pump(tester, host);
      expect(find.byType(SettingsGroup), findsNothing);
      expect(
        find.descendant(
          of: find.byType(LinkLibraryJobRow),
          matching: find.byType(DesktopPlainRow),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('From iPhone'), findsOneWidget);
      await tester.tap(findByTooltip('Stop after the current song'));
      expect(host.cancelled, ['phone-b:convert']);
    });

    testWidgets('no file changes is a gray line', (tester) async {
      await pump(tester, _Host(const []));
      expect(find.byType(NetworkDesktopNote), findsOneWidget);
      expect(find.text('No file changes yet'), findsOneWidget);
      expect(find.byType(EmptyState), findsNothing);
    });
  });
}
