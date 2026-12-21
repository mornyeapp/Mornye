import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart'
    show DesktopSidebar;

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// An artist page's deep artwork colour, which tints the side pane.
const _artistTint = Color(0xff1c1511);

void main() {
  setUp(() => debugDesktopPlatformOverride = true);
  tearDown(() {
    debugDesktopPlatformOverride = null;
    ShellNavigationService.chromeSurface.value = null;
  });

  for (final brightness in Brightness.values) {
    for (final tint in [null, _artistTint]) {
      final name =
          '${brightness.name}${tint == null ? '' : ' under an artist tint'}';
      testWidgets('Mornye: the side pane\'s note reads on its fill ($name)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1000, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        ShellNavigationService.chromeSurface.value = tint;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentMediaItemProvider.overrideWithBuild(
                (ref, notifier) => Stream.value(null),
              ),
            ],
            child: MaterialApp(
              theme: MornyeTheme.build(brightness),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: SizedBox.expand()),
                    DesktopInspector(panel: DesktopInspectorPanel.upNext),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final note = find.text('Nothing is playing');
        final context = tester.element(note);
        final scheme = Theme.of(context).colorScheme;
        final fill = DesktopSidebar.panelColor(context, tint);
        final color = tester.widget<Text>(note).style!.color!;
        expect(_contrast(color, fill), greaterThanOrEqualTo(4.5));
        // Where the theme's grey already reads, it stays.
        if (_contrast(scheme.onSurfaceVariant, fill) >= 4.5) {
          expect(color, scheme.onSurfaceVariant);
        }
      });
    }
  }
}
