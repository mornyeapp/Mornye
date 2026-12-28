import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';

/// Round buttons side by side, whose last disc ends where the page does.
class RoundButtons extends StatelessWidget {
  const RoundButtons({super.key, required this.children, this.drop = 0});

  final List<Widget> children;

  /// How far they hang under their row, where the room is.
  final double drop;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: Offset(
      Directionality.of(context) == TextDirection.rtl
          ? -RoundButton.beside
          : RoundButton.beside,
      drop,
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: children),
  );
}

/// A small round button in the page. A finger gets 40 by 44 around the disc,
/// so two of them stand 8 apart.
class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.size,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback? onPressed;

  /// The empty room on either side of the disc.
  static const double beside = 4;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final fade = MornyeMotion.effects;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        excludeSemantics: true,
        onTap: onPressed,
        child: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          pressedOpacity: isDesktopPlatform ? .5 : 1,
          onPressed: onPressed,
          child: SizedBox(
            width: size + beside * 2,
            height: isDesktopPlatform ? size + 4 : 44,
            child: Center(
              child: MornyeGlassPress(
                radius: size / 2,
                enabled: enabled && !isDesktopPlatform,
                child: AnimatedOpacity(
                  duration: fade.duration,
                  curve: fade.curve,
                  opacity: enabled ? 1 : .35,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: controlFill(context),
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(
                      dimension: size,
                      child: AppIcon.adaptive(
                        icon,
                        size: size * .5,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
