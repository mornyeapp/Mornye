import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_announcement_dialog.dart';
import 'package:mornye/widgets/desktop/desktop_alert_panel.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/update_dialog.dart';

import 'support/reduced_motion.dart';

const _update = UpdateInfo(
  version: '9.0.0',
  changelog: '## Added\n- Faster library scans\n',
  downloadUrl: 'https://example.com/release',
);

const _notice = RemoteAnnouncement(
  id: 'notice',
  enabled: true,
  title: 'Service notice',
  message: 'Some sources are paused tonight.',
  ctaEnabled: true,
  ctaLabel: 'Read more',
  ctaUrl: 'https://example.com/notice',
);

Future<void> _open(
  WidgetTester tester, {
  required bool mornye,
  required void Function(BuildContext context) show,
  Size size = const Size(1200, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (!mornye) reduceMotion(tester);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => show(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder _push(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(DesktopPushButton),
);

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() => debugDesktopPlatformOverride = null);

  testWidgets('a Mornye computer shows the update as an alert panel', (
    tester,
  ) async {
    var disabled = 0;
    await _open(
      tester,
      mornye: true,
      show: (context) => showUpdateDialog(
        context,
        updateInfo: _update,
        onDisableUpdates: () => disabled++,
      ),
    );
    expect(find.byType(DesktopAlertPanel), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Update Available')).style?.fontSize,
      13,
    );
    final install = _push('View Release');
    expect(tester.widget<DesktopPushButton>(install).accent, isTrue);
    expect(
      tester.getSize(
        find.descendant(of: install, matching: find.byType(CupertinoButton)),
      ),
      isA<Size>().having((size) => size.height, 'height', 28),
    );
    expect(_push('Later'), findsOneWidget);
    // The panel stays narrow, not a phone sheet across the window.
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(DesktopAlertPanel),
              matching: find.byType(MornyeGlassPanel),
            ),
          )
          .width,
      desktopAlertPanelWidth,
    );
    await tester.tap(_push("Don't remind"));
    await tester.pumpAndSettle();
    expect(disabled, 1);
    expect(find.byType(UpdateDialog), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a required update offers no way to put it off', (tester) async {
    await _open(
      tester,
      mornye: true,
      show: (context) => showUpdateDialog(
        context,
        updateInfo: const UpdateInfo(
          version: '9.0.0',
          changelog: '',
          downloadUrl: 'https://example.com/release',
          releasesBehind: 4,
        ),
        forced: true,
        onDisableUpdates: () => fail('Cannot disable a required update'),
      ),
    );
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    expect(find.text("Don't remind"), findsNothing);
    expect(_push('View Release'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a Mornye computer closes a notice with a push button', (
    tester,
  ) async {
    var dismissals = 0;
    await _open(
      tester,
      mornye: true,
      show: (context) => showAppAnnouncementDialog(
        context,
        announcements: const [_notice],
        onDismiss: (_) => dismissals++,
      ),
    );
    expect(find.byType(DesktopAlertPanel), findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
    expect(tester.widget<DesktopPushButton>(_push('Read more')).accent, true);
    await tester.tap(_push('Close'));
    await tester.pumpAndSettle();
    expect(dismissals, 1);
    expect(find.byType(AppAnnouncementDialog), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  for (final (style, mornye, desktop) in [
    ('Mornye computer', true, true),
    ('Material computer', false, true),
    ('Mornye phone', true, false),
    ('Material phone', false, false),
  ]) {
    testWidgets('a link that cannot open says so in the notice ($style)', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(launcher, (_) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
      await _open(
        tester,
        mornye: mornye,
        size: desktop ? const Size(1200, 800) : const Size(400, 800),
        show: (context) => showAppAnnouncementDialog(
          context,
          announcements: const [_notice],
          onDismiss: (_) {},
        ),
      );
      await tester.tap(find.text('Read more'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AppAnnouncementDialog),
          matching: find.text('Unable to open link. Please try again.'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }

  for (final mornye in [false, true]) {
    testWidgets('other layouts keep their dialogs (Mornye: $mornye)', (
      tester,
    ) async {
      // Material on a computer, or Mornye on a phone.
      if (mornye) debugDesktopPlatformOverride = false;
      await _open(
        tester,
        mornye: mornye,
        show: (context) => showUpdateDialog(
          context,
          updateInfo: _update,
          onDisableUpdates: () {},
        ),
      );
      expect(find.byType(DesktopAlertPanel), findsNothing);
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.text('Later'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}
