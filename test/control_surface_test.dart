import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/settings_group.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Reports what a control sees where it is built.
class _Probe extends StatelessWidget {
  const _Probe(this.report);

  final void Function(Color control, Color field, Color? behind) report;

  @override
  Widget build(BuildContext context) {
    report(
      restingControlFill(context),
      restingFieldFill(context),
      ControlSurface.maybeOf(context)?.color,
    );
    return const SizedBox(height: 48);
  }
}

void main() {
  late BuildContext host;

  Future<void> pump(WidgetTester tester, ThemeData theme, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                host = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
  }

  for (final (name, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    for (final (device, size) in [
      ('phone', const Size(400, 900)),
      ('tablet', const Size(1000, 900)),
    ]) {
      testWidgets('controls show on every surface, $name $device', (
        tester,
      ) async {
        await pump(tester, theme, size);
        final seen = <String, (Color, Color, Color?)>{};
        Widget probe(String where) => _Probe(
          (control, field, behind) => seen[where] = (control, field, behind),
        );
        showAppModalBottomSheet<void>(
          context: host,
          builder: (_) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              probe('sheet'),
              SettingsGroup(connected: true, children: [probe('sheet box')]),
            ],
          ),
        );
        await tester.pumpAndSettle();
        Navigator.of(host, rootNavigator: true).pop();
        await tester.pumpAndSettle();
        showAppDialog<void>(
          context: host,
          builder: (_) => AppAlertDialog(content: probe('dialog')),
        );
        await tester.pumpAndSettle();
        Navigator.of(host, rootNavigator: true).pop();
        await tester.pumpAndSettle();

        expect(seen.keys, ['sheet', 'sheet box', 'dialog']);
        for (final MapEntry(key: where, value: (control, field, behind))
            in seen.entries) {
          expect(_contrast(control, behind!), greaterThan(1.05), reason: where);
          expect(_contrast(field, behind), greaterThan(1.05), reason: where);
        }
      });
    }

    testWidgets('a choice in a box on a page shows, $name tablet', (
      tester,
    ) async {
      await pump(tester, theme, const Size(1000, 900));
      late (Color, Color?) seen;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: SettingsGroup(
            connected: true,
            children: [
              _Probe((control, _, behind) => seen = (control, behind)),
            ],
          ),
        ),
      );
      expect(_contrast(seen.$1, seen.$2!), greaterThan(1.05));
    });

    testWidgets('a plain field in a dialog is not its colour, $name', (
      tester,
    ) async {
      await pump(tester, theme, const Size(400, 900));
      showAppDialog<void>(
        context: host,
        builder: (_) => const AppAlertDialog(
          content: TextField(decoration: InputDecoration(labelText: 'Token')),
        ),
      );
      await tester.pumpAndSettle();
      final fill = tester
          .widget<InputDecorator>(find.byType(InputDecorator))
          .decoration
          .fillColor;
      expect(fill, isNot(theme.colorScheme.surfaceContainerHigh));
    });
  }

  testWidgets('a chip that cannot be chosen never outshines one that can', (
    tester,
  ) async {
    for (final reduced in [false, true]) {
      await pump(tester, AppTheme.dark(), const Size(400, 900));
      late Color sheet;
      showAppModalBottomSheet<void>(
        context: host,
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: Builder(
            builder: (context) {
              sheet = ControlSurface.maybeOf(context)!.color;
              return Row(
                children: [
                  AppChoiceChip(
                    label: const Text('Open'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                  const AppChoiceChip(
                    label: Text('Closed'),
                    selected: false,
                    onSelected: null,
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The framework's chip paints its fill as ink, the package's does not.
      Color fill(String label) {
        final chip = find.widgetWithText(AppChoiceChip, label);
        Finder within(Type type) =>
            find.descendant(of: chip, matching: find.byType(type));
        final color = reduced
            ? (tester.widget<Ink>(within(Ink)).decoration! as ShapeDecoration)
                  .color!
            : tester.widget<Material>(within(Material).first).color!;
        return Color.alphaBlend(color, sheet);
      }

      expect(
        _contrast(fill('Closed'), sheet),
        lessThan(_contrast(fill('Open'), sheet)),
        reason: 'reduced motion: $reduced',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets("Mornye's progress track shows in its boxes", (tester) async {
    for (final brightness in Brightness.values) {
      final theme = MornyeTheme.build(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const SettingsGroup(
            children: [AppProgressIndicator.linear(value: 0.3)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final box = theme.colorScheme.surfaceContainer;
      final track = tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .backgroundColor!;
      expect(
        _contrast(Color.alphaBlend(track, box), box),
        greaterThan(1.05),
        reason: brightness.name,
      );
    }
  });
}
