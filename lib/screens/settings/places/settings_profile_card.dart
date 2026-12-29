import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/profile_overview_provider.dart'
    show ProfileTraitFact, profileTraitsProvider;
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart'
    show profileTraitLine;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart' show RowChevron;

/// The listener's photo and name, which open the profile: a phone has them
/// over the places of Settings, a page with more room in its corner.
class SettingsProfileCard extends ConsumerStatefulWidget {
  const SettingsProfileCard({
    super.key,
    required this.photo,
    required this.hidden,
    required this.onPressed,
    this.small = false,
  });

  /// The photo, out of which the profile grows.
  final GlobalKey photo;

  /// Whether the open profile has the photo.
  final bool hidden;

  final VoidCallback onPressed;

  /// The form for the corner of the page, [cornerWidth] at most.
  final bool small;

  static const double cornerWidth = 236;
  static const double _cornerHeight = 56;

  @override
  ConsumerState<SettingsProfileCard> createState() =>
      _SettingsProfileCardState();
}

/// The last known kind of listener, so Settings opens with it.
List<ProfileTraitFact> _lastTraits = const [];

class _SettingsProfileCardState extends ConsumerState<SettingsProfileCard> {
  /// The whole listening history is read only once the page stands still.
  bool _settled = false;
  late final _settling = Timer(
    const Duration(milliseconds: 1100),
    () => setState(() => _settled = true),
  );

  @override
  void initState() {
    super.initState();
    _settling;
  }

  @override
  void dispose() {
    _settling.cancel();
    super.dispose();
  }

  List<ProfileTraitFact> get _traits {
    if (!_settled) return _lastTraits;
    final traits = ref.watch(profileTraitsProvider).value;
    return _lastTraits = traits ?? _lastTraits;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = widget.small;
    final profile = ref.watch(userProfileProvider).value;
    final String known = profile?.name ?? ref.watch(userProfileNameProvider);
    final named = known.trim().isNotEmpty;
    final name = named ? known.trim() : l10n.profileSetUp;
    final line =
        profileTraitLine(context, _traits, count: small ? 1 : 2) ??
        (named ? l10n.profileTitle : l10n.profileEdit);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final size = small ? settingsPhotoSize : 60.0;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: small ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style:
              (small ? theme.textTheme.titleSmall : theme.textTheme.titleLarge)
                  ?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
        ),
        AnimatedSwitcher(
          duration: motion.duration,
          switchInCurve: motion.curve,
          layoutBuilder: (child, others) => Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [...others, ?child],
          ),
          child: Text(
            line,
            key: ValueKey(line),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                (small ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
                    ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
    final card = Tooltip(
      message: l10n.profileTitle,
      child: Semantics(
        button: true,
        label: '$name, $line',
        excludeSemantics: true,
        onTap: profile == null ? null : widget.onPressed,
        child: ExpressivePressable(
          color: settingsGroupColor(context),
          shape: const StadiumBorder(),
          tapBounce: false,
          onTap: profile == null ? null : widget.onPressed,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              small ? 6 : 12,
              small ? 6 : 12,
              small ? 18 : 20,
              small ? 6 : 12,
            ),
            child: Row(
              mainAxisSize: small ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Opacity(
                  key: widget.photo,
                  opacity: widget.hidden ? 0 : 1,
                  child: ProfileAvatar(
                    name: known,
                    photoPath: profile?.photoPath,
                    shape: profile?.shape,
                    size: size,
                  ),
                ),
                SizedBox(width: small ? 10 : 16),
                if (small)
                  Flexible(child: words)
                else ...[
                  Expanded(child: words),
                  const SizedBox(width: 8),
                  const RowChevron(size: 24),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return small
        ? ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SettingsProfileCard.cornerWidth,
              maxHeight: SettingsProfileCard._cornerHeight,
            ),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: card,
            ),
          )
        : card;
  }
}
