import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_announcement_dialog.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/update_dialog.dart';

import 'support/tooltip_finder.dart';

Widget _app(ThemeData theme, Widget Function(BuildContext) dialog) =>
    ProviderScope(
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () => showAppDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: dialog,
              ),
            ),
          ),
        ),
      ),
    );

const _info = UpdateInfo(
  version: '9.0.0',
  changelog: '- Better playback',
  downloadUrl: 'https://example.com/release',
);

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.single;
    view.physicalSize = const Size(393, 851);
    view.devicePixelRatio = 1;
  });
  tearDown(() {
    TestWidgetsFlutterBinding.instance.platformDispatcher.views.single.reset();
  });

  testWidgets('a phone update offers Later as the tonal second step', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      _app(
        AppTheme.dark(),
        (_) => UpdateDialog(
          updateInfo: _info,
          onDismiss: () => dismissed++,
          onDisableUpdates: () {},
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final later = tester.widget<ExpressiveButton>(
      find.ancestor(
        of: find.text('Later'),
        matching: find.byType(ExpressiveButton),
      ),
    );
    expect(later.tonal, isTrue);
    // The notice sits under the title, not squeezed beside the icon.
    final title = tester.getRect(find.text('Update Available'));
    final notice = tester.getRect(find.text('A new version is ready'));
    expect(notice.top, greaterThan(title.bottom));
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
    expect(find.byType(UpdateDialog), findsNothing);
  });

  testWidgets('a phone announcement closes from the foot, not a corner X', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      _app(
        AppTheme.dark(),
        (_) => AppAnnouncementDialog(
          announcement: const RemoteAnnouncement(
            id: 'n',
            enabled: true,
            title: 'Service notice',
            message: 'An announcement without an external action.',
            dismissible: false,
          ),
          onDismiss: () => dismissed++,
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(findByTooltip('Close'), findsNothing);
    final close = tester.widget<AppDialogAction>(
      find.ancestor(
        of: find.text('Close'),
        matching: find.byType(AppDialogAction),
      ),
    );
    // With no link, closing is the one action and takes the fill.
    expect(close.filled, isTrue);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
    expect(find.text('Service notice'), findsNothing);
  });

  testWidgets('a Mornye phone keeps the corner X', (tester) async {
    await tester.pumpWidget(
      _app(
        MornyeTheme.build(Brightness.dark),
        (_) => AppAnnouncementDialog(
          announcement: const RemoteAnnouncement(
            id: 'n',
            enabled: true,
            title: 'Service notice',
            message: 'An announcement without an external action.',
          ),
          onDismiss: () {},
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(findByTooltip('Close'), findsOneWidget);
    expect(find.text('Close'), findsNothing);
  });
}
