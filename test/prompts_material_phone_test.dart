import 'dart:math' as math;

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
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/error_card.dart' show StateBadge;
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

/// A page whose Open button runs [open], for prompts with their own helper.
Widget _opener(void Function(BuildContext) open, {ThemeData? theme}) =>
    ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () => open(context),
            ),
          ),
        ),
      ),
    );

/// [sheet] at the foot of a page, as the update sheet sits.
Widget _sheet(Widget sheet) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Align(alignment: Alignment.bottomCenter, child: sheet),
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

  testWidgets('a phone update is a sheet: version step, notes, Later below', (
    tester,
  ) async {
    await tester.pumpWidget(
      _opener(
        (context) => showUpdateDialog(
          context,
          updateInfo: const UpdateInfo(
            version: '9.0.0',
            changelog: '## Added\n- Better playback\n## Fixed\n- A crash',
            downloadUrl: 'https://example.com/release',
          ),
          onDisableUpdates: () {},
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(StateBadge), findsOneWidget);
    expect(find.text('v9.0.0'), findsOneWidget);
    // The notes are headed lists, not one block of text.
    expect(find.text('Added'), findsOneWidget);
    expect(find.text('Better playback'), findsOneWidget);
    expect(find.text('Fixed'), findsOneWidget);
    // The main action spans the sheet above the quiet choices.
    final main = tester.getRect(find.text('View Release'));
    final later = tester.getRect(find.text('Later'));
    expect(later.top, greaterThan(main.bottom));
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsNothing);
  });

  testWidgets('a required update offers no way out', (tester) async {
    await tester.pumpWidget(
      _opener(
        (context) => showUpdateDialog(
          context,
          updateInfo: const UpdateInfo(
            version: '9.0.0',
            changelog: '- Better playback',
            downloadUrl: 'https://example.com/release',
            releasesBehind: 4,
          ),
          forced: true,
          onDisableUpdates: () {},
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Later'), findsNothing);
    expect(find.text("Don't remind"), findsNothing);
    // Not the scrim, a drag down or the back gesture.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Update required'), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsOneWidget);
  });

  testWidgets('a download shows its size and percent in plain numbers', (
    tester,
  ) async {
    var cancelled = 0;
    await tester.pumpWidget(
      _sheet(
        UpdatePromptSheet(
          info: _info,
          phase: UpdateSheetPhase.downloading,
          offerLabel: 'Download & Install',
          onPrimary: () {},
          received: 12 * 1024 * 1024,
          total: 48 * 1024 * 1024,
          onCancel: () => cancelled++,
        ),
      ),
    );
    expect(find.text('12.0 / 48.0 MB'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('Download & Install'), findsNothing);
    await tester.tap(find.text('Cancel'));
    expect(cancelled, 1);
  });

  testWidgets('a download of unknown length shows what has arrived', (
    tester,
  ) async {
    await tester.pumpWidget(
      _sheet(
        UpdatePromptSheet(
          info: _info,
          phase: UpdateSheetPhase.downloading,
          offerLabel: 'Download & Install',
          onPrimary: () {},
          received: 3 * 1024 * 1024,
        ),
      ),
    );
    expect(find.text('3.0 MB'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('a failed download offers Retry and marks the badge', (
    tester,
  ) async {
    var retried = 0;
    await tester.pumpWidget(
      _sheet(
        UpdatePromptSheet(
          info: _info,
          phase: UpdateSheetPhase.failed,
          offerLabel: 'Download & Install',
          onPrimary: () => retried++,
          onLater: () {},
        ),
      ),
    );
    expect(find.text('Download failed'), findsOneWidget);
    expect(tester.widget<StateBadge>(find.byType(StateBadge)).failure, isTrue);
    await tester.tap(find.text('Retry'));
    expect(retried, 1);
    expect(find.text('Later'), findsOneWidget);
  });

  testWidgets('a finished download hands the file to Install again', (
    tester,
  ) async {
    var installs = 0;
    await tester.pumpWidget(
      _sheet(
        UpdatePromptSheet(
          info: _info,
          phase: UpdateSheetPhase.ready,
          offerLabel: 'Download & Install',
          onPrimary: () => installs++,
        ),
      ),
    );
    expect(find.text('A new version is ready'), findsOneWidget);
    await tester.tap(find.text('Install'));
    expect(installs, 1);
  });

  testWidgets('Later and Don\'t remind stack once a label would wrap', (
    tester,
  ) async {
    // The test font draws every glyph as wide as it is tall.
    Future<void> pump(double width, double scale) {
      tester.view.physicalSize = Size(width, 780);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      return tester.pumpWidget(
        _sheet(
          UpdatePromptSheet(
            info: _info,
            phase: UpdateSheetPhase.offer,
            offerLabel: 'Download & Install',
            onPrimary: () {},
            onLater: () {},
            onDontRemind: () {},
          ),
        ),
      );
    }

    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(600, 1);
    final later = tester.getCenter(find.text('Later'));
    final skip = tester.getCenter(find.text("Don't remind"));
    expect(later.dy, skip.dy);

    await pump(360, 1.3);
    final stackedLater = tester.getCenter(find.text('Later'));
    final stackedSkip = tester.getCenter(find.text("Don't remind"));
    expect(stackedLater.dx, stackedSkip.dx);
    expect(stackedSkip.dy, greaterThan(stackedLater.dy));
  });

  testWidgets('a phone confirm stacks a calm destructive action over Cancel', (
    tester,
  ) async {
    final theme = AppTheme.dark();
    await tester.pumpWidget(
      _opener(
        theme: theme,
        (context) => showAppConfirmDialog(
          context,
          title: 'Delete 3 songs?',
          message: 'The files leave this phone.',
          confirmLabel: 'Delete',
          destructive: true,
          // A caller's red fill gives way to the calm destructive look.
          confirmStyle: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final delete = find.ancestor(
      of: find.text('Delete'),
      matching: find.byType(ExpressiveButton),
    );
    final cancel = find.ancestor(
      of: find.text('Cancel'),
      matching: find.byType(ExpressiveButton),
    );
    expect(tester.getRect(delete).bottom, lessThan(tester.getRect(cancel).top));
    expect(tester.getRect(delete).width, tester.getRect(cancel).width);
    final style = tester.widget<ExpressiveButton>(delete).style!;
    expect(
      style.backgroundColor!.resolve(const {}),
      promptDangerFill(theme.colorScheme),
    );
    expect(style.foregroundColor!.resolve(const {}), theme.colorScheme.error);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 3 songs?'), findsNothing);
  });

  testWidgets('a phone confirm with two bare labels fills the confirming one', (
    tester,
  ) async {
    await tester.pumpWidget(
      _opener(
        theme: AppTheme.dark(),
        (context) => showAppConfirmDialog(
          context,
          title: 'Volume warning',
          message: 'The output may be loud.',
          confirmLabel: 'I understand',
          filled: false,
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    ExpressiveButton button(String label) => tester.widget<ExpressiveButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byType(ExpressiveButton),
      ),
    );
    // Stacked, two text buttons would look the same.
    expect(button('I understand').tonal, isTrue);
    expect(button('I understand').text, isFalse);
    expect(button('Cancel').text, isTrue);
    expect(
      tester.getRect(find.text('I understand')).bottom,
      lessThan(tester.getRect(find.text('Cancel')).top),
    );
    await tester.tap(find.text('I understand'));
    await tester.pumpAndSettle();
    expect(find.text('Volume warning'), findsNothing);
  });

  test('the destructive label stays readable on its tint', () {
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance(), b.computeLuminance());
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    for (final seed in [null, Colors.blue, Colors.red, Colors.purple]) {
      for (final scheme in [
        AppTheme.light(seedColor: seed).colorScheme,
        AppTheme.dark(seedColor: seed).colorScheme,
        AppTheme.dark(seedColor: seed, isAmoled: true).colorScheme,
      ]) {
        expect(
          contrast(scheme.error, promptDangerFill(scheme)),
          greaterThanOrEqualTo(4.5),
          reason: '${scheme.brightness} seed $seed',
        );
      }
    }
  });

  testWidgets('an alert icon in the error colour becomes an error badge', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        AppTheme.light(),
        (context) => AppAlertDialog(
          icon: AppIcon(
            Icons.folder_off_outlined,
            color: Theme.of(context).colorScheme.error,
          ),
          title: const Text('Folder access lost'),
          content: const Text('Downloads fail until you choose it again.'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<StateBadge>(find.byType(StateBadge)).failure, isTrue);
    final badge = tester.getRect(find.byType(StateBadge));
    final title = tester.getRect(find.text('Folder access lost'));
    expect(badge.left, title.left);
    expect(title.top, greaterThan(badge.bottom));
  });

  testWidgets('a phone announcement closes from the foot, not a corner X', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      _opener(
        (context) => showAppAnnouncementDialog(
          context,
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
    expect(find.byType(BottomSheet), findsOneWidget);
    // Neither the scrim nor the back gesture closes it.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Service notice'), findsOneWidget);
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
