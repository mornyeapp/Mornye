part of 'settings_place_page.dart';

/// The page that a place on a computer puts in the room of its options.
mixin _PlaceAside
    on
        ConsumerState<SettingsPlacePage>,
        TickerProviderStateMixin<SettingsPlacePage> {
  SettingsAside? _aside;
  bool _asideOpen = false;
  FocusNode? _asideFrom;
  final _asideFocus = FocusScopeNode(debugLabel: 'over the options');
  final _asideBack = FocusNode(debugLabel: 'back to the options');
  late final _asideIn = AnimationController.unbounded(vsync: this);

  static final _asideSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 340,
    ratio: .9,
  );

  void _openAside(SettingsAside aside) {
    if (!_asideOpen) _asideFrom = FocusManager.instance.primaryFocus;
    setState(() {
      _aside = aside;
      _asideOpen = true;
    });
    _moveAside(1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _asideOpen) _asideBack.requestFocus();
    });
  }

  void _closeAside() {
    if (!_asideOpen) return;
    setState(() => _asideOpen = false);
    _moveAside(0);
    final from = _asideFrom;
    _asideFrom = null;
    // The rows take the focus again only once they are no longer excluded.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_asideOpen && (from?.context?.mounted ?? false)) {
        from!.requestFocus();
      }
    });
  }

  void _moveAside(double to) {
    if (!MaterialMotionScope.allows(
      context,
      MaterialMotionTier.mid,
      MotionArea.pages,
    )) {
      _asideIn.value = to;
      _asideRested(to);
      return;
    }
    unawaited(
      _asideIn
          .animateWith(
            SpringSimulation(
              MotionPace.spring(_asideSpring),
              _asideIn.value,
              to,
              _asideIn.velocity,
              snapToEnd: true,
            ),
          )
          .orCancel
          .then((_) => _asideRested(to), onError: (_) {}),
    );
  }

  void _asideRested(double at) {
    if (mounted && at == 0 && !_asideOpen) setState(() => _aside = null);
  }

  void _disposeAside() {
    _asideIn.dispose();
    _asideFocus.dispose();
    _asideBack.dispose();
  }

  /// The [options], which give way while a page stands over them.
  Widget _makingRoom(Widget options) => !isDesktopPlatform
      ? options
      : ExcludeFocus(
          excluding: _asideOpen,
          child: ExcludeSemantics(
            excluding: _asideOpen,
            child: IgnorePointer(
              ignoring: _asideOpen,
              child: _AsideShift(along: _asideIn, leaves: true, child: options),
            ),
          ),
        );

  /// The page over the options, or null.
  Widget? _asidePage() => switch (_aside) {
    null => null,
    final aside => IgnorePointer(
      ignoring: !_asideOpen,
      child: ExcludeFocus(
        excluding: !_asideOpen,
        child: _AsideShift(
          along: _asideIn,
          leaves: false,
          child: FocusScope(
            node: _asideFocus,
            child: _AsidePage(
              key: aside.key,
              aside: aside,
              back: _asideBack,
              onBack: _closeAside,
            ),
          ),
        ),
      ),
    ),
  };
}

/// Moves the options to the side as the page over them comes, and back.
class _AsideShift extends StatelessWidget {
  const _AsideShift({
    required this.along,
    required this.leaves,
    required this.child,
  });

  final Animation<double> along;
  final bool leaves;
  final Widget child;

  static const double _way = 36;

  @override
  Widget build(BuildContext context) {
    final forward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return AnimatedBuilder(
      animation: along,
      builder: (context, child) {
        final shown = leaves ? 1 - along.value : along.value;
        return Opacity(
          opacity: shown.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset((leaves ? -1 : 1) * forward * _way * (1 - shown), 0),
            child: child,
          ),
        );
      },
      child: RepaintBoundary(child: child),
    );
  }
}

/// A [SettingsAside] with the button that leaves it over its rows.
class _AsidePage extends StatelessWidget {
  const _AsidePage({
    super.key,
    required this.aside,
    required this.back,
    required this.onBack,
  });

  final SettingsAside aside;
  final FocusNode back;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 20, 6),
          child: Row(
            children: [
              IconButton.filledTonal(
                key: const ValueKey('settings-aside-back'),
                focusNode: back,
                tooltip: desktopTooltip(
                  context,
                  aside.back,
                  DesktopCommand.dismiss,
                ),
                style: barControlStyle(theme.colorScheme),
                onPressed: onBack,
                icon: const AppIcon(Icons.arrow_back),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: DefaultTextStyle.merge(
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: Builder(builder: aside.title),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              MornyeSettingsTheme(
                child: PageColumn(
                  active: true,
                  child: Builder(
                    builder: (context) => CustomScrollView(
                      primary: false,
                      slivers: [
                        const SliverToBoxAdapter(child: SizedBox(height: 8)),
                        ...aside.slivers(context),
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: MediaQuery.paddingOf(context).bottom + 40,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 12,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [surface, surface.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The devices themselves over the picture of their place on a computer. It
/// comes with the tile that grows into the picture, and leaves with it.
class _LiveDevices extends StatelessWidget {
  const _LiveDevices({required this.page, required this.at, this.from});

  final _SettingsPlacePageState page;

  /// Where the open picture is.
  final Rect at;

  /// Where the picture goes while another place is open.
  final Rect? from;

  static final _shown = const OpeningRamp(.82, 1);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([page._opening, page._switching]),
    builder: (context, child) {
      const place = SettingsPlace.devices;
      final share = page._shareOf(place);
      if (page._place != place && share < .02) return const SizedBox.shrink();
      final open = page._opening.value;
      final there = Rect.lerp(from ?? at, at, share)!;
      final tile = open == 1 ? null : page._route.tileRect(place);
      final now = Rect.lerp(tile ?? there.translate(0, 40), there, open)!;
      final shown = _shown.transform(open) * _shown.transform(share);
      return Positioned.fromRect(
        rect: at,
        child: IgnorePointer(
          ignoring: shown < .99,
          child: ExcludeFocus(
            excluding: page._place != place || open < .5,
            child: Opacity(
              opacity: shown.clamp(0.0, 1.0),
              child: Transform(
                alignment: Alignment.center,
                transform:
                    Matrix4.translationValues(
                      now.center.dx - at.center.dx,
                      now.center.dy - at.center.dy,
                      0,
                    )..scaleByDouble(
                      now.width / at.width,
                      now.width / at.width,
                      1,
                      1,
                    ),
                child: child,
              ),
            ),
          ),
        ),
      );
    },
    child: DeskDevicesPicture(
      upright: page._beside != true,
      onFocused: page._beside == true ? null : () => page._scrollTo(0),
      onPair: () => unawaited(openDeskPairing(context, page.ref)),
      onPermissions: (phone) => openDeskPermissions(context, phone.device),
    ),
  );
}
