import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/files_settings_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

void main() {
  for (final mornye in [false, true]) {
    testWidgets('Files scrolls its last row above floating chrome ($mornye)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = const Size(1200, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const inset = 88.0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [settingsProvider.overrideWith(FixedSettingsNotifier.new)],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            // Over every route, as the shell's chrome floats over a part too.
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(padding: const EdgeInsets.only(bottom: inset)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: inset,
                    child: ColoredBox(color: Colors.black),
                  ),
                ],
              ),
            ),
            home: const MornyeSettingsTheme(child: FilesSettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // No network folder chosen: the row says where downloads go, and the
      // row above is divided from it like every other pair.
      expect(
        find.text('Not set. Downloads are saved on this device.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SettingsItem>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is SettingsItem &&
                    widget.title == 'Download Directory',
              ),
            )
            .showDivider,
        isTrue,
      );
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      if (mornye) {
        final filters = find.byWidgetPredicate(
          (widget) =>
              widget is SettingsItem && widget.title == 'Artist Name Filters',
        );
        expect(
          tester.getBottomRight(filters).dy,
          lessThanOrEqualTo(700 - inset),
        );
        await tester.tap(filters);
        await tester.pumpAndSettle();
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
      } else {
        // Material ends the landing on Existing Files; the filters close
        // the Folder Organization part.
        final last = find.byWidgetPredicate(
          (widget) =>
              widget is SettingsSwitchItem &&
              widget.title == 'Remove Empty Folders',
        );
        expect(tester.getBottomRight(last).dy, lessThanOrEqualTo(700 - inset));
        scroll.position.jumpTo(0);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Folder Organization'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Folder Organization'));

        await tester.pumpAndSettle();
        final part = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        part.position.jumpTo(part.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      final contributing = find.byWidgetPredicate(
        (widget) =>
            widget is SettingsSwitchItem &&
            widget.title == 'Filter Contributing Artists',
      );
      expect(
        tester.getBottomRight(contributing).dy,
        lessThanOrEqualTo(700 - inset),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
