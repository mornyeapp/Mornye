import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/skip_autofocus.dart';

/// Motion-heavy expressive controls use their static Material counterpart when
/// the OS requests reduced motion. Mornye owns its own component system.
bool materialExpressiveEnabled(BuildContext context) =>
    !context.isMornye && !MediaQuery.disableAnimationsOf(context);

/// Supplies tokens to controls that still use material_3_expressive.
/// Local artwork colors, dynamic colors, fonts and AMOLED surfaces stay intact.
class MaterialExpressiveScope extends StatelessWidget {
  const MaterialExpressiveScope({
    super.key,
    required this.child,
    this.skipAutofocus = false,
  });

  final Widget child;

  /// Keeps [child] from taking keyboard focus as it mounts. `M3EButtonGroup`
  /// autofocuses its first segment, which would take Space from playback on
  /// desktop.
  final bool skipAutofocus;
  static final _expressiveThemes = Expando<M3EThemeData>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expressive = _expressiveThemes[theme] ??=
        M3EThemeData.fromMaterial(theme).copyWith(
          fontFamily: theme.textTheme.bodyMedium?.fontFamily,
          navigationBarTheme: const M3ENavigationBarTheme(heightMedium: 72),
        );
    // Both libraries use the same ThemeData. Installing just the tokens keeps
    // the existing Material theme, including its custom fonts and extensions.
    final content = M3EInheritedTheme(
      data: expressive,
      child: skipAutofocus ? SkipAutofocus(child: child) : child,
    );
    if (Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) !=
        null) {
      return content;
    }
    // Also support isolated sheets/previews hosted by a Flutter MaterialApp.
    return Localizations.override(
      context: context,
      delegates: const [GlobalMaterialLocalizations.delegate],
      child: Directionality(
        textDirection: Directionality.of(context),
        child: content,
      ),
    );
  }
}
