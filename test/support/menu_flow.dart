import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

import 'fixed_settings.dart';

/// The forms a menu takes, with the screen of each.
enum MenuForm {
  phone(Size(411, 890)),
  tablet(Size(1180, 820)),
  computer(Size(1280, 800));

  const MenuForm(this.size);

  final Size size;
}

/// Opens a menu about "Tidewater" with [rows] in its [form], and taps
/// [choose] there. With [menu] false the button runs the first row itself.
Future<void> openMenuFlow(
  WidgetTester tester, {
  MenuForm form = MenuForm.phone,
  required List<ContextMenuAction> Function(BuildContext context, WidgetRef ref)
  rows,
  String? choose,
  bool menu = true,
  bool mornye = false,
  List<Override> overrides = const [],
}) async {
  debugDesktopPlatformOverride = form == MenuForm.computer;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view
    ..physicalSize = form.size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (overrides.isEmpty)
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
        ...overrides,
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => menu
                    ? showContextMenu(
                        context,
                        position: const Offset(300, 200),
                        subject: const MenuSubject(title: 'Tidewater'),
                        groups: [rows(context, ref)],
                      )
                    : rows(context, ref).first.onSelected!(),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  if (menu) {
    await tester.pumpAndSettle();
    if (choose != null) await tester.tap(find.text(choose).last);
  }
  await turnPage(tester);
}

/// Lets a page turn; a loading mark never settles.
Future<void> turnPage(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// How many sheets, cards, menus and dialogs are open over the page.
int openSurfaces() =>
    find.byType(ModalBarrier, skipOffstage: false).evaluate().length - 1;

Finder backButton() => find.byTooltip('Back').hitTestable();
