import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/profile/profile_edit_stage.dart';
import 'package:mornye/screens/settings/profile/profile_figures.dart';
import 'package:mornye/screens/settings/profile/profile_head.dart';
import 'package:mornye/screens/settings/profile/profile_motion.dart';
import 'package:mornye/screens/settings/profile/profile_parts.dart';
import 'package:mornye/screens/settings/profile/profile_photo.dart';
import 'package:mornye/screens/settings/profile/profile_plan.dart';
import 'package:mornye/screens/settings/profile/profile_route.dart';
import 'package:mornye/screens/settings/profile/profile_stage.dart';
import 'package:mornye/screens/settings/profile/profile_words.dart';
import 'package:mornye/screens/settings/profile_share_screen.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';
import 'package:mornye/widgets/profile_avatar.dart';

/// The listener's profile in the refreshed Material look: their photo in one
/// ring that says who they are, and little else around it. It is edited
/// where it stands.
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, required this.profile, this.route});

  /// Shown until the stored profile has loaded.
  final UserProfile profile;

  /// The route that opens it, whose photo comes from the page below.
  final ProfileRoute? route;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage>
    with SingleTickerProviderStateMixin {
  late final _motion = ProfileMotion(
    this,
    shape: _shapeOf(widget.profile.shape),
  );
  // A turned tablet scrolls another view, from its own start.
  late final _scroll = ScrollController(
    onAttach: (_) =>
        WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll()),
  );
  final _scrolled = ValueNotifier<double>(0);
  final _name = TextEditingController();
  final _nameFocus = FocusNode();

  bool _editing = false;
  bool _busy = false;
  Uint8List? _photo;
  bool _removePhoto = false;
  SoftShape _shape = SoftShape.circle;

  Animation<double> get _opening =>
      widget.route?.opening ?? kAlwaysCompleteAnimation;

  static SoftShape _shapeOf(String? name) =>
      SoftShape.values.asNameMap()[name] ?? SoftShape.circle;

  /// The profile as it is stored.
  UserProfile get _stored =>
      ref.read(userProfileProvider).value ?? widget.profile;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _opening
      ..addListener(_followOpening)
      ..addStatusListener(_onOpeningStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _followOpening();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _opening
      ..removeListener(_followOpening)
      ..removeStatusListener(_onOpeningStatus);
    _scroll.dispose();
    _scrolled.dispose();
    _name.dispose();
    _nameFocus.dispose();
    _motion.dispose();
    super.dispose();
  }

  /// The ring comes out once the photo is well on its way.
  void _followOpening() {
    if (_opening.value < .34 ||
        _opening.status == AnimationStatus.reverse ||
        _editing ||
        _motion.ring.open.target == 1) {
      return;
    }
    _motion.ring.openTo(1, stiffness: 60);
    _motion.wake();
  }

  void _onOpeningStatus(AnimationStatus status) {
    if (status != AnimationStatus.reverse) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _motion.ring.openTo(0, stiffness: 150);
    _motion.wake();
  }

  void _onScroll() {
    if (!mounted || _scroll.positions.length != 1) return;
    _scrolled.value = _scroll.offset;
  }

  bool get _changed =>
      _name.text.trim() != _stored.name.trim() ||
      _photo != null ||
      _removePhoto && _stored.photoPath != null ||
      _shape != _shapeOf(_stored.shape);

  void _edit({bool name = false}) {
    if (_editing) return;
    final stored = _stored;
    _name.text = stored.name;
    setState(() {
      _editing = true;
      _photo = null;
      _removePhoto = false;
      _shape = _shapeOf(stored.shape);
    });
    if (_scroll.positions.length == 1 && _scroll.offset != 0) {
      final motion = AppMotion.spatial(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      motion.duration == Duration.zero
          ? _scroll.jumpTo(0)
          : unawaited(
              _scroll.animateTo(
                0,
                duration: motion.duration,
                curve: motion.curve,
              ),
            );
    }
    _motion
      ..shapesOut = 0
      ..editing.target = 1
      ..ring.openTo(0, stiffness: 190)
      ..look((ring) => ring.select(-1));
    // A finger that came for the shapes needs no keyboard over the page.
    if (name || isDesktopPlatform) _nameFocus.requestFocus();
  }

  void _leaveEditing() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editing = false;
      _photo = null;
      _removePhoto = false;
    });
    _motion
      ..shape.to(_shapeOf(_stored.shape))
      ..editing.target = 0
      ..ring.openTo(1, stiffness: 90)
      ..wake();
  }

  Future<void> _backWhileEditing() async {
    if (_busy) return;
    if (_changed && !await showDiscardChangesDialog(context)) return;
    if (mounted && _editing) _leaveEditing();
  }

  Future<void> _pickPhoto() async {
    setState(() => _busy = true);
    try {
      final photo = await pickProfilePhoto();
      if (photo == null || !mounted) return;
      setState(() {
        _photo = photo;
        _removePhoto = false;
      });
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, content: Text(context.l10n.profilePhotoError));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    if (!_changed) return _leaveEditing();
    setState(() => _busy = true);
    try {
      await ref
          .read(userProfileProvider.notifier)
          .save(
            name: _name.text,
            photo: _photo,
            removePhoto: _removePhoto,
            // Nobody chose a shape by looking at them.
            shape: _shape == _shapeOf(_stored.shape) ? null : _shape.name,
          );
      if (mounted) _leaveEditing();
    } catch (_) {
      if (!mounted) return;
      showAppSnackBar(context, content: Text(context.l10n.profileSaveError));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ref.listen(userProfileProvider.select((state) => state.value?.shape), (
      _,
      shape,
    ) {
      if (_editing) return;
      _motion
        ..shape.to(_shapeOf(shape))
        ..wake();
    });
    final profile = ref.watch(userProfileProvider).value ?? widget.profile;
    // The listening record belongs to the built-in player.
    final player = ref.watch(playerUiEnabledProvider);
    final records =
        player &&
        ref.watch(settingsProvider.select((s) => s.listeningStatisticsEnabled));
    final reads = records ? ref.watch(profileOverviewProvider) : null;
    final data = reads?.value;
    final heard = data != null && !data.allTime.isEmpty;
    final rhythm = heard ? ref.watch(profileRhythmProvider) : null;
    // The hours come first in the ring, so it waits for them.
    final told = heard && !(rhythm!.isLoading && !rhythm.hasValue);
    final figures = told
        ? ProfileFigures.of(data, rhythm.value)
        : ProfileFigures.empty;
    _show(figures, ProfileGoalFact.of(heard ? data : null));
    final words = told
        ? ProfileWords(
            context,
            overview: data,
            rhythm: rhythm.value,
            figures: figures,
            now: DateTime.now(),
          )
        : null;
    final l10n = context.l10n;
    final ProfileLine? line;
    if (!player) {
      line = null;
    } else if (!records) {
      line = ProfileLine(
        Icons.insights_outlined,
        l10n.listeningStatsRecordingOffTitle,
        l10n.listeningStatsTurnOnHint,
      );
    } else if (data == null) {
      line = reads!.hasError
          ? ProfileLine(Icons.error_outline, l10n.listeningStatsLoadError, '')
          : null;
    } else {
      line = heard
          ? null
          : ProfileLine(
              Icons.favorite_outline,
              l10n.profileNewTitle,
              l10n.profileNewNote,
            );
    }
    // Whether the ring has faces, which keep their room while they are read.
    final tells = heard || player && (!records || line == null);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_backWhileEditing());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusIconsOver(scheme.surface),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final padding = MediaQuery.paddingOf(context);
              final textScale = MediaQuery.textScalerOf(
                context,
              ).scale(1).clamp(.8, 1.3);
              ProfilePlan planned(int noteLines) => ProfilePlan(
                constraints.biggest,
                padding: padding,
                textScale: textScale,
                noteLines: noteLines,
                computer: isDesktopPlatform,
                rtl: rtl,
                tells: tells,
              );
              var plan = planned(1);
              final noteLines = ProfileWords.noteLines(
                context,
                words == null
                    ? [?line?.note]
                    : figures.faces.map((face) => words.headline(face).note),
                plan.width,
                textScale: textScale,
              );
              if (noteLines > 1) plan = planned(noteLines);
              return _page(
                context,
                plan,
                tells: tells,
                profile: profile,
                goals: records && (data != null || !reads!.hasError),
                known: data != null,
                overview: heard ? data : null,
                rhythm: rhythm?.value,
                figures: figures,
                player: player,
                records: records,
                lineOf: (sight) => switch ((words, sight.face)) {
                  (final words?, final face?) =>
                    sight.slice < 0
                        ? words.headline(face)
                        : words.slice(face, sight.slice),
                  _ => line,
                },
                words: words,
              );
            },
          ),
        ),
      ),
    );
  }

  ProfileFigures? _shownFigures;

  /// Hands new numbers to what draws them, once this frame is built.
  void _show(ProfileFigures figures, List<ProfileGoalFact> facts) {
    _motion.facts = facts;
    if (figures == _shownFigures) return;
    _shownFigures = figures;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _motion.look((ring) => ring.figures = figures);
    });
  }

  Widget _page(
    BuildContext context,
    ProfilePlan plan, {
    required bool tells,
    required bool goals,
    required bool known,
    required UserProfile profile,
    required ProfileOverview? overview,
    required ProfileRhythm? rhythm,
    required ProfileFigures figures,
    required bool player,
    required bool records,
    required ProfileLine? Function(RingSight sight) lineOf,
    required ProfileWords? words,
  }) {
    final l10n = context.l10n;
    final asks = profile.name.trim().isEmpty;
    final name = asks ? l10n.profileSetUp : profile.name.trim();
    final beside = plan.beside;
    final stage = MediaQuery.withClampedTextScaling(
      minScaleFactor: .8,
      maxScaleFactor: 1.3,
      child: ProfileStage(
        plan: plan,
        motion: _motion,
        scrolled: _scrolled,
        opening: _opening,
        figures: figures,
        lineOf: lineOf,
        name: name,
        onAddName: asks ? () => _edit(name: true) : null,
        action: player && !records
            ? AppActionButton(
                tonal: true,
                icon: const AppIcon(Icons.fiber_manual_record),
                label: Text(l10n.listeningStatsTurnOn),
                onPressed: () => ref
                    .read(settingsProvider.notifier)
                    .setListeningStatisticsEnabled(true),
              )
            : null,
      ),
    );
    final parts = ProfileParts(
      motion: _motion,
      opening: _opening,
      scrolled: _scrolled,
      overview: overview,
      player: player,
      goals: goals,
      known: known,
      beside: beside,
    );
    // The room the keyboard takes from the name and the button under it.
    final keyboard = _editing ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    final lift = math.max(
      0.0,
      ProfileEditStage.bottomOf(plan) + 12 - (plan.size.height - keyboard),
    );
    final trailing = DesktopWindowButtonRoom.trailingOf(context);
    final shares = overview != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: FadeTransition(
            opacity: _opening.drive(const OpeningRamp(0, .42)),
            child: ColoredBox(color: Theme.of(context).colorScheme.surface),
          ),
        ),
        Transform.translate(
          offset: Offset(0, keyboard == 0 ? 0 : -lift),
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              if (beside) ...[
                stage,
                PositionedDirectional(
                  start: plan.partsLeft - 12,
                  end: 0,
                  top: 0,
                  bottom: 0,
                  child: _PartsBeside(
                    scroll: _scroll,
                    scrolled: _scrolled,
                    plan: plan,
                    editing: _editing,
                    parts: parts,
                  ),
                ),
              ] else
                _upright(plan, stage, parts, tells: tells),
              ProfileHead(
                plan: plan,
                motion: _motion,
                scrolled: _scrolled,
                opening: _opening,
                source: () => widget.route?.source,
                name: name,
                asks: asks,
                ringName: (face, slice) => words?.ringName(face, slice) ?? '',
                nameEnd: trailing + (shares ? 116 : 68),
                photo: _photoOf(profile, plan.photo * 2),
              ),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: ProfileEditStage(
                  plan: plan,
                  motion: _motion,
                  shape: _shape,
                  lift: keyboard == 0 ? 0 : lift,
                  name: _name,
                  nameFocus: _nameFocus,
                  busy: _busy,
                  hasPhoto:
                      _photo != null ||
                      !_removePhoto && profile.photoPath != null,
                  onShape: (shape) {
                    setState(() => _shape = shape);
                    _motion
                      ..shape.to(shape)
                      ..wake();
                  },
                  onPickPhoto: _pickPhoto,
                  onRemovePhoto: () => setState(() {
                    _photo = null;
                    _removePhoto = true;
                  }),
                  onDone: _save,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: beside ? plan.middle.dx - plan.width / 2 - 8 : 0,
          width: beside ? plan.width + 16 : plan.size.width,
          top: plan.bar - kToolbarHeight / 2,
          height: kToolbarHeight,
          child: FadeTransition(
            opacity: _opening.drive(const OpeningRamp(.5, .9)),
            child: _Bar(
              editing: _editing,
              busy: _busy,
              // Beside the parts it ends far from the window's buttons.
              end: beside ? 0 : trailing,
              onBack: _editing
                  ? (_busy ? null : _leaveEditing)
                  : () => unawaited(Navigator.maybePop(context)),
              onEdit: _editing ? _save : _edit,
              onShare: shares
                  ? () => unawaited(
                      openProfileShare(
                        context,
                        profile: profile,
                        overview: overview,
                        rhythm: rhythm,
                      ),
                    )
                  : null,
            ),
          ),
        ),
        if (widget.route case final route?
            when !_editing && defaultTargetPlatform != TargetPlatform.android)
          GrownPageEdgeBack(route: route),
      ],
    );
  }

  Widget _photoOf(UserProfile profile, double size) {
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final path = _removePhoto ? null : profile.photoPath;
    final picked = _editing ? _photo : null;
    return AnimatedSwitcher(
      duration: motion.duration,
      child: ListenableBuilder(
        key: ValueKey(picked ?? path),
        listenable: _name,
        builder: (context, _) => ProfilePicture(
          name: _editing ? _name.text : profile.name,
          photo: picked,
          photoPath: path,
          shownAt: settingsPhotoSize,
          size: size,
        ),
      ),
    );
  }

  Widget _upright(
    ProfilePlan plan,
    Widget stage,
    Widget parts, {
    required bool tells,
  }) {
    final sides = MediaQuery.paddingOf(context);
    return CustomScrollView(
      controller: _scroll,
      physics: _editing ? const NeverScrollableScrollPhysics() : null,
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: plan.end(tells: tells),
            child: stage,
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            plan.partsMargin + sides.left,
            36,
            plan.partsMargin + sides.right,
            24,
          ),
          sliver: SliverToBoxAdapter(child: parts),
        ),
        const NavBarSliverSpacer(),
      ],
    );
  }
}

/// The parts beside the ring, which scroll under the top of the page.
class _PartsBeside extends StatelessWidget {
  const _PartsBeside({
    required this.scroll,
    required this.scrolled,
    required this.plan,
    required this.editing,
    required this.parts,
  });

  final ScrollController scroll;
  final ValueNotifier<double> scrolled;
  final ProfilePlan plan;
  final bool editing;
  final Widget parts;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomScrollView(
          controller: scroll,
          physics: editing ? const NeverScrollableScrollPhysics() : null,
          slivers: [
            SliverPadding(
              padding: EdgeInsetsDirectional.fromSTEB(
                12,
                plan.partsTop,
                plan.partsMargin,
                24,
              ),
              sliver: SliverToBoxAdapter(child: parts),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: plan.partsTop,
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: scrolled,
              builder: (context, scrolled, child) => Opacity(
                opacity: (scrolled / 24).clamp(0.0, 1.0),
                child: child,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, 1 - 22 / plan.partsTop, 1],
                    colors: [surface, surface, surface.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Back, Share and Edit, which editing turns into Cancel and Save.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.editing,
    required this.busy,
    required this.end,
    required this.onBack,
    required this.onEdit,
    required this.onShare,
  });

  final bool editing;
  final bool busy;
  final double end;
  final VoidCallback? onBack;
  final VoidCallback onEdit;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final style = barControlStyle(scheme);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Row(
      children: [
        SizedBox(
          width: BarBackButton.slotWidth(context),
          child: Center(
            child: AppIconButton.filledTonal(
              tooltip: editing
                  ? l10n.dialogCancel
                  : MaterialLocalizations.of(context).backButtonTooltip,
              isSelected: editing,
              icon: const AppIcon(Icons.arrow_back),
              selectedIcon: const AppIcon(Icons.close),
              style: style,
              onPressed: onBack,
            ),
          ),
        ),
        const Spacer(),
        if (onShare case final onShare?)
          IgnorePointer(
            ignoring: editing,
            child: ExcludeSemantics(
              excluding: editing,
              child: AnimatedOpacity(
                opacity: editing ? 0 : 1,
                duration: motion.duration,
                curve: motion.curve,
                child: AppIconButton.filledTonal(
                  tooltip: l10n.profileShare,
                  icon: const AppIcon(Icons.ios_share),
                  style: style,
                  onPressed: onShare,
                ),
              ),
            ),
          ),
        AppIconButton.filledTonal(
          tooltip: editing ? l10n.dialogSave : l10n.profileEditAction,
          isSelected: editing,
          icon: const AppIcon(Icons.edit_outlined),
          selectedIcon: const AppIcon(Icons.check),
          style: editing
              ? ButtonStyle(
                  backgroundColor: WidgetStatePropertyAll(
                    busy
                        ? scheme.primary.withValues(alpha: .4)
                        : scheme.primary,
                  ),
                  foregroundColor: WidgetStatePropertyAll(scheme.onPrimary),
                )
              : style,
          onPressed: busy ? null : onEdit,
        ),
        SizedBox(width: end + 8),
      ],
    );
  }
}
