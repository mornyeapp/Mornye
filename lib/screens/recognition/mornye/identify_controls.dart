import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/mornye/identify_form.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_actions.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/motion/mornye_glyph_replace.dart';

enum IdentifyTone {
  /// What a found song is for: white on a dark page, the accent on a light.
  song,

  /// The one thing to do next.
  accent,
  quiet,
}

/// The one button with words.
class IdentifyCapsule extends StatelessWidget {
  const IdentifyCapsule({
    super.key,
    required this.form,
    required this.action,
    required this.tone,
    this.showsIcon = false,
  });

  final IdentifyForm form;
  final ExpressiveAction action;
  final IdentifyTone tone;
  final bool showsIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final (fill, ink) = switch (tone) {
      IdentifyTone.quiet => (
        MornyeTheme.controlFill(context),
        scheme.onSurface,
      ),
      IdentifyTone.song when dark => (
        scheme.onSurface.withValues(alpha: .95),
        Colors.black,
      ),
      _ => (scheme.primary, scheme.onPrimary),
    };
    final IdentifyForm(:capsule, :isSheet) = form;
    final style = form.action(context).copyWith(color: ink);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: capsule,
        minWidth: isSheet ? 160 : 0,
      ),
      child: MornyeGlassPress(
        radius: capsule / 2,
        enabled: action.onTap != null && !isDesktopPlatform,
        child: CupertinoButton(
          padding: EdgeInsets.symmetric(horizontal: isSheet ? 20 : capsule / 2),
          minimumSize: Size(0, capsule),
          borderRadius: BorderRadius.circular(capsule / 2),
          color: fill,
          disabledColor: fill,
          onPressed: action.onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showsIcon) ...[
                MornyeGlyphReplace(
                  child: AppIcon(
                    action.icon,
                    key: ValueKey(action.icon),
                    size: style.fontSize! + 1,
                    color: ink,
                  ),
                ),
                SizedBox(width: isDesktopPlatform ? 5 : 8),
              ],
              Flexible(
                child: Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round button beside the capsule, or of the sheet's head.
class IdentifyDisc extends StatelessWidget {
  const IdentifyDisc({
    super.key,
    required this.icon,
    required this.label,
    required this.size,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onPressed;

  /// How far a finger can miss a small one.
  static const reach = 44.0;

  @override
  Widget build(BuildContext context) {
    final disc = HeaderCircleButton(
      icon: icon,
      tooltip: label,
      tonal: true,
      buttonSize: size,
      iconSize: size * (size < 40 ? .5 : .42),
      iconColor: Theme.of(context).colorScheme.onSurface,
      onPressed: onPressed,
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: isDesktopPlatform || size >= reach
          ? disc
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: SizedBox.square(
                dimension: reach,
                child: Center(child: disc),
              ),
            ),
    );
  }
}

/// A button of words alone, as Clear.
class IdentifyLink extends StatelessWidget {
  const IdentifyLink({
    super.key,
    required this.label,
    required this.style,
    required this.onPressed,
  });

  final String label;
  final TextStyle style;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => CupertinoButton(
    padding: EdgeInsets.zero,
    alignment: AlignmentDirectional.centerEnd,
    minimumSize: isDesktopPlatform ? const Size(28, 24) : const Size.square(44),
    onPressed: onPressed,
    child: Text(
      label,
      style: style.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
