import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/widgets/player_look/look_clock.dart';

void main() {
  for (final face in LookFace.values.where((face) => face.fills)) {
    testWidgets('a new palette keeps the ${face.name} cover mask', (
      tester,
    ) async {
      final read = LookNow.read;
      var now = DateTime(2024, 3, 8, 12, 40);
      LookNow.read = () => now;
      addTearDown(() => LookNow.read = read);
      const size = Size(300, 82);
      final theme = AppTheme.dark();
      final scheme = theme.colorScheme;
      var images = 0;
      final open = <ui.Image>{};
      final (create, dispose) = (ui.Image.onCreate, ui.Image.onDispose);
      ui.Image.onCreate = (image) {
        create?.call(image);
        // The mask has the room around the digits at twice their scale.
        if (image.width == 614 && image.height == 178) {
          images++;
          open.add(image);
        }
      };
      ui.Image.onDispose = (image) {
        dispose?.call(image);
        open.remove(image);
      };
      addTearDown(() {
        ui.Image.onCreate = create;
        ui.Image.onDispose = dispose;
      });
      final palette = ValueNotifier(0);
      addTearDown(palette.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Center(
              child: ValueListenableBuilder(
                valueListenable: palette,
                builder: (context, i, _) {
                  final color = Color.lerp(
                    scheme.primary,
                    scheme.tertiary,
                    i / 13,
                  )!;
                  return Theme(
                    data: theme.copyWith(
                      colorScheme: scheme.copyWith(
                        primary: color,
                        onSurface: Color.lerp(
                          scheme.onSurface,
                          scheme.primary,
                          i / 13,
                        ),
                      ),
                    ),
                    child: SizedBox.fromSize(
                      size: size,
                      child: LookClockView(
                        clock: LookClock(face: face, fill: LookFill.cover),
                        size: size,
                        scale: 2,
                        dye: LookDye.of(color),
                        cover: (_) => ColoredBox(color: color),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(open, hasLength(1));
      final initial = images;
      for (var i = 1; i <= 12; i++) {
        palette.value = i;
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(images - initial, 0);
      now = now.add(const Duration(minutes: 1));
      palette.value = 13;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(images, greaterThan(initial));
      expect(open, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(open, isEmpty);
    });
  }
}
