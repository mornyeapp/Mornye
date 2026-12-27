import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_plan.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/repainting_scale_transition.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// Editing where the profile stands: the shapes the photo can have take the
/// place of the ring, and the name is written where it is read.
class ProfileEditStage extends StatelessWidget {
  const ProfileEditStage({
    super.key,
    required this.plan,
    required this.motion,
    required this.shape,
    required this.lift,
    required this.name,
    required this.nameFocus,
    required this.busy,
    required this.hasPhoto,
    required this.onShape,
    required this.onPickPhoto,
    required this.onRemovePhoto,
    required this.onDone,
  });

  final ProfilePlan plan;
  final ProfileMotion motion;
  final SoftShape shape;

  /// How far the keyboard moves all of this up.
  final double lift;
  final TextEditingController name;
  final FocusNode nameFocus;
  final bool busy;
  final bool hasPhoto;
  final ValueChanged<SoftShape> onShape;
  final VoidCallback onPickPhoto;
  final VoidCallback onRemovePhoto;
  final VoidCallback onDone;

  static const double _touch = 52;

  static double _nameTopOf(ProfilePlan plan) =>
      plan.nameTop + (plan.nameHeight - 58) / 2;

  /// Where the buttons under the name end.
  static double bottomOf(ProfilePlan plan) => _nameTopOf(plan) + 74 + 48;

  @override
  Widget build(BuildContext context) {
    final width = math.min(320.0, plan.width);
    final top = _nameTopOf(plan);
    return ValueListenableBuilder(
      valueListenable: motion.edited.controls,
      builder: (context, controls, child) {
        if (!controls.shown) return const SizedBox.shrink();
        // Focus may enter during the rise but cannot return after Cancel.
        final leaving = motion.editing.target == 0;
        return ExcludeFocus(
          excluding: leaving,
          child: ExcludeSemantics(
            excluding: leaving,
            child: IgnorePointer(
              ignoring: leaving || !controls.enabled,
              child: child,
            ),
          ),
        );
      },
      child: Stack(
        children: [
          for (final (i, choice) in profilePhotoShapes.indexed)
            _shapeButton(context, i, choice),
          Positioned(
            left: plan.middle.dx - width / 2,
            width: width,
            top: top,
            height: 58,
            child: _rise(14, _nameField(context)),
          ),
          // The actual number of rows sets the editor's height when short.
          Padding(
            padding: EdgeInsets.fromLTRB(
              plan.middle.dx - plan.width / 2,
              top + 74,
              plan.size.width - plan.middle.dx - plan.width / 2,
              12,
            ),
            child: SizedBox(
              width: plan.width,
              child: _rise(20, _photoButtons(context)),
            ),
          ),
        ],
      ),
    );
  }

  /// Comes up by [way] once the words of the profile are gone.
  Widget _rise(double way, Widget child) => FadeTransition(
    opacity: Animation.fromValueListenable(
      motion.edited,
      transformer: (edited) => segment(edited, .375, 1),
    ),
    child: RepaintingTranslation(
      distance: Animation.fromValueListenable(
        motion.edited,
        transformer: (edited) => (1 - edited) * way,
      ),
      child: child,
    ),
  );

  Widget _shapeButton(BuildContext context, int index, SoftShape choice) {
    final scheme = Theme.of(context).colorScheme;
    final angle = index / profilePhotoShapes.length * math.pi * 2;
    final away = plan.ring.inner * 1.06 + plan.ring.reach * .52;
    final at =
        plan.middle + Offset(math.sin(angle) * away, -math.cos(angle) * away);
    final chosen = choice == shape;
    final settle = ProfileMotion.shift(context);
    // Over a keyboard the page has little height: no shape may peek out from
    // under the header's buttons.
    final covered =
        lift > 0 && at.dy - lift - _touch / 2 < plan.bar + kToolbarHeight / 2;
    final shrink = ProfileMotion.fade(context);
    final button = TransitionTapGuard(
      ignoring: covered,
      child: RepaintingScaleTransition(
        scale: motion.shapeScale(index),
        child: AnimatedScale(
          scale: covered ? 0 : 1,
          duration: shrink.duration,
          curve: shrink.curve,
          child: Semantics(
            button: true,
            selected: chosen,
            label: '${context.l10n.lyricsShareShape} ${index + 1}',
            child: InkResponse(
              radius: _touch / 2,
              containedInkWell: false,
              onTap: busy
                  ? null
                  : () {
                      if (chosen) return;
                      HapticFeedback.selectionClick();
                      onShape(choice);
                    },
              child: TweenAnimationBuilder(
                tween: Tween(end: chosen ? 1.0 : 0.0),
                duration: settle.duration,
                curve: settle.curve,
                builder: (context, along, _) => CustomPaint(
                  painter: _ShapePainter(
                    shape: choice,
                    radius:
                        math.max(21, plan.ring.inner * .195) *
                        (1 + .14 * along) /
                        1.14,
                    color: Color.lerp(
                      Color.alphaBlend(
                        scheme.onSurface.withValues(alpha: .06),
                        scheme.surfaceContainerHigh,
                      ),
                      scheme.primary,
                      along.clamp(0, 1),
                    )!,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(
      left: at.dx - _touch / 2,
      top: at.dy - _touch / 2,
      width: _touch,
      height: _touch,
      child: ExcludeFocus(excluding: covered, child: button),
    );
  }

  Widget _nameField(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    OutlineInputBorder border(double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide(color: scheme.primary, width: width),
    );
    return TextField(
      controller: name,
      focusNode: nameFocus,
      enabled: !busy,
      maxLength: 50,
      textAlign: TextAlign.center,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => busy ? null : onDone(),
      style: theme.textTheme.headlineSmall!.copyWith(
        fontSize: 23,
        height: 1.2,
        fontWeight: FontWeight.w700,
      ),
      decoration: InputDecoration(
        hintText: l10n.profileNameHint,
        counterText: '',
        filled: true,
        fillColor: Color.alphaBlend(
          scheme.onSurface.withValues(alpha: .08),
          scheme.surface,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        enabledBorder: border(2),
        disabledBorder: border(1),
        focusedBorder: border(2),
      ),
    );
  }

  Widget _photoButtons(BuildContext context) {
    final l10n = context.l10n;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        AppActionButton(
          tonal: true,
          onPressed: busy ? null : onPickPhoto,
          icon: const AppIcon(Icons.photo_library_outlined),
          label: Text(l10n.profileChangePhoto),
        ),
        if (hasPhoto)
          ExpressiveButton(
            text: true,
            onPressed: busy ? null : onRemovePhoto,
            child: Text(l10n.profileRemovePhoto),
          ),
      ],
    );
  }
}

class _ShapePainter extends CustomPainter {
  const _ShapePainter({
    required this.shape,
    required this.radius,
    required this.color,
  });

  final SoftShape shape;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(shape.path, size.width / 2, size.height / 2, radius),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_ShapePainter oldDelegate) =>
      oldDelegate.shape != shape ||
      oldDelegate.radius != radius ||
      oldDelegate.color != color;
}
