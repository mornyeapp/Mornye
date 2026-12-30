import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/repo/repo_actions.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_icons.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_list.dart';
import 'package:mornye/screens/repo/shelf/shelf_motion.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/screens/repo/shelf/shelf_picture.dart';
import 'package:mornye/screens/repo/shelf/shelf_route.dart';
import 'package:mornye/screens/settings/extension_detail_page.dart';
import 'package:mornye/screens/settings/places/place_pull.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

part 'shelf_extension_sections.dart';

/// The page of one extension, the same before and after it is installed: the
/// living picture shows what it brings, and under or beside it stands what
/// there is to do and to know. The page takes the colour of its icon.
class ShelfExtensionPage extends ConsumerStatefulWidget {
  const ShelfExtensionPage({
    super.key,
    required this.id,
    this.offer,
    this.route,
  });

  final String id;

  /// What a repository offered when the page opened, for one that no
  /// repository lists any more.
  final RepoExtension? offer;

  /// The way here from the Extensions page; null where another page opened
  /// this one.
  final ShelfRoute? route;

  @override
  ConsumerState<ShelfExtensionPage> createState() => _ShelfExtensionPageState();
}

class _ShelfExtensionPageState extends ConsumerState<ShelfExtensionPage>
    with RepoActions<ShelfExtensionPage>, SingleTickerProviderStateMixin {
  late final _scroll = ScrollController(
    initialScrollOffset: widget.route?.resume?.scroll ?? 0,
  );

  /// The list beside the picture. A tablet that turns shows both for a frame.
  late final _list = ScrollController(
    initialScrollOffset: widget.route?.resume?.list ?? 0,
  );
  final _iconSlot = GlobalKey();
  late final _rows = ControlFade(
    _opening.drive(const OpeningRamp(ShelfRoute.coveredAt, .84)),
  );
  late final _buttons = ControlFade(_opening.drive(const OpeningRamp(.5, 1)));

  /// Seconds since the page opened, for what comes in one after another.
  late final _entrance = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    value: widget.route?.resume?.entrance,
    upperBound: 1.4,
    duration: MotionPace.duration(const Duration(milliseconds: 1400)),
  );
  late final PlacePull? _pull = switch (widget.route) {
    null => null,
    final route => PlacePull(route),
  };

  /// The extension as last seen, kept on the page while it leaves.
  late ShelfItem? _item = widget.offer == null
      ? null
      : ShelfItem(offer: widget.offer);

  /// The repository picked to install from.
  String? _installSource;
  bool _retrying = false;
  bool _leaving = false;

  ShelfMotion get _motion => ref.read(shelfMotionProvider);
  Animation<double> get _opening =>
      widget.route?.opening ?? kAlwaysCompleteAnimation;
  bool get _leaves => _leaving || !(widget.route?.isActive ?? true);

  @override
  void initState() {
    super.initState();
    final route = widget.route;
    if (route != null) {
      route.currentView = () => (
        opening: _opening.value,
        scroll: math.max(0.0, _scroll.positions.singleOrNull?.pixels ?? 0),
        list: math.max(0.0, _list.positions.singleOrNull?.pixels ?? 0),
        entrance: _entrance.value,
      );
      unawaited(route.popped.whenComplete(() => _leaving = true));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_entrance.isCompleted) unawaited(_entrance.forward());
      final item = _item;
      if (item?.copy case final copy? when copy.enabled) {
        unawaited(
          ref.read(extensionProvider.notifier).checkExtensionHealth(copy.id),
        );
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_entrance.isCompleted &&
        !MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.pages,
        )) {
      _entrance.value = _entrance.upperBound;
    }
  }

  @override
  void dispose() {
    widget.route?.currentView = null;
    _rows.dispose();
    _buttons.dispose();
    _entrance.dispose();
    _scroll.dispose();
    _list.dispose();
    super.dispose();
  }

  /// The offer as the picked repository has it, before it is installed.
  RepoExtension? _offerOf(ShelfItem item) {
    final offer = item.offer;
    final source = _installSource;
    if (offer == null || item.installed || source == null) return offer;
    return offer.sourceEntry(source)?.copyWith(sources: offer.sources) ?? offer;
  }

  void _install(RepoExtension offer) {
    HapticFeedback.lightImpact();
    unawaited(
      installExtension(
        offer,
        registryUrl: offer.registryUrl.isEmpty ? null : offer.registryUrl,
      ),
    );
  }

  void _update(RepoExtension offer) {
    HapticFeedback.lightImpact();
    unawaited(updateExtension(offer));
  }

  Future<void> _remove(ShelfItem item) async {
    if (!await confirmRemoveExtension(context, ref, item.id) || !mounted) {
      return;
    }
    // One that a repository offers can be installed again right here.
    if (item.offer == null) unawaited(Navigator.maybePop(context));
  }

  void _switch(ShelfItem item, bool enabled) {
    HapticFeedback.selectionClick();
    unawaited(
      ref
          .read(extensionProvider.notifier)
          .setExtensionEnabled(item.id, enabled),
    );
  }

  /// Has an extension that could not start try once more.
  Future<void> _retry(ShelfItem item) async {
    final extensions = ref.read(extensionProvider.notifier);
    setState(() => _retrying = true);
    await extensions.setExtensionEnabled(item.id, true);
    await extensions.refreshExtensions();
    if (mounted) setState(() => _retrying = false);
  }

  void _pickSource(String url) => setState(() => _installSource = url);

  /// Has the picture show [ability] for a while, and brings it into view.
  void _choose(ShelfItem item, ExtensionAbility ability) {
    HapticFeedback.selectionClick();
    _motion.arrange(
      ability,
      only: item.key,
      others: item.abilities,
      chosen: true,
    );
    if (shelfBeside(context) || !_scroll.hasClients) return;
    final motion = AppMotion.surface(context);
    unawaited(
      _scroll.animateTo(0, duration: motion.duration, curve: motion.curve),
    );
  }

  @override
  Widget build(BuildContext context) {
    final motion = ref.watch(shelfMotionProvider);
    final icons = ref.watch(shelfIconsProvider);
    final item = _item = ref.watch(shelfItemProvider(widget.id)) ?? _item;
    return ListenableBuilder(
      // Its picture, and with it its colour, may still be on the way.
      listenable: icons,
      builder: (context, _) => PlayerArtworkTheme(
        artUri: null,
        color: icons[widget.id.toLowerCase()]?.seed,
        child: Builder(
          builder: (context) {
            final visible = TickerMode.valuesOf(context).enabled;
            if (item != null && visible && !_leaves) {
              if (motion.picture.only != item.key) {
                motion.arrange(
                  item.abilities.firstOrNull,
                  only: item.key,
                  others: item.abilities,
                );
              }
              motion.paintWith(
                Theme.of(context).colorScheme,
                settingsGroupColor(context),
              );
            }
            return ShelfViewer(
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: statusIconsOver(Theme.of(context).colorScheme.surface),
                // A scaffold, for messages to show over this page.
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      IgnorePointer(
                        child: FadeTransition(
                          opacity: _opening.drive(const OpeningRamp(.1, .6)),
                          child: ColoredBox(
                            color: Theme.of(context).colorScheme.surface,
                          ),
                        ),
                      ),
                      if (item == null)
                        const _Unknown()
                      else if (shelfBeside(context))
                        _ExtensionBeside(page: this, item: item)
                      else
                        _ExtensionUpright(page: this, item: item),
                      if (widget.route case final route?
                          when defaultTargetPlatform != TargetPlatform.android)
                        GrownPageEdgeBack(route: route),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Everything there is to do and to know about [item], in order.
  List<Widget> _sections(ShelfItem item) => [
    for (final (index, section) in [
      _Name(page: this, item: item),
      _Actions(page: this, item: item),
      _About(item: item),
      _Brings(page: this, item: item),
      // What only an installed one has grows in with it, and goes with it.
      for (final (name, installed) in [
        ('songs', _songs(item.copy)),
        ('options', _options(item.copy)),
        ('connection', _connection(item)),
      ])
        SettingsRevealSlot(key: ValueKey(name), child: installed),
      if (item.copy case final copy?) ...[
        for (final (title, rows) in extensionExtras(context, copy))
          _Section(
            title: title,
            child: SettingsGroup(
              margin: EdgeInsets.zero,
              connected: true,
              children: rows,
            ),
          ),
      ],
      _Details(page: this, item: item, offer: _offerOf(item)),
    ].indexed)
      _Entering(
        key: section.key ?? ValueKey(section.runtimeType),
        entrance: _entrance,
        order: index,
        child: section,
      ),
  ];

  Widget? _songs(Extension? copy) =>
      copy == null || !copy.hasDownloadProvider ? null : _Songs(copy: copy);

  Widget? _options(Extension? copy) =>
      copy == null || copy.settings.isEmpty ? null : _Options(copy: copy);

  Widget? _connection(ShelfItem item) => switch (item.copy) {
    final copy? when copy.hasServiceHealth || copy.permissions.isNotEmpty =>
      _Connection(item: item, copy: copy),
    _ => null,
  };
}

/// Nothing knows this extension: it was removed, or never here.
class _Unknown extends StatelessWidget {
  const _Unknown();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: AlignmentDirectional.topStart,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: kToolbarHeight, child: BarBackButton()),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(context.l10n.storeEmptyNoExtensions),
          ),
        ],
      ),
    ),
  );
}

/// Comes up into its place, a little after what is above it.
class _Entering extends StatefulWidget {
  const _Entering({
    super.key,
    required this.entrance,
    required this.order,
    required this.child,
  });

  final Animation<double> entrance;
  final int order;
  final Widget child;

  @override
  State<_Entering> createState() => _EnteringState();
}

class _EnteringState extends State<_Entering> {
  Animation<double> get _spring => widget.entrance.drive(_Rise(widget.order));
  late final _along = ProxyAnimation(_spring);
  late final _fade = ControlFade(_along.drive(const OpeningRamp(0, 1 / 1.2)));
  late final _shift = _along.drive(Tween(begin: 26.0, end: 0.0));

  @override
  void didUpdateWidget(_Entering oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entrance != oldWidget.entrance ||
        widget.order != oldWidget.order) {
      _along.parent = _spring;
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    _along.parent = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _fade.fade(
    child: RepaintingTranslation(distance: _shift, child: widget.child),
  );
}

class _Rise extends Animatable<double> {
  const _Rise(this.order);

  final int order;

  @override
  double transform(double seconds) =>
      springAt(seconds - .08 - order * .04, stiffness: 230, damping: .95);
}

/// The page on a phone or an upright tablet: the picture on top, which gives
/// way to a bar as the page goes up.
class _ExtensionUpright extends StatelessWidget {
  const _ExtensionUpright({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final phone = materialPhoneLayout(context);
    final tall = math.min(
      phone ? 404.0 : 500.0,
      math.max(200.0, size.height * .46),
    );
    final low = padding.top + kToolbarHeight + 6;
    final side = math.max(phone ? 16.0 : 28.0, (size.width - 680) / 2);
    final pull = page._pull;
    final rows = page._rows.opacity;
    final list = NotificationListener<ScrollEndNotification>(
      onNotification: (end) {
        if (end.depth == 0) {
          pull?.release(end.dragDetails?.primaryVelocity ?? 0);
        }
        return false;
      },
      child: CustomScrollView(
        controller: page._scroll,
        dragStartBehavior: pull == null
            ? DragStartBehavior.start
            : DragStartBehavior.down,
        physics: pull?.physics,
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: tall + 24)),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: page._rows.controls(
              sliver: true,
              child: SliverList.list(children: page._sections(item)),
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(height: padding.bottom + 32)),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        FadeTransition(
          opacity: rows,
          child: Listener(
            onPointerCancel: (_) => pull?.release(null),
            child: list,
          ),
        ),
        AnimatedBuilder(
          animation: Listenable.merge([page._opening, page._scroll]),
          builder: (context, _) {
            final open = page._opening.value;
            final scrolled = page._scroll.hasClients
                ? page._scroll.offset
                : page._scroll.initialScrollOffset;
            final height = math.max(low, tall - scrolled);
            final head = Rect.fromLTWH(0, 0, size.width, height);
            final card = page.widget.route?.pictureRect;
            final rect = card == null ? head : Rect.lerp(card, head, open)!;
            final even = open.clamp(0.0, 1.0);
            final look = page.widget.route?.places.pictureLook;
            // The picture becomes a plain bar once it is a strip.
            final shows = ((height - low - 64) / 96).clamp(0.0, 1.0);
            // The bar then frosts what passes under it, but on its way back
            // into the picture it has the page's colour again.
            final strip = shows == 0 ? ((1 - even) * 8).clamp(0.0, 1.0) : 1.0;
            return Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: low,
                  child: AbsorbPointer(
                    child: TopBarFrost(
                      presence: rows,
                      amount: ((scrolled - tall + low) / TopBarFrost.ramp)
                          .clamp(0.0, 1.0),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: rect,
                  child: Opacity(
                    // Into the page below only at the end of its way there.
                    opacity:
                        strip *
                        mix(look?.picture ?? 1, 1, math.min(1, even * 3)),
                    child: _Head(
                      item: item,
                      corners: BorderRadius.vertical(
                        top: Radius.circular(36 * (1 - even)),
                        bottom: Radius.circular(mix(36, 36 * shows, even)),
                      ),
                      head: (padding.top + 12) * even,
                      aside: 44 * even,
                      // A bar turns into the picture again on its way back.
                      shows: mix(1, shows, even),
                      line: mix(look?.line ?? 1, 1, even),
                      named: even,
                    ),
                  ),
                ),
                Positioned(
                  top: padding.top,
                  left: 0,
                  right: 0,
                  height: kToolbarHeight,
                  child: page._buttons.fade(
                    child: _Bar(item: item, named: 1 - shows),
                  ),
                ),
              ],
            );
          },
        ),
        _FlyingIcon(page: page, item: item, under: low),
      ],
    );
  }
}

/// The page on a computer or a tablet on its side: the picture stays where
/// it was, and the page takes the place of the list.
class _ExtensionBeside extends StatelessWidget {
  const _ExtensionBeside({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  static const _margin = 24.0;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final rows = page._rows.opacity;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final from = page.widget.route?.pictureRect;
        final top = from?.top ?? padding.top + kToolbarHeight + 20;
        final wide = shelfPictureWidth(size.width);
        final left = Directionality.of(context) == TextDirection.rtl
            ? size.width - _margin - wide
            : _margin;
        final picture = Rect.fromLTRB(
          left,
          top,
          left + wide,
          math.max(top + 80, size.height - shelfPictureFoot(context)),
        );
        final list = CustomScrollView(
          controller: page._list,
          slivers: [
            SliverToBoxAdapter(child: SizedBox(height: top)),
            SliverPadding(
              padding: const EdgeInsetsDirectional.only(end: _margin),
              sliver: SliverList.list(children: page._sections(item)),
            ),
            SliverToBoxAdapter(child: SizedBox(height: padding.bottom + 32)),
          ],
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            PositionedDirectional(
              start: _margin + wide + shelfPictureGap,
              end: 0,
              top: 0,
              bottom: 0,
              child: page._rows.fade(child: list),
            ),
            PositionedDirectional(
              start: _margin + wide + shelfPictureGap,
              end: 0,
              top: 0,
              height: math.max(0, top - 8),
              child: AbsorbPointer(
                child: ListTopFrost(controller: page._list, presence: rows),
              ),
            ),
            AnimatedBuilder(
              animation: page._opening,
              builder: (context, _) => Stack(
                children: [
                  Positioned.fromRect(
                    rect: from == null
                        ? picture
                        : Rect.lerp(from, picture, page._opening.value)!,
                    child: _Head(
                      item: item,
                      corners: const BorderRadius.all(Radius.circular(36)),
                      named: page._opening.value.clamp(0.0, 1.0),
                    ),
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              start: _margin - 8,
              top: math.max(padding.top, top - kToolbarHeight - 4),
              height: kToolbarHeight,
              child: page._buttons.fade(child: const BarBackButton()),
            ),
            _FlyingIcon(page: page, item: item, under: 0),
          ],
        );
      },
    );
  }
}

/// The living picture of the page with the line it shows now.
class _Head extends ConsumerWidget {
  const _Head({
    required this.item,
    required this.corners,
    required this.named,
    this.head = 0,
    this.aside = 0,
    this.shows = 1,
    this.line = 1,
  });

  final ShelfItem item;
  final BorderRadius corners;

  /// What stays free above the cards.
  final double head;

  /// The room of the button at its corner.
  final double aside;

  /// How much of the picture is left on the way to a plain bar.
  final double shows;

  /// How much of the room of its line is kept free.
  final double line;

  /// How much of its line is there while the page opens.
  final double named;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final motion = ref.watch(shelfMotionProvider);
    final foot = shelfCaptionHeight(context);
    final downloads = ExtensionAbility.downloads(item.offer, item.copy);
    return ClipRRect(
      borderRadius: corners,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ShelfCanvas(
            corners: corners,
            visible: shows > 0,
            head: head,
            foot: foot * line,
            aside: aside,
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: foot,
            child: Opacity(
              opacity: (math.min(named, shows) * 2 - 1).clamp(0.0, 1.0),
              child: ValueListenableBuilder(
                valueListenable: motion.shown,
                builder: (context, ability, _) => ShelfCaption(
                  line:
                      ability?.brought(context.l10n, downloads: downloads) ??
                      '',
                ),
              ),
            ),
          ),
          if (shows < 1)
            Opacity(
              opacity: 1 - shows,
              child: ColoredBox(color: Theme.of(context).colorScheme.surface),
            ),
        ],
      ),
    );
  }
}

/// The way back, and what the page is about once the picture has gone.
class _Bar extends StatelessWidget {
  const _Bar({required this.item, required this.named});

  final ShelfItem item;
  final double named;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const BarBackButton(),
      const SizedBox(width: 10),
      Expanded(
        child: ExcludeSemantics(
          child: Opacity(
            opacity: (named * 2 - 1).clamp(0.0, 1.0),
            child: Row(
              children: [
                ShelfIconBox(item.id, size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.3,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// The icon on its way from its row to its place on the page, and back.
class _FlyingIcon extends StatelessWidget {
  const _FlyingIcon({
    required this.page,
    required this.item,
    required this.under,
  });

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  /// Where the bar over the page ends.
  final double under;

  static double sizeOf(BuildContext context) =>
      materialPhoneLayout(context) ? 68 : 76;

  @override
  Widget build(BuildContext context) {
    final route = page.widget.route;
    if (route == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: Listenable.merge([page._opening, page._scroll]),
        builder: (context, _) {
          final open = page._opening.value;
          if (open >= 1 && page._opening.isCompleted) {
            return const SizedBox.shrink();
          }
          final from = route.iconRect;
          final slot = page._iconSlot.currentContext?.findRenderObject();
          final to = route.placeOf(slot);
          if (from == null) return const SizedBox.shrink();
          final even = open.clamp(0.0, 1.0);
          // Scrolled out of the page, the icon comes from under the bar.
          final end = to ?? Rect.fromLTWH(16, under, from.width, from.height);
          final rect = Rect.lerp(
            from,
            end,
            open,
          )!.translate(0, math.sin(math.pi * even) * -20);
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(rect.height * .27),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: .34 * math.sin(math.pi * even),
                        ),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: FittedBox(
                    child: ShelfIconBox(item.id, size: sizeOf(context)),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
