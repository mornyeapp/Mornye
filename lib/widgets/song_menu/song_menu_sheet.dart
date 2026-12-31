import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/audio_quality_badges.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/control_surface.dart';
import 'package:mornye/widgets/desktop/context_menu.dart'
    show
        ContextMenuAction,
        WideMenuTransition,
        contextMenuPositionBelow,
        materialPointerMenuRowHeight,
        menuIconsDiffer,
        menuWindowButtonRow;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_flight.dart'
    show HandGive;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_lift.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/song_action_sheet.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';
import 'package:mornye/widgets/song_menu/menu_accents.dart';
import 'package:mornye/widgets/song_menu/menu_buttons.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

part 'menu_card.dart';
part 'pointer_menu.dart';
part 'tv_menu.dart';

/// What a menu acts on, over its rows: the cover with Play at its corner,
/// the name, and up to two lines under it.
class MenuSubject {
  const MenuSubject({
    required this.title,
    this.subtitle,
    this.note,
    this.art,
    this.arts = const [],
    this.songFile,
    this.picture,
    this.icon,
    this.round = false,
    this.explicit = false,
  });

  final String title;
  final String? subtitle;

  /// A quieter third line: the quality of a song, how many songs there are.
  final String? note;

  /// The cover, as `PlayerArtwork` takes it. Without one the picture of the
  /// row the menu opened on is shown, else [icon].
  final String? art;

  /// The covers of several things, the front one first, shown as a fan.
  final List<String> arts;

  /// A song file on this device whose own artwork shows when [art] cannot.
  final String? songFile;

  /// What stands for it where a cover cannot: a station's logo on its own
  /// colour, or a name on one. Square, and scaled to fit.
  final Widget? picture;
  final IconData? icon;

  /// Whether the picture is a circle, as an artist's is.
  final bool round;
  final bool explicit;

  bool looksLike(MenuSubject other) =>
      title == other.title &&
      subtitle == other.subtitle &&
      note == other.note &&
      art == other.art &&
      listEquals(arts, other.arts) &&
      songFile == other.songFile &&
      picture == other.picture &&
      icon == other.icon &&
      round == other.round &&
      explicit == other.explicit;
}

/// The contents of a menu.
class SongMenu {
  const SongMenu({this.subject, required this.groups, this.flat = false});

  final MenuSubject? subject;
  final List<List<ContextMenuAction>> groups;

  /// See [MenuLayout.of].
  final bool flat;
}

/// The header and all the pages show the same live choices. Read their
/// providers and place the actions once, even while two pages are visible.
class _MenuScope extends InheritedWidget {
  _MenuScope({
    required this.subject,
    required this.layout,
    required Widget child,
  }) : super(
         child: _CoverAccents(
           art: subject?.art ?? subject?.arts.firstOrNull,
           child: child,
         ),
       );

  final MenuSubject? subject;
  final MenuLayout layout;

  static _MenuScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MenuScope>()!;

  @override
  bool updateShouldNotify(_MenuScope oldWidget) =>
      layout != oldWidget.layout || subject != oldWidget.subject;
}

/// The cover's accents on the app's own ground: the sheet, card or panel
/// around the menu has the app's colour, and so have its rows.
class _CoverAccents extends StatelessWidget {
  const _CoverAccents({required this.art, required this.child});

  final String? art;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = Theme.of(context);
    return PlayerArtworkTheme(
      artUri: art,
      child: Builder(
        builder: (context) {
          final cover = Theme.of(context);
          final scheme = cover.colorScheme;
          final live = app.copyWith(
            sliderTheme: cover.sliderTheme,
            progressIndicatorTheme: cover.progressIndicatorTheme,
            colorScheme: app.colorScheme.copyWith(
              primary: scheme.primary,
              onPrimary: scheme.onPrimary,
              primaryContainer: scheme.primaryContainer,
              onPrimaryContainer: scheme.onPrimaryContainer,
              secondary: scheme.secondary,
              onSecondary: scheme.onSecondary,
              secondaryContainer: scheme.secondaryContainer,
              onSecondaryContainer: scheme.onSecondaryContainer,
              tertiary: scheme.tertiary,
              onTertiary: scheme.onTertiary,
              tertiaryContainer: scheme.tertiaryContainer,
              onTertiaryContainer: scheme.onTertiaryContainer,
            ),
          );
          return MenuAccents(
            app: app,
            live: live,
            child: Theme(data: live, child: child),
          );
        },
      ),
    );
  }
}

/// The row that closed the menu; it runs once the menu is on its way out.
class _Chosen {
  const _Chosen(this.run);

  final VoidCallback run;
}

/// Shows [menu] on Material: a sheet on a phone, a card beside [at] on a
/// tablet, a panel at the side of a television, and on a computer a menu at
/// [at] whose pages open beside it.
/// [menu] is built again as what it watches changes, so a menu that stays
/// open keeps up.
///
/// With [lifts] the cover of the row [from] is in, [row] or [context] by
/// default, comes out of it into the header. A row runs once the menu is on
/// its way out, except those that change in place and those that open a page
/// of it. Completes with whether anything was chosen.
///
/// [at] is a global position, under [context] by default. [aboveEnd] is as
/// in `showContextMenu`.
Future<bool> showSongMenu(
  BuildContext context, {
  required SongMenu Function(BuildContext context, WidgetRef ref) menu,
  bool lifts = true,
  BuildContext? from,
  BuildContext? row,
  Offset? at,
  bool aboveEnd = false,
}) async {
  if (tvRoom(context)) return _showTvMenu(context, menu);
  final phone = materialPhoneLayout(context);
  final session = _Session(
    menu,
    // Named by the caller, a cover may be as large as the player's.
    !lifts
        ? null
        : from == null
        ? LiftedCover.near(row ?? context)
        : LiftedCover.near(from, largest: double.infinity),
    asksInPlace: isDesktopPlatform,
  );
  final result = phone
      ? await showAppModalBottomSheet<Object?>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          sizesItself: true,
          builder: (_) => _SongMenuSheet(session: session),
        )
      : await _showBeside(context, session, at: at, aboveEnd: aboveEnd);
  final chosen = session.pages.close(result);
  if (chosen is! _Chosen) return session.changed;
  // The menu has only begun to close, so its cover can go on from there.
  if (context.mounted) {
    final place = session.letGo == null ? null : session.headerCover;
    LiftedCover.opening(
      row ?? from ?? context,
      chosen.run,
      at: place == null ? null : (rect: place, corner: _HeaderSize.corner),
      letGo: () => session.letGo?.call(),
    );
  } else {
    chosen.run();
  }
  return true;
}

/// One opened menu.
class _Session {
  _Session(this.menu, this.cover, {required this.asksInPlace});

  final SongMenu Function(BuildContext context, WidgetRef ref) menu;
  final LiftedCover? cover;

  /// See [SheetPagesController.asksInPlace].
  final bool asksInPlace;

  /// Set by a row that ran with the sheet still open.
  bool changed = false;

  /// The cover went on to the mini player or to the sheet a row opened, so
  /// the header lets go of it.
  final hopped = ValueNotifier(false);

  /// Gives the cover away while it flies home. Null without one.
  VoidCallback? letGo;
  final headerKey = GlobalKey();

  // Kept, so that a turn back to it builds only what changed meanwhile.
  late final _first = _MenuPage(session: this);
  late final pages = SheetPagesController(
    (_) => _first,
    asksInPlace: asksInPlace,
  )..coverRect = () => headerCover;

  RenderBox? get _headerBox =>
      headerKey.currentContext?.findRenderObject() as RenderBox?;

  /// Where the sheet shows its cover: in the header, or in the card of the
  /// question the sheet has become.
  Rect? get headerCover {
    if (pages.cardPicture case final picture?) return picture;
    final box = _headerBox;
    if (box == null || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  /// Whether the header shows a cover or an icon in its place.
  bool pictures(MenuSubject? subject) =>
      subject != null &&
      (cover != null ||
          subject.arts.isNotEmpty ||
          (subject.art ?? '').isNotEmpty ||
          subject.picture != null ||
          subject.icon != null);

  MenuLayout layoutOf(SongMenu menu) => MenuLayout.of(
    menu.groups,
    flat: menu.flat,
    pictured: pictures(menu.subject),
  );

  SongMenu? _shown;
  MenuLayout? _layout;

  /// What each action on show runs now, where the menu was read again since.
  Map<ContextMenuAction, ContextMenuAction> _latest = const {};

  /// The subject and [layoutOf] of [menu], or those on show while it looks the
  /// same, so that reading it again builds nothing.
  (MenuSubject?, MenuLayout) steady(SongMenu menu) {
    final (shown, layout) = (_shown, _layout);
    final latest = shown == null || layout == null
        ? null
        : _sameLook(shown, menu);
    if (latest != null) {
      _latest = latest;
      return (shown!.subject, layout!);
    }
    _shown = menu;
    _latest = const {};
    return (menu.subject, _layout = layoutOf(menu));
  }

  static Map<ContextMenuAction, ContextMenuAction>? _sameLook(
    SongMenu shown,
    SongMenu menu,
  ) {
    final (was, subject) = (shown.subject, menu.subject);
    final named = was == null || subject == null
        ? was == subject
        : was.looksLike(subject);
    if (!named ||
        shown.flat != menu.flat ||
        shown.groups.length != menu.groups.length) {
      return null;
    }
    final latest = Map<ContextMenuAction, ContextMenuAction>.identity();
    for (final (index, group) in shown.groups.indexed) {
      final now = menu.groups[index];
      if (group.length != now.length) return null;
      for (final (index, action) in group.indexed) {
        if (!action.looksLike(now[index])) return null;
        latest[action] = now[index];
      }
    }
    return latest;
  }

  /// Sends the cover on to the mini player, where the songs now wait.
  void _hop(BuildContext context) {
    final cover = this.cover;
    if (cover == null ||
        !MaterialMotionScope.allows(
          context,
          MaterialMotionTier.high,
          MotionArea.pages,
        ) ||
        !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final overlay = Navigator.of(context).overlay;
    final place = headerCover;
    if (overlay == null || place == null) return;
    hopped.value = hopToMiniPlayer(
      overlay,
      image: cover.image,
      from: place,
      corner: _HeaderSize.corner,
    );
  }

  /// Runs [action] as its kind asks.
  Future<void> run(BuildContext context, ContextMenuAction action) async {
    final onSelected = (_latest[action] ?? action).onSelected;
    if (onSelected == null) return;
    final kind = action.kind;
    if (action.stays) {
      changed = true;
      unawaited(HapticFeedback.lightImpact());
      onSelected();
      return;
    }
    if (action.switched != null) {
      changed = true;
      onSelected();
      // The switch is seen turning before the menu makes way.
      await Future<void>.delayed(const Duration(milliseconds: 360));
      if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.pop(context);
      }
      return;
    }
    if (action.hostedIn(panel: asksInPlace)) {
      if (pages.busy) return;
      changed = true;
      final route = pages.route = ModalRoute.of(context);
      final shown = await pages.host(onSelected);
      // It had nothing to ask: the menu is done.
      if (!shown && context.mounted && (route?.isCurrent ?? false)) {
        Navigator.pop(context);
      }
      return;
    }
    if (kind?.queues ?? false) _hop(context);
    Navigator.pop(context, _Chosen(onSelected));
  }
}

class _SongMenuSheet extends ConsumerStatefulWidget {
  const _SongMenuSheet({required this.session});

  final _Session session;

  @override
  ConsumerState<_SongMenuSheet> createState() => _SongMenuSheetState();
}

/// Brings the cover out of its row as a menu opens and home as it closes,
/// and lets go of the session with it.
mixin _LiftsCover<T extends ConsumerStatefulWidget> on ConsumerState<T>
    implements TickerProvider {
  late final _flight = AnimationController.unbounded(vsync: this, value: 1);
  ModalRoute<Object?>? _route;
  bool _started = false;
  bool _enabled = false;

  _Session get _session;

  /// How the cover travels, null for not at all.
  AnimationStyle? _travel(BuildContext context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context)
      ?..animation?.addStatusListener(_routeChanged);
    _enabled =
        MaterialMotionScope.allows(
          context,
          _session.cover == null
              ? MaterialMotionTier.mid
              : MaterialMotionTier.high,
          MotionArea.pages,
        ) &&
        TickerMode.valuesOf(context).enabled;
    if (!_enabled && _flight.value != 1) _flight.value = 1;
  }

  // A plain list or a header without anything to move needs no ticker.
  void _enter(MenuSubject? subject, MenuLayout layout) {
    if (_started) return;
    _started = true;
    if (subject == null || !_session.pictures(subject)) return;
    final cover = _session.cover;
    if (cover != null) _session.letGo = _giveCover;
    if (cover == null && subject.arts.length < 2 && layout.play == null) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    if (_enabled) _flight.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _route?.isActive == false) return;
      // Without a flight the row keeps its cover.
      if (_enabled) cover?.takeAway();
      // A dialog can cover the sheet before its first frame. Leave the
      // picture in the header so it is there when the dialog goes away.
      if (_route?.isCurrent == false) {
        _flight.value = 1;
        return;
      }
      if (!_enabled || _flight.value == 1) return;
      final motion = _travel(context);
      unawaited(
        _flight.animateTo(
          1,
          duration: motion?.duration ?? Duration.zero,
          curve: motion?.curve ?? Curves.linear,
        ),
      );
    });
  }

  void _giveCover() {
    if (!mounted) return;
    _session.hopped.value = true;
    _flight.value = 1;
    _session.cover?.putBack();
  }

  // As the menu leaves, the cover goes home, unless it went on.
  void _routeChanged(AnimationStatus status) {
    final cover = _session.cover;
    // In the frame that takes the menu away, not the one after it.
    if (status == AnimationStatus.dismissed) cover?.putBack();
    if (status != AnimationStatus.reverse || !mounted) return;
    if (_session.hopped.value || cover == null || !cover.attached) {
      cover?.putBack();
      return;
    }
    if (!_enabled) return;
    unawaited(
      _flight.animateTo(
        0,
        duration: _route?.reverseTransitionDuration ?? Duration.zero,
        curve: Easing.emphasizedDecelerate,
      ),
    );
  }

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_routeChanged);
    _flight.dispose();
    _session.letGo = null;
    _session.cover?.dispose();
    _session.hopped.dispose();
    _session.pages.dispose();
    super.dispose();
  }
}

class _SongMenuSheetState extends ConsumerState<_SongMenuSheet>
    with SingleTickerProviderStateMixin, _LiftsCover {
  @override
  _Session get _session => widget.session;

  @override
  AnimationStyle? _travel(BuildContext context) =>
      AppMotion.surfaceEntrance(context);

  @override
  void initState() {
    super.initState();
    _session.pages.addListener(_paged);
  }

  // A hosted page can change an answer without writing a provider.
  void _paged() => setState(() {});

  @override
  void dispose() {
    _session.pages.removeListener(_paged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (subject, layout) = _session.steady(_session.menu(context, ref));
    final pictured = _session.pictures(subject);
    _enter(subject, layout);
    _HeaderCover cover(Animation<double> inner) => _HeaderCover(
      session: _session,
      subject: subject!,
      play: layout.play,
      flight: _flight,
      inner: inner,
    );
    return _MenuScope(
      subject: subject,
      layout: layout,
      child: SheetPages(
        controller: _session.pages,
        coverInset: pictured
            ? _HeaderSize.of(context).innerSize + context.tokens.gapMd
            : 0,
        cover: !pictured
            ? null
            : (_, inner) => Positioned.fill(child: cover(inner)),
        picture: !pictured
            ? null
            : (
                child: Builder(builder: cover(kAlwaysDismissedAnimation).still),
                box: () => _session._headerBox,
              ),
      ),
    );
  }
}

/// The room the cover takes in the header; the cover itself is drawn over
/// the pages, where it moves between them.
class _HeaderSize {
  const _HeaderSize({
    required this.size,
    required this.start,
    required this.top,
    this.innerTop = 0,
    required this.badge,
    required this.badgeOver,
  });

  /// Under a sheet's handle.
  static const sheet = _HeaderSize(
    size: 84,
    start: 24,
    top: 32,
    innerTop: 32,
    badge: 38,
    badgeOver: Offset(8, 6),
  );
  static const card = _HeaderSize(
    size: 84,
    start: 24,
    top: 20,
    innerTop: 18,
    badge: 38,
    badgeOver: Offset(8, 6),
  );

  /// A computer's pages stand beside the menu, so its cover stays.
  static const panel = _HeaderSize(
    size: 56,
    start: 4,
    top: 4,
    badge: 26,
    badgeOver: Offset(6, 5),
  );

  static _HeaderSize of(BuildContext context) =>
      switch (SheetPageFrame.of(context)) {
        SheetPageForm.sheet || SheetPageForm.dialog => sheet,
        SheetPageForm.card => card,
        SheetPageForm.panel => panel,
      };

  /// The corner as a share of the width: 16 on 84.
  static const corner = 16 / 84;

  final double size;
  final double innerSize = 48;
  final double start;
  final double top;
  final double innerTop;

  /// Play, and how far it reaches past the cover.
  final double badge;
  final Offset badgeOver;
}

class _HeaderCover extends StatelessWidget {
  const _HeaderCover({
    required this.session,
    required this.subject,
    required this.play,
    required this.flight,
    required this.inner,
  });

  final _Session session;
  final MenuSubject subject;
  final ContextMenuAction? play;
  final Animation<double> flight;
  final Animation<double> inner;

  @override
  Widget build(BuildContext context) {
    final at = _HeaderSize.of(context);
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final gap = context.tokens.gapLg;
    final picture = ExcludeSemantics(
      key: session.headerKey,
      child: ValueListenableBuilder(
        valueListenable: session.hopped,
        builder: (_, hopped, cover) =>
            Visibility.maintain(visible: !hopped, child: cover!),
        child: HandGive(
          gives: session.pages.coverGives,
          child: subject.arts.length > 1 ? _fan(context) : _single(context),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        LayoutBuilder(
          builder: (_, constraints) {
            final across = constraints.maxWidth - gap - at.innerSize - at.start;
            // Keep the image and its clip at the outer size. Turning a page
            // only moves and scales them, including the position a pocket
            // reads when it takes the cover from this header.
            return OverflowBox(
              alignment: AlignmentDirectional.topStart,
              minWidth: at.size,
              maxWidth: at.size,
              minHeight: at.size,
              maxHeight: at.size,
              child: AnimatedBuilder(
                animation: inner,
                builder: (_, child) {
                  final t = inner.value;
                  final scale = lerpDouble(1, at.innerSize / at.size, t)!;
                  return Transform(
                    alignment: AlignmentDirectional.topStart,
                    transform: Matrix4.translationValues(
                      direction * (at.start + across * t),
                      lerpDouble(at.top, at.innerTop, t)!,
                      0,
                    )..scaleByDouble(scale, scale, 1, 1),
                    child: child,
                  );
                },
                child: picture,
              ),
            );
          },
        ),
        if (play case final play?)
          PositionedDirectional(
            start: at.start + at.size - at.badge + at.badgeOver.dx,
            top: at.top + at.size - at.badge + at.badgeOver.dy,
            child: _PlayBadge(
              size: at.badge,
              flight: flight,
              inner: inner,
              label: play.label,
              onPlay: play.onSelected == null
                  ? null
                  : () => session.run(context, play),
            ),
          ),
      ],
    );
  }

  Widget _single(BuildContext context) {
    final cover = session.cover;
    return CoverFlight(
      flight: flight,
      source: cover,
      to: () => session.headerCover,
      corner: _corner,
      size: _HeaderSize.of(context).size,
      child: _picture,
    );
  }

  double get _corner => subject.round ? 0.5 : _HeaderSize.corner;

  Widget get _picture => switch (subject.picture) {
    final picture? => FittedBox(child: picture),
    null => _Picture(
      art: subject.art ?? subject.arts.firstOrNull,
      songFile: subject.songFile,
      icon: subject.icon,
      cover: session.cover,
    ),
  };

  /// The cover once more, for a card. It is away while the cover flies.
  Widget still(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([flight, session.hopped]),
    builder: (_, child) => Visibility.maintain(
      visible: flight.value == 1 && !session.hopped.value,
      child: child!,
    ),
    child: subject.arts.length > 1
        ? _fan(context)
        : ClipRRect(
            borderRadius: BorderRadius.circular(
              _corner * SheetLift.pictureExtent,
            ),
            child: _picture,
          ),
  );

  /// Up to three covers behind each other, the first one in front.
  Widget _fan(BuildContext context) {
    final arts = subject.arts;
    Widget picture(int index) => SizedBox.square(
      dimension: 66,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.tokens.radiusCover),
        child: _Picture(art: arts[index], icon: subject.icon),
      ),
    );
    return FittedBox(
      child: SizedBox.square(
        dimension: _HeaderSize.sheet.size,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            for (var index = math.min(3, arts.length) - 1; index > 0; index--)
              AnimatedBuilder(
                animation: flight,
                // They open out of one pile as the sheet comes up.
                builder: (_, child) => Transform.rotate(
                  angle: const [0.0, 0.16, -0.16][index] * flight.value,
                  child: Transform.translate(
                    offset: Offset(
                      const [0.0, 9.0, -9.0][index] * flight.value,
                      0,
                    ),
                    child: child,
                  ),
                ),
                child: picture(index),
              ),
            // The front one stays centred while the others fan out.
            picture(0),
          ],
        ),
      ),
    );
  }
}

/// The cover in the header's own size, over the row's picture until it is
/// ready.
class _Picture extends StatelessWidget {
  const _Picture({this.art, this.songFile, this.icon, this.cover});

  final String? art;
  final String? songFile;
  final IconData? icon;
  final LiftedCover? cover;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = cover?.image;
    final decode = CachedCoverImage.cacheExtentForLogicalSize(
      context,
      _HeaderSize.sheet.size,
    );
    Widget waiting(BuildContext _) => row != null
        ? RawImage(image: row, fit: BoxFit.cover)
        : ColoredBox(
            color: scheme.surfaceContainerHighest,
            child: Center(
              child: AppIcon(
                icon ?? Icons.music_note,
                size: 32,
                color: scheme.onSurfaceVariant,
              ),
            ),
          );
    return SizedBox.expand(
      child: (art ?? '').isEmpty && (songFile ?? '').isEmpty
          ? waiting(context)
          : LocalOrNetworkCoverImage(
              url: art ?? '',
              songFile: songFile,
              localCacheWidth: decode,
              networkCacheWidth: decode,
              fadeInDuration: Duration.zero,
              placeholder: waiting,
            ),
    );
  }
}

/// Play on the cover's corner, in the cover's colours. It pops up once the
/// cover has landed and sinks away on an inner page.
class _PlayBadge extends StatelessWidget {
  const _PlayBadge({
    required this.size,
    required this.flight,
    required this.inner,
    required this.label,
    required this.onPlay,
  });

  final double size;
  final Animation<double> flight;
  final Animation<double> inner;
  final String label;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([flight, inner]),
      builder: (context, child) {
        // The flying cover would hide it: it pops up once that has landed.
        final landed = flight.value == 1;
        final outer = (1 - inner.value).clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: !landed || outer < 0.5,
          child: Transform.scale(
            scale: outer,
            child: AnimatedScale(
              scale: landed ? 1 : 0,
              duration: motion.duration,
              curve: Curves.easeOutBack,
              child: child,
            ),
          ),
        );
      },
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const CircleBorder(),
          color:
              ControlSurface.maybeOf(context)?.color ??
              Theme.of(context).bottomSheetTheme.backgroundColor ??
              scheme.surfaceContainerLow,
        ),
        child: Padding(
          padding: EdgeInsets.all(size < 30 ? 2 : 3),
          child: SizedBox.square(
            dimension: size,
            child: SheetPageFrame.of(context) == SheetPageForm.panel
                ? _PointerPlay(label: label, onPlay: onPlay)
                : IconButton.filled(
                    key: const ValueKey('song-menu-play'),
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      padding: EdgeInsets.zero,
                    ),
                    tooltip: label,
                    onPressed: onPlay,
                    icon: const AppIcon(Icons.play_arrow_rounded, size: 24),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The menu itself, the first page.
class _MenuPage extends StatelessWidget {
  const _MenuPage({required this.session});

  final _Session session;

  @override
  Widget build(BuildContext context) =>
      HeldAccents(child: _MenuRows(session: session));
}

class _MenuRows extends StatelessWidget {
  const _MenuRows({required this.session});

  final _Session session;

  @override
  Widget build(BuildContext context) {
    final menu = _MenuScope.of(context);
    final layout = menu.layout;
    final subject = menu.subject;
    void run(ContextMenuAction action) => session.run(context, action);
    return AppScrollableSheet(
      builder: (context, controller) => SongActionSheet(
        scrollController: controller,
        header: subject == null
            ? const SizedBox.shrink()
            : _MenuHeader(
                subject: subject,
                pictured: session.pictures(subject),
              ),
        lead: [
          if (layout.strong != null || layout.buttons.isNotEmpty)
            MenuButtonRow(
              strong: layout.strong,
              buttons: layout.buttons,
              onSelected: run,
            ),
          if (layout.tiles.isNotEmpty)
            MenuTiles(tiles: layout.tiles, onSelected: run),
        ],
        groups: [
          for (final group in layout.lines)
            [
              for (final line in group)
                switch (line) {
                  MenuActionLine(:final action) => menuRow(
                    context,
                    action,
                    onSelected: run,
                  ),
                  MenuPageLine(:final page) => SettingsItem(
                    key: ValueKey('song-menu-${page.name}'),
                    icon: _pageIcon(page),
                    title: _pageTitle(context, page),
                    onTap: () => session.pages.open(
                      (_) => _PartPage(session: session, page: page),
                    ),
                  ),
                },
            ],
        ],
      ),
    );
  }
}

IconData _pageIcon(MenuSpot page) => switch (page) {
  MenuSpot.tools => Icons.tune,
  MenuSpot.send => Icons.send_outlined,
  _ => Icons.content_copy_rounded,
};

String _pageTitle(BuildContext context, MenuSpot page) => switch (page) {
  MenuSpot.tools => context.l10n.songMenuTools,
  MenuSpot.send => context.l10n.songMenuSend,
  _ => context.l10n.trackOptionCopy,
};

/// A page of the menu for the actions of one kind.
class _PartPage extends StatelessWidget {
  const _PartPage({required this.session, required this.page});

  final _Session session;
  final MenuSpot page;

  @override
  Widget build(BuildContext context) => HeldAccents(
    child: _PartRows(session: session, page: page),
  );
}

class _PartRows extends StatelessWidget {
  const _PartRows({required this.session, required this.page});

  final _Session session;
  final MenuSpot page;

  @override
  Widget build(BuildContext context) {
    final menu = _MenuScope.of(context);
    final actions = menu.layout.pages[page] ?? const [];
    var tiles = [
      for (final action in actions)
        if (action.kind?.tiled ?? false) action,
    ];
    if (tiles.length < 2) tiles = const [];
    final rows = [
      for (final action in actions)
        if (!tiles.contains(action)) action,
    ];
    void run(ContextMenuAction action) => session.run(context, action);
    return AppScrollableSheet(
      builder: (context, controller) => SongActionSheet(
        scrollController: controller,
        header: SheetPageHeader(
          title: _pageTitle(context, page),
          subtitle: menu.subject?.title,
        ),
        lead: [if (tiles.isNotEmpty) MenuTiles(tiles: tiles, onSelected: run)],
        groups: [
          if (rows.isNotEmpty)
            [
              for (final action in rows)
                menuRow(context, action, onSelected: run),
            ],
        ],
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  const _MenuHeader({required this.subject, required this.pictured});

  final MenuSubject subject;
  final bool pictured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final text = theme.textTheme;
    final at = _HeaderSize.of(context);
    final small = SheetPageFrame.of(context) == SheetPageForm.panel;
    Widget line(String? text, TextStyle? style) => text == null || text.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: EdgeInsets.only(top: small ? 0 : 2),
            child: Text(
              text,
              style: style?.copyWith(color: quiet),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
    return Padding(
      padding: small
          ? EdgeInsetsDirectional.fromSTEB(pictured ? 4 : 12, 4, 10, 12)
          : EdgeInsetsDirectional.fromSTEB(at.start, 8, at.start, 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: pictured ? at.size : 0),
        child: Row(
          children: [
            if (pictured)
              // The badge reaches past the cover.
              SizedBox(width: at.size + (small ? 14 : 20)),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExplicitTrackTitle(
                    title: subject.title,
                    explicit: subject.explicit,
                    style: small
                        ? text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          )
                        : text.titleLarge,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  line(
                    subject.subtitle,
                    small ? text.bodyMedium : text.bodyLarge,
                  ),
                  line(subject.note, text.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of the list: dimmed where it cannot run, with a check where it
/// is the active choice, in the error colour where it takes something away.
Widget menuRow(
  BuildContext context,
  ContextMenuAction action, {
  required ValueChanged<ContextMenuAction> onSelected,
}) {
  final onTap = action.onSelected == null ? null : () => onSelected(action);
  if (action.switched case final switched?) {
    return SettingsSwitchItem(
      icon: action.icon,
      title: action.label,
      subtitle: action.value,
      value: switched,
      onChanged: onTap == null ? null : (_) => onTap(),
    );
  }
  final error = action.destructive ? Theme.of(context).colorScheme.error : null;
  return SettingsDimmed(
    enabled: onTap != null,
    child: action.checked && !action.stays
        ? LiveAccents(
            child: SettingsItem.choice(
              icon: action.icon,
              title: action.label,
              subtitle: action.value,
              selected: true,
              onTap: onTap,
            ),
          )
        : SettingsItem(
            icon: action.icon,
            iconColor: error,
            title: action.label,
            titleColor: error,
            subtitle: action.value,
            showChevron: action.hostedIn(panel: false) && !action.destructive,
            onTap: onTap,
          ),
  );
}
