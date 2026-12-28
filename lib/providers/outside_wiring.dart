import 'package:flutter/foundation.dart' show Brightness;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';

WidgetDress widgetDressOf(OutsideLook look, ThemeSettings theme) => (
  style: look.widgets.within(theme.style),
  accent: MornyeTheme.accentColor(
    theme.mornyeAccent,
    Brightness.dark,
  ).toARGB32(),
);

/// How the app looks outside its window, with the widgets' style settled.
final outsideWiringProvider = Provider<({OutsideLook look, WidgetDress dress})>(
  (ref) {
    final look = ref.watch(settingsProvider.select((s) => s.outsideLook));
    return (
      look: look,
      dress: ref.watch(
        themeProvider.select((theme) => widgetDressOf(look, theme)),
      ),
    );
  },
);
