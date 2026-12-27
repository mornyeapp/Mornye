import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_announcement_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/error_card.dart' show StateBadge;
import 'package:mornye/widgets/expressive_button.dart';

import 'support/reduced_motion.dart';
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
    reduceMotion(tester);
    var dismissed = 0;
    await tester.pumpWidget(
      _opener(
        (context) => showAppAnnouncementDialog(
          context,
          announcements: const [
            RemoteAnnouncement(
              id: 'n',
              enabled: true,
              title: 'Service notice',
              message: 'An announcement without an external action.',
              dismissible: false,
            ),
          ],
          onDismiss: (_) => dismissed++,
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
    // With no link, having read it is the one action.
    expect(find.byType(ExpressiveButton), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(dismissed, 1);
    expect(find.text('Service notice'), findsNothing);
  });

  for (final priority in ['normal', 'high']) {
    testWidgets('a $priority announcement puts its link above Close', (
      tester,
    ) async {
      reduceMotion(tester);
      var dismissed = 0;
      await tester.pumpWidget(
        _opener(
          (context) => showAppAnnouncementDialog(
            context,
            announcements: [
              RemoteAnnouncement(
                id: 'n',
                enabled: true,
                title: 'Service notice',
                message: 'An announcement with a link.',
                ctaEnabled: true,
                ctaLabel: 'Read more',
                ctaUrl: 'https://example.com/notice',
                priority: priority,
              ),
            ],
            onDismiss: (_) => dismissed++,
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Got it'), findsNothing);
      expect(
        tester.getRect(find.text('Read more')).bottom,
        lessThan(tester.getRect(find.text('Close')).top),
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(dismissed, 1);
      expect(find.text('Service notice'), findsNothing);
    });
  }

  testWidgets('a Mornye phone keeps the corner X', (tester) async {
    await tester.pumpWidget(
      _app(
        MornyeTheme.build(Brightness.dark),
        (_) => AppAnnouncementDialog(
          announcements: const [
            RemoteAnnouncement(
              id: 'n',
              enabled: true,
              title: 'Service notice',
              message: 'An announcement without an external action.',
            ),
          ],
          onDismiss: (_) {},
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(findByTooltip('Close'), findsOneWidget);
    expect(find.text('Close'), findsNothing);
  });
}
