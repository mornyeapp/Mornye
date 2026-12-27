import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_announcement_dialog.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/picture_sheet/news_picture.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

import 'support/reduced_motion.dart';
import 'support/tooltip_finder.dart';

RemoteAnnouncement _message(
  String id,
  List<Map<String, Object?>> buttons, {
  String? icon,
}) => RemoteAnnouncement.fromJson({
  'id': id,
  'title': 'Title $id',
  'message': 'Text $id',
  'icon': icon,
  'buttons': buttons,
});

Future<List<String>> _open(
  WidgetTester tester,
  List<RemoteAnnouncement> messages, {
  bool mornye = false,
  bool desktop = false,
  Map<String, VoidCallback> pages = const {},
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = desktop
      ? const Size(1200, 800)
      : const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (!mornye) reduceMotion(tester);
  final closed = <String>[];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () => showAppAnnouncementDialog(
                context,
                announcements: messages,
                onDismiss: (message) => closed.add(message.id),
                pages: pages,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return closed;
}

void main() {
  final platform = TargetPlatformVariant.only(TargetPlatform.macOS);

  for (final (style, mornye, desktop) in [
    ('Material phone', false, false),
    ('Material computer', false, true),
    ('Mornye phone', true, false),
    ('Mornye computer', true, true),
  ]) {
    testWidgets('several messages take turns in one sheet ($style)', (
      tester,
    ) async {
      final closed = await _open(
        tester,
        [
          _message('a', [
            {'label': 'Done'},
          ], icon: 'heart'),
          _message('b', [
            {'label': 'Done'},
          ]),
        ],
        mornye: mornye,
        desktop: desktop,
      );
      expect(find.text('Title b'), findsNothing);

      final done = tester.getCenter(find.text('Done'));
      await tester.tapAt(done);
      await tester.pump(const Duration(milliseconds: 60));
      // The second half of a double tap closes nothing.
      await tester.tapAt(done);
      await tester.pumpAndSettle();
      expect(closed, ['a']);
      expect(find.text('Title a'), findsNothing);
      expect(find.text('Text b'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(closed, ['a', 'b']);
      expect(find.byType(AppAnnouncementDialog), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: platform);
  }

  testWidgets('the picture takes the sign of its message', (tester) async {
    await _open(tester, [
      _message('a', const [], icon: 'heart'),
      _message('b', const [], icon: 'not a sign'),
    ]);
    IconData sign() {
      final picture = tester
          .widget<PictureSheet>(find.byType(PictureSheet))
          .picture;
      return newsIcon((picture as NewsPicture).icon, urgent: false);
    }

    expect(sign(), Icons.favorite_rounded);
    // More to read: the app's own word for closing says so.
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(sign(), Icons.campaign_rounded);
    expect(find.text('Got it'), findsOneWidget);
  });

  testWidgets('a phone keeps the order of the buttons', (tester) async {
    await _open(
      tester,
      [
        _message('a', [
          {'label': 'Not now', 'look': 'text'},
          {'label': 'Support', 'page': 'donate', 'look': 'main'},
          {'label': 'Read', 'url': 'https://example.test/news'},
        ]),
      ],
      pages: {'donate': () {}},
    );
    final tops = [
      for (final label in ['Not now', 'Support', 'Read'])
        tester.getTopLeft(find.text(label)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(tops.toSet(), hasLength(3));
  });

  for (final (first, second, stacked) in [
    ('Yes', 'No', false),
    ('Support the people behind it', 'Read everything that is new', true),
  ]) {
    final way = stacked ? 'over each other' : 'side by side';
    testWidgets('a computer has two filled buttons $way', (tester) async {
      await _open(
        tester,
        [
          _message('a', [
            {'label': first, 'page': 'donate'},
            {'label': second, 'page': 'donate', 'look': 'soft'},
          ]),
        ],
        desktop: true,
        pages: {'donate': () {}},
      );
      final top = tester.getCenter(find.text(first)).dy;
      final other = tester.getCenter(find.text(second)).dy;
      expect(top, stacked ? lessThan(other) : other);
    }, variant: platform);
  }

  testWidgets('a Mornye computer has the first button at the end', (
    tester,
  ) async {
    await _open(
      tester,
      [
        _message('a', [
          {'label': 'Support', 'page': 'donate'},
          {'label': 'Close it'},
        ]),
      ],
      mornye: true,
      desktop: true,
      pages: {'donate': () {}},
    );
    DesktopPushButton button(String label) =>
        tester.widget(find.widgetWithText(DesktopPushButton, label));
    expect(button('Support').accent, isTrue);
    expect(button('Close it').accent, isFalse);
    expect(
      tester.getCenter(find.text('Support')).dx,
      greaterThan(tester.getCenter(find.text('Close it')).dx),
    );
  }, variant: platform);

  testWidgets('a Mornye phone has the X only for a button without words', (
    tester,
  ) async {
    await _open(tester, [
      _message('a', [
        {'label': 'Close it'},
      ]),
      _message('b', const []),
    ], mornye: true);
    expect(findByTooltip('Close'), findsNothing);
    await tester.tap(find.text('Close it'));
    await tester.pumpAndSettle();
    expect(findByTooltip('Close'), findsOneWidget);
  });

  testWidgets('a page of the app opens in place of the sheet', (tester) async {
    var opened = 0;
    final closed = await _open(
      tester,
      [
        _message('a', [
          {'label': 'Support', 'page': 'donate'},
        ]),
        _message('b', const []),
      ],
      pages: {'donate': () => opened++},
    );
    await tester.tap(find.text('Support'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    // The other message is still there at the next start.
    expect(closed, ['a']);
    expect(find.byType(AppAnnouncementDialog), findsNothing);
  });

  testWidgets('a link ends its message unless it keeps it open', (
    tester,
  ) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (_) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final closed = await _open(tester, [
      _message('a', [
        {
          'label': 'Look',
          'url': 'https://example.test/look',
          'keeps_open': true,
        },
        {'label': 'Read', 'url': 'https://example.test/news'},
      ]),
      _message('b', const []),
    ]);
    await tester.tap(find.text('Look'));
    await tester.pumpAndSettle();
    expect(closed, isEmpty);
    expect(find.text('Text a'), findsOneWidget);
    await tester.tap(find.text('Read'));
    await tester.pumpAndSettle();
    expect(closed, ['a']);
    expect(find.text('Text b'), findsOneWidget);
  });
}
