import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/repo/shelf/shelf_icons.dart';
import 'package:mornye/screens/repo/shelf/shelf_motion.dart';
import 'package:mornye/screens/repo/shelf/shelf_picture.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The icon of the extension called [id], or the letter that stands in for
/// it, as the living picture draws it.
class ShelfIconBox extends ConsumerWidget {
  const ShelfIconBox(this.id, {super.key, required this.size});

  final String id;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final icons = ref.watch(shelfIconsProvider);
    final theme = Theme.of(context);
    icons.type.dress(
      PictureLook(
        scheme: theme.colorScheme,
        fontFamily: theme.textTheme.bodyMedium?.fontFamily,
        computer: false,
        tablet: false,
        still: true,
        textDirection: TextDirection.ltr,
      ),
    );
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _IconPainter(
          icons,
          id.toLowerCase(),
          theme.colorScheme.surfaceContainerHighest,
        ),
      ),
    );
  }
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.icons, this.id, this.blank) : super(repaint: icons);

  final ShelfIcons icons;
  final String id;
  final Color blank;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: size.width,
      height: size.height,
    );
    final shape = RRect.fromRectAndRadius(
      box,
      Radius.circular(size.height * .27),
    );
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2);
    final icon = icons[id];
    if (icon == null || icon.pending) {
      canvas.drawRRect(shape, Paint()..color = blank);
    } else {
      paintShelfIcon(canvas, icon, shape, icons.type);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.icons != icons || old.id != id || old.blank != blank;
}

/// A line that rolls up to its next words.
class ShelfLine extends StatelessWidget {
  const ShelfLine(this.text, {super.key, this.style, this.maxLines = 1});

  final String text;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 240), Curves.easeOutCubic),
    );
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.curve.flipped,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: Offset(0, child.key == ValueKey(text) ? .5 : -.5),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      layoutBuilder: (current, before) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final child in before)
            PositionedDirectional(start: 0, end: 0, child: child),
          ?current,
        ],
      ),
      child: Text(
        text,
        key: ValueKey(text),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

/// A button of the Extensions pages. With [fill] it fills with its own
/// colour as extensions arrive.
class ShelfButton extends ConsumerWidget {
  const ShelfButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height,
    this.color,
    this.ink,
    this.fill,
    this.large = false,
  });

  final String label;
  final VoidCallback? onPressed;

  /// How tall it is at the usual size of text.
  final double? height;
  final Color? color;
  final Color? ink;

  /// How much of what it asked for is here, while that is on its way.
  final double Function(ShelfPicture picture)? fill;

  /// Whether it is the one action of a page.
  final bool large;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final mouse = isDesktopPlatform;
    final height = this.height ?? (large ? (mouse ? 50.0 : 58.0) : 40.0);
    final fill = this.fill;
    // Nothing to press and nothing on its way: it stands back.
    final idle = onPressed == null && fill == null;
    final color = idle
        ? scheme.onSurface.withValues(alpha: .1)
        : this.color ?? scheme.primary;
    final ink = idle
        ? scheme.onSurface.withValues(alpha: .5)
        : this.ink ?? scheme.onPrimary;
    final tall = MediaQuery.textScalerOf(context).scale(large ? 17 : 14.5);
    final child = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: large ? 24 : 17,
          vertical: tall > height * .6 ? 8 : 0,
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: ShelfLine(
            label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              fontSize: large ? 17 : 14.5,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
        ),
      ),
    );
    final button = ExpressivePressable(
      color: fill == null
          ? color
          : Color.alphaBlend(color.withValues(alpha: .62), scheme.surface),
      shape: const StadiumBorder(),
      pressedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(large ? 18 : 12),
      ),
      onTap: onPressed,
      child: fill == null
          ? child
          : CustomPaint(
              painter: _FillPainter(
                ref.watch(shelfMotionProvider),
                fill,
                color,
              ),
              child: child,
            ),
    );
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: large || mouse
          ? button
          // Small to look at, still as large to a finger as any button.
          : _TapRoom(least: 48, child: button),
    );
  }
}

/// Keeps a button from crowding out the words before it in large text.
class ShelfSnug extends StatelessWidget {
  const ShelfSnug({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * .38,
    ),
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  );
}

/// Keeps [least] free above and below a button that is smaller.
class _TapRoom extends StatelessWidget {
  const _TapRoom({required this.least, required this.child});

  final double least;
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: least),
    child: Center(widthFactor: 1, heightFactor: 1, child: child),
  );
}

class _FillPainter extends CustomPainter {
  _FillPainter(this.motion, this.fill, this.color) : super(repaint: motion);

  final ShelfMotion motion;
  final double Function(ShelfPicture picture) fill;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(0, 0, size.width * fill(motion.picture), size.height),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_FillPainter old) =>
      old.motion != motion || old.fill != fill || old.color != color;
}

/// How tall the strip under the cards is.
double shelfCaptionHeight(BuildContext context) => math.max(
  materialPhoneLayout(context) ? 54 : 66,
  MediaQuery.textScalerOf(context).scale(16) * 2.6 + 12,
);

/// A line at the foot of the picture, in the colour the picture has now.
class ShelfCaption extends StatelessWidget {
  const ShelfCaption({
    super.key,
    required this.line,
    this.turn = 0,
    this.trailing,
  });

  final String line;

  /// How far the picture has turned the hue of the theme.
  final double turn;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 450), Curves.easeInOut),
    );
    final ink = ShelfTones.of(
      theme.colorScheme,
      settingsGroupColor(context),
      turn,
    ).ink;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 24, end: 16),
      child: Row(
        children: [
          Expanded(
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: ink),
              duration: motion.duration,
              curve: motion.curve,
              builder: (context, ink, _) => ShelfLine(
                line,
                maxLines: 2,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: materialPhoneLayout(context) ? 16 : 17,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.1,
                  color: ink,
                ),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: motion.duration,
            child: switch (trailing) {
              null => const SizedBox.shrink(),
              final trailing => Padding(
                // Without a key the switcher drops what leaves at once.
                key: trailing.key ?? const ValueKey('trailing'),
                padding: const EdgeInsetsDirectional.only(start: 12),
                child: ShelfSnug(child: trailing),
              ),
            },
          ),
        ],
      ),
    );
  }
}

/// A heading of the Extensions pages.
class ShelfHeading extends StatelessWidget {
  const ShelfHeading(this.text, {super.key});

  /// The room a heading takes at the usual size of text.
  static double heightOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(19) * 1.3 + 15;

  final String text;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: heightOf(context),
    child: Align(
      alignment: const AlignmentDirectional(-1, .1),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 4),
        child: Semantics(
          header: true,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -.2,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Rows of an extension's page that belong together, drawn as one.
class ShelfGroup extends StatelessWidget {
  const ShelfGroup({super.key, required this.children, this.selected});

  static const double gap = 3;
  static const Radius outer = Radius.circular(24);
  static const Radius inner = Radius.circular(7);

  final List<Widget> children;

  /// The row that stands out.
  final int? selected;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: [
      for (final (index, child) in children.indexed)
        ShelfGroupRow(
          first: index == 0,
          last: index == children.length - 1,
          selected: index == selected,
          child: child,
        ),
    ],
  );
}

/// The ground of one row in a [ShelfGroup].
class ShelfGroupRow extends StatelessWidget {
  const ShelfGroupRow({
    super.key,
    required this.first,
    required this.last,
    this.selected = false,
    required this.child,
  });

  final bool first;
  final bool last;
  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 240), Curves.easeOutCubic),
    );
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: selected ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, on, child) => Material(
        animationDuration: Duration.zero,
        color: Color.lerp(
          settingsGroupColor(context),
          scheme.secondaryContainer,
          on,
        ),
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.lerp(
          BorderRadius.vertical(
            top: first ? ShelfGroup.outer : ShelfGroup.inner,
            bottom: last ? ShelfGroup.outer : ShelfGroup.inner,
          ),
          const BorderRadius.all(ShelfGroup.outer),
          on,
        ),
        child: child,
      ),
      child: child,
    );
  }
}
