import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_labels.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart'
    show profileDuration;

/// Six shapes that fill up toward the next round number. A tap turns one
/// over and says how much is left.
class ProfileGoals extends StatelessWidget {
  const ProfileGoals({
    super.key,
    required this.motion,
    required this.facts,
    required this.columns,
    required this.largest,
  });

  final ProfileMotion motion;
  final List<ProfileGoalFact> facts;
  final int columns;

  /// The largest radius of a shape.
  final double largest;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth / columns;
      final radius = math.min(largest, width / 2 - 7);
      return Column(
        children: [
          for (var row = 0; row < facts.length; row += columns) ...[
            if (row > 0) const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = row; i < row + columns; i++)
                  Expanded(
                    child: _Goal(
                      motion: motion,
                      fact: facts[i],
                      index: i,
                      radius: radius,
                    ),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

class _Goal extends StatelessWidget {
  const _Goal({
    required this.motion,
    required this.fact,
    required this.index,
    required this.radius,
  });

  final ProfileMotion motion;
  final ProfileGoalFact fact;
  final int index;
  final double radius;

  String _amount(BuildContext context, num value) =>
      fact.goal == ProfileGoal.listening
      ? profileDuration(context, (value * Duration.millisecondsPerHour).round())
      : NumberFormat.decimalPattern(
          Localizations.localeOf(context).toLanguageTag(),
        ).format(value);

  static String _name(AppLocalizations l10n, ProfileGoal goal) =>
      switch (goal) {
        ProfileGoal.listening => l10n.profileStatListening,
        ProfileGoal.songs => l10n.profileStatSongs,
        ProfileGoal.artists => l10n.profileStatArtists,
        ProfileGoal.days => l10n.profileStatActiveDays,
        ProfileGoal.streak => l10n.profileStatStreak,
        ProfileGoal.longestStreak => l10n.listeningRewindStreak,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = _name(l10n, fact.goal);
    final value = _amount(context, fact.value);
    final goal = _amount(context, fact.next);
    final left = _amount(context, fact.next - fact.value);
    final turns = motion.goals[index];
    void turn() {
      if (!motion.browsing) return;
      HapticFeedback.selectionClick();
      turns.turn();
      motion.wake();
    }

    return Semantics(
      button: true,
      label: '$name, $value',
      hint: l10n.profileGoalLeft(left, goal),
      excludeSemantics: true,
      onTap: turn,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: turn,
          child: Column(
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(radius * 2),
                  painter: _GoalPainter(
                    motion: motion,
                    index: index,
                    scheme: scheme,
                    // A shape holds its words at any text size.
                    style: theme.textTheme.titleLarge!.copyWith(
                      height: 1.1,
                      letterSpacing: -.4,
                      fontWeight: FontWeight.w700,
                    ),
                    direction: Directionality.of(context),
                    // Nothing yet: the shape says where it is going.
                    front: fact.value == 0 ? goal : value,
                    waits: fact.value == 0,
                    left: left,
                    goal: l10n.profileGoalTo(goal),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge!.copyWith(
                    fontSize: 13.5,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoalPainter extends ProfileLabelPainter {
  _GoalPainter({
    required this.motion,
    required this.index,
    required this.scheme,
    required this.style,
    required this.direction,
    required this.front,
    required this.waits,
    required this.left,
    required this.goal,
  }) : super(repaint: motion.framesFor(ProfilePart.goals));

  final ProfileMotion motion;
  final int index;
  final ColorScheme scheme;
  final TextStyle style;
  final TextDirection direction;
  final String front;
  final bool waits;
  final String left;
  final String goal;

  static const _shapes = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.cookie7,
    SoftShape.puff,
    SoftShape.hexagon,
  ];

  late final Color _water = [
    scheme.primaryContainer,
    scheme.tertiaryContainer,
    scheme.secondaryContainer,
    scheme.tertiaryContainer,
    scheme.primaryContainer,
    scheme.secondaryContainer,
  ][index];

  late final Color _empty = Color.alphaBlend(
    scheme.onSurface.withValues(
      alpha: scheme.brightness == Brightness.dark ? .12 : .08,
    ),
    scheme.surface,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final since = motion.since(ProfilePart.goals);
    final up = since >= 1.4
        ? 1.0
        : springAt(since - index * .05, stiffness: 230);
    if (up <= .01) return;
    final goalMotion = motion.goals[index];
    final turned = math.cos(math.pi * goalMotion.flip.value);
    final radius = size.width / 2 * (.6 + .4 * up);
    final time = motion.time;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(math.max(.03, turned.abs()), 1);
    final outline = placePath(
      _shapes[index].path,
      0,
      0,
      radius,
      math.sin(time * .3 + index) * .08,
    );
    canvas.drawPath(outline, Paint()..color = _empty);
    final level = goalMotion.level.value;
    if (level > .005) {
      final top = radius - 2 * radius * level;
      final water = Path()..moveTo(-radius, radius + 2);
      for (var x = -radius; x <= radius; x += 4) {
        water.lineTo(x, top + math.sin(x / 17 + time * 1.5 + index * 2) * 2.6);
      }
      water
        ..lineTo(radius + 4, top)
        ..lineTo(radius + 4, radius + 2)
        ..close();
      canvas
        ..save()
        ..clipPath(outline)
        ..drawPath(water, Paint()..color = _water)
        ..restore();
    }
    if (turned >= 0) {
      _line(
        canvas,
        front,
        radius * (front.length > 5 ? .4 : .45),
        waits ? scheme.onSurfaceVariant : scheme.onSurface,
        0,
        radius,
      );
    } else {
      _line(canvas, left, radius * .4, scheme.onSurface, -.18, radius);
      _line(canvas, goal, radius * .245, scheme.onSurfaceVariant, .22, radius);
    }
    canvas.restore();
  }

  /// [text] with its middle [down] of a radius under the shape's.
  void _line(
    Canvas canvas,
    String text,
    double size,
    Color color,
    double down,
    double radius,
  ) {
    TextPainter fit(double size) => TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontSize: size, color: color),
      ),
      textDirection: direction,
      maxLines: 1,
    )..layout();
    final line = lineAt(down, size, () {
      final natural = fit(size);
      final widest = radius * 1.5;
      if (natural.width <= widest) return natural;
      final smaller = size * widest / natural.width;
      natural.dispose();
      return fit(smaller);
    });
    line.paint(
      canvas,
      Offset(-line.width / 2, radius * down - line.height / 2),
    );
  }

  @override
  bool shouldRepaint(_GoalPainter oldDelegate) =>
      oldDelegate.scheme != scheme ||
      oldDelegate.style != style ||
      oldDelegate.direction != direction ||
      oldDelegate.front != front ||
      oldDelegate.waits != waits ||
      oldDelegate.left != left ||
      oldDelegate.goal != goal;
}
