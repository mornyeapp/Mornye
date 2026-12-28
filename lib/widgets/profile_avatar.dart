import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/mornye_bar_anchor.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// The size of the photo at the top of Settings, out of which the profile
/// opens.
const double settingsPhotoSize = 44;

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    this.name = '',
    this.photoPath,
    this.photo,
    this.shape,
    this.size = 40,
  });

  final String name;
  final String? photoPath;
  final Uint8List? photo;

  /// The [UserProfile.shape] of the photo. Only the refreshed Material look
  /// cuts it out; elsewhere, and without one, the picture is a circle.
  final String? shape;
  final double size;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // ListTile can constrain height more than width. Keep the clipped
        // image square even when the surrounding slot is rectangular.
        final diameter = constraints.biggest.shortestSide.clamp(0.0, size);
        final outline = profileShape(context, shape);
        final picture = ProfilePicture(
          name: name,
          photoPath: photoPath,
          photo: photo,
          size: diameter,
        );
        return Align(
          widthFactor: 1,
          heightFactor: 1,
          child: outline == null
              ? ClipOval(child: picture)
              : ClipPath(clipper: SoftShapeClipper(outline), child: picture),
        );
      },
    );
  }
}

/// The listener's photo as a square, or their initial until there is one.
class ProfilePicture extends StatelessWidget {
  const ProfilePicture({
    super.key,
    this.name = '',
    this.photoPath,
    this.photo,
    this.shownAt,
    required this.size,
  });

  final String name;
  final String? photoPath;
  final Uint8List? photo;

  /// The size the page below shows the photo at, which stands in at once.
  final double? shownAt;
  final double size;

  @override
  Widget build(BuildContext context) {
    final photo = this.photo;
    final photoPath = this.photoPath;
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.primaryContainer,
      child: Center(
        child: name.trim().isEmpty
            ? Icon(
                context.adaptiveIcon(Icons.person),
                size: size * 0.55,
                color: scheme.onPrimaryContainer,
              )
            : Text(
                name.trim().characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w600,
                  color: scheme.onPrimaryContainer,
                ),
              ),
      ),
    );
    int decodeWidth(double size) =>
        (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    // A verified file may still need a frame to decode. Keep the same
    // initial in place until the photo can be painted, then fade it in.
    ImageFrameBuilder showPhoto(Widget waiting) =>
        (context, child, frame, sync) => sync
        ? child
        : TweenAnimationBuilder<double>(
            tween: Tween(end: frame == null ? 0 : 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: child,
            builder: (context, shown, child) => Stack(
              fit: StackFit.expand,
              children: [
                if (shown < 1) waiting,
                Opacity(opacity: shown, child: child),
              ],
            ),
          );
    final shownAt = this.shownAt;
    final waiting = photoPath == null || shownAt == null
        ? fallback
        : _file(photoPath, decodeWidth(shownAt), showPhoto(fallback), fallback);

    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: photo != null
            ? Image.memory(
                photo,
                fit: BoxFit.cover,
                cacheWidth: decodeWidth(size),
                frameBuilder: showPhoto(fallback),
                errorBuilder: (_, _, _) => fallback,
              )
            : photoPath != null
            ? _file(photoPath, decodeWidth(size), showPhoto(waiting), fallback)
            : fallback,
      ),
    );
  }

  /// Keeps the photo while it is decoded again for another size.
  Widget _file(
    String path,
    int width,
    ImageFrameBuilder frameBuilder,
    Widget fallback,
  ) => Image.file(
    File(path),
    fit: BoxFit.cover,
    gaplessPlayback: true,
    cacheWidth: width,
    frameBuilder: frameBuilder,
    errorBuilder: (_, _, _) => fallback,
  );
}

/// The shape named [shape] for the photo, or null for a circle: while none
/// was chosen, for one this version does not know, and outside the refreshed
/// Material look.
SoftShape? profileShape(BuildContext context, String? shape) =>
    shape != null && materialRefreshedLayout(context)
    ? SoftShape.values.asNameMap()[shape]
    : null;

class HomeProfileButton extends ConsumerWidget {
  const HomeProfileButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider).value;
    // Stays put while its tab's page slides, as the glass buttons do.
    final button = MornyeBarAnchor(
      child: IconButton(
        tooltip: context.l10n.settingsTitle,
        iconSize: 44,
        padding: const EdgeInsets.all(6),
        constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
        visualDensity: VisualDensity.standard,
        onPressed: () => ShellNavigationService.requestTab(ShellTab.settings),
        icon: ProfileAvatar(
          name: profile?.name ?? ref.watch(userProfileNameProvider),
          photoPath: profile?.photoPath,
          shape: ref.watch(userProfileShapeProvider),
          size: 44,
        ),
      ),
    );
    final tablet = MornyeTabletScope.maybeOf(context);
    if (tablet == null) return button;
    // A tablet's sidebar has the listener's own row.
    final away = tablet.besideSidebar;
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.effectsFast,
    );
    return ExcludeFocus(
      excluding: away,
      child: ExcludeSemantics(
        excluding: away,
        child: IgnorePointer(
          ignoring: away,
          child: AnimatedOpacity(
            opacity: away ? 0 : 1,
            duration: motion.duration,
            curve: motion.curve,
            child: ClipRect(
              clipBehavior: away ? Clip.hardEdge : Clip.none,
              child: AnimatedAlign(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: away ? 0 : 1,
                heightFactor: 1,
                duration: motion.duration,
                curve: motion.curve,
                child: button,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
