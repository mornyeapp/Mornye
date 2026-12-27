import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/download_from/last_quality.dart';
import 'package:mornye/widgets/download_service_picker.dart'
    show qualityOptionDisplay;
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';

part 'download_from_lines.dart';
part 'download_from_sources.dart';

double _part(double t, double from, double to) =>
    ((t - from) / (to - from)).clamp(0.0, 1.0);

/// Asks how good a song is downloaded, and from which extension. The song's
/// cover comes out of its row; one tap on a quality downloads.
class DownloadFromSheet extends ConsumerStatefulWidget {
  const DownloadFromSheet({
    super.key,
    required this.title,
    this.artist,
    this.covers = const [],
    this.recommended,
    this.lifted,
    this.wide = false,
    required this.onPicked,
  });

  final String title;
  final String? artist;

  /// The song's cover, or up to three of the songs, the front one first.
  /// The sheet takes its colour from it.
  final List<String> covers;

  /// The extension the caller would take the song from.
  final String? recommended;

  /// The cover of the row this opened on.
  final LiftedCover? lifted;

  /// Whether the cover stands beside the qualities.
  final bool wide;

  /// Told at the tap; the sheet closes once the line has shown it.
  final void Function(String quality, String service) onPicked;

  /// Runs [onSelect] once the sheet is on its way out, and is true then. With
  /// [lifts] the cover comes out of the row [context] opens this for. It is
  /// the next page of [flow], or of a menu that waits for one.
  static Future<bool> show(
    BuildContext context, {
    SheetFlow? flow,
    required String title,
    String? artist,
    List<String> covers = const [],
    String? recommended,
    bool lifts = true,
    required void Function(String quality, String service) onSelect,
  }) async {
    (String, String)? picked;
    DownloadFromSheet sheet({LiftedCover? lifted, bool wide = false}) =>
        DownloadFromSheet(
          title: title,
          artist: artist,
          covers: covers,
          recommended: recommended,
          lifted: lifted,
          wide: wide,
          onPicked: (quality, service) => picked = (quality, service),
        );
    if (flow != null) {
      await flow.step<void>((_) => sheet()).ask();
    } else if (SheetPagesController.takeOver<void>((_) => sheet())
        case final page?) {
      await page;
    } else {
      final wide = MediaQuery.sizeOf(context).width >= 700;
      await _open(
        context,
        sheet(
          lifted: lifts && covers.length < 2
              ? LiftedCover.ofRow(context)
              : null,
          wide: wide,
        ),
      );
    }
    if (picked case (final quality, final service)) {
      onSelect(quality, service);
      return true;
    }
    return false;
  }

  static Future<void> _open(
    BuildContext context,
    DownloadFromSheet sheet,
  ) async {
    if (!sheet.wide) {
      await showAppModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        showDragHandle: false,
        // The sheet has the cover's colour.
        backgroundColor: Colors.transparent,
        keepBackgroundColor: true,
        sizesItself: true,
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        builder: (_) => sheet,
      );
    } else {
      await showAppDialog<void>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          constraints: BoxConstraints(maxWidth: isDesktopPlatform ? 660 : 720),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
          ),
          child: sheet,
        ),
      );
    }
  }

  @override
  ConsumerState<DownloadFromSheet> createState() => _SheetState();
}

class _SheetState extends ConsumerState<DownloadFromSheet>
    with TickerProviderStateMixin {
  late final _flight = AnimationController(
    vsync: this,
    value: widget.lifted == null ? 1 : 0,
  );
  late final _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );
  final _coverKey = GlobalKey();
  ModalRoute<Object?>? _route;
  bool _still = false;

  /// Whether it is the next page of another sheet, which moves it in.
  bool _inner = false;
  String? _chosen;

  /// Which way the last choice went: 1 towards the end.
  int _way = 1;

  /// The line that was picked, while the sheet says so.
  String? _picked;

  /// What was remembered until then: the marked line keeps its colour while
  /// the picked one fills.
  Map<String, String>? _remembered;
  Timer? _closes;

  /// Why an extension could not be added, by its id.
  final _failures = <String, String>{};

  List<Extension> get _sources =>
      ref.read(extensionProvider).downloadProviders();

  /// The extension a download takes on its own, null without any.
  String? get _usual {
    final id = resolveEffectiveDownloadService(
      ref.read(settingsProvider).defaultService,
      ref.read(extensionProvider),
      recommendedService: widget.recommended,
    );
    return id.isEmpty ? null : id;
  }

  bool _silent(String? id) =>
      ref.read(extensionProvider).healthStatuses[id]?.status == 'offline';

  /// The extension the sheet opens on: [_usual], or the next one while the
  /// service of that is known to be down. It never moves on its own later,
  /// when a thumb may be on its way.
  String? get _first {
    final usual = _usual;
    if (!_silent(usual)) return usual;
    return _sources.where((e) => !_silent(e.id)).firstOrNull?.id ?? usual;
  }

  @override
  void initState() {
    super.initState();
    _chosen = _first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sources = _sources;
      sources.forEach(_ask);
      if (sources.isEmpty) {
        // The repositories are read once their page opens, or here.
        unawaited(ref.read(repoProvider.notifier).initializeToDefaultPaths());
      }
      // Without a flight the row keeps its cover.
      if (_still || _inner) {
        _flight.value = 1;
        _enter.value = 1;
        widget.lifted?.landed();
        return;
      }
      widget.lifted?.takeAway();
      unawaited(_enter.forward());
      final motion = AppMotion.surfaceEntrance(context);
      unawaited(
        _flight
            .animateTo(
              1,
              duration: motion?.duration ?? const Duration(milliseconds: 460),
              curve: motion?.curve ?? Curves.easeInOutCubicEmphasized,
            )
            .then((_) => widget.lifted?.landed()),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = !MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    _inner = SheetPageScope.innerOf(context) != null;
    if (_inner) _enter.value = 1;
    _route ??= ModalRoute.of(context)
      ?..animation?.addStatusListener(_routeChanged);
  }

  /// The cover goes home as the sheet leaves.
  void _routeChanged(AnimationStatus status) {
    final lifted = widget.lifted;
    if (status == AnimationStatus.dismissed) lifted?.putBack();
    if (status != AnimationStatus.reverse || !mounted || lifted == null) return;
    lifted.landed();
    if (_still) return;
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
    _closes?.cancel();
    _route?.animation?.removeStatusListener(_routeChanged);
    _flight.dispose();
    _enter.dispose();
    widget.lifted?.dispose();
    super.dispose();
  }

  Rect? get _coverRect {
    final box = _coverKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  /// Asks the service of [extension] whether it answers.
  void _ask(Extension extension) {
    if (!extension.hasServiceHealth) return;
    unawaited(
      ref.read(extensionProvider.notifier).checkExtensionHealth(extension.id),
    );
  }

  void _choose(int index) {
    final sources = _sources;
    if (_picked != null || index < 0 || index >= sources.length) return;
    final before = sources.indexWhere((e) => e.id == _chosen);
    if (index == before) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _way = index > before ? 1 : -1;
      _chosen = sources[index].id;
    });
    _ask(sources[index]);
  }

  /// Downloads [quality], or the saved one from an extension that offers no
  /// choice. The line says so before the sheet closes.
  void _pick(String quality) {
    if (_picked != null) return;
    unawaited(HapticFeedback.lightImpact());
    final service = _chosen!;
    _remembered = ref.read(lastQualityProvider);
    if (quality.isNotEmpty) {
      ref.read(lastQualityProvider.notifier).remember(service, quality);
    }
    widget.onPicked(
      quality.isEmpty ? ref.read(settingsProvider).audioQuality : quality,
      service,
    );
    setState(() => _picked = quality);
    if (_still) return _close();
    _closes = Timer(const Duration(milliseconds: 520), _close);
  }

  void _close() {
    final route = _route;
    if (route == null || !route.isActive) return;
    if (_inner) return SheetFlow.answer(context);
    route.isCurrent
        ? Navigator.pop(context)
        : Navigator.of(context).removeRoute(route);
  }

  Future<void> _get(ShelfItem item) async {
    unawaited(HapticFeedback.lightImpact());
    if (item.off) {
      return ref
          .read(extensionProvider.notifier)
          .setExtensionEnabled(item.id, true);
    }
    setState(() => _failures.remove(item.id));
    final added = await ref
        .read(repoProvider.notifier)
        .installExtensionToDefaultPaths(item.offer!.id);
    if (added || !mounted) return;
    final reason =
        ref.read(repoProvider).error ?? ref.read(extensionProvider).error;
    setState(
      () => _failures[item.id] = reason == null || reason.trim().isEmpty
          ? context.l10n.snackbarFailedToInstallNamed(item.name)
          : context.friendlyError(reason),
    );
  }

  /// Leaves for the page of all extensions.
  void _browse() {
    final navigator = Navigator.of(context);
    if (ref.read(settingsProvider).showExtensionStore &&
        ShellNavigationService.requestTab(ShellTab.repository)) {
      return navigator.popUntil((route) => route.isFirst);
    }
    navigator.pop();
    unawaited(
      openSettingsPart(
        navigator.context,
        SettingsPart.extensions,
        page: (_) => const ExtensionsPage(),
      ),
    );
  }

  /// What the list says: the qualities of [source], or what could be one.
  List<_Line> _lines(BuildContext context, Extension? source) {
    final l10n = context.l10n;
    if (source != null) {
      final options = [
        for (final quality in source.qualityOptions)
          (quality.id, qualityOptionDisplay(context, quality)),
      ];
      int at(String? id) => options.indexWhere((option) => option.$1 == id);
      final remembered = ref.watch(lastQualityProvider);
      final last = at((_remembered ?? remembered)[source.id]);
      final strong = last >= 0
          ? last
          : math.max(
              0,
              at(ref.watch(settingsProvider.select((s) => s.audioQuality))),
            );
      return [
        for (final (index, (id, shown)) in options.indexed)
          _Line(
            id: id,
            title: shown.label,
            words: shown.description,
            icon: Icons.arrow_downward_rounded,
            strong: index == strong,
            onTap: () => _pick(id),
          ),
        if (options.isEmpty)
          _Line(
            id: '',
            title: l10n.dialogDownload,
            words: l10n.downloadNoQualityChoices,
            icon: Icons.arrow_downward_rounded,
            strong: true,
            onTap: () => _pick(''),
          ),
      ];
    }
    final offers = [
      for (final item in ref.watch(shelfItemsProvider))
        if (item.brings(ExtensionAbility.songs) &&
            !item.troubled &&
            (item.off ||
                !item.installed && !(item.offer?.requiresNewerApp ?? true)))
          item,
    ]..sort((a, b) => (b.off ? 1 : 0) - (a.off ? 1 : 0));
    if (offers.isEmpty) {
      return [
        _Line(
          id: 'add',
          title: l10n.downloadFromAdd,
          words: l10n.shelfSongsLine,
          icon: Icons.add_rounded,
          strong: true,
          onTap: _browse,
        ),
      ];
    }
    return [
      for (final item in offers.take(3))
        _Line(
          id: item.id,
          title: item.name,
          words:
              _failures[item.id] ??
              (item.off ? l10n.shelfSwitchedOff : item.summary(l10n)),
          failed: _failures.containsKey(item.id),
          source: item.key,
          icon: Icons.add_rounded,
          busy: item.busy,
          onTap: () => unawaited(_get(item)),
        ),
      _Line(
        id: 'all',
        title: l10n.downloadFromAll,
        icon: Icons.arrow_forward_rounded,
        onTap: _browse,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => _inner
      ? _content(context)
      : PlayerArtworkTheme(
          artUri: widget.covers.firstOrNull,
          child: Builder(
            builder: (context) {
              final ground = Theme.of(context).colorScheme.surfaceContainerLow;
              final sheet = Material(
                color: ground,
                borderRadius: _card
                    ? null
                    : const BorderRadius.vertical(top: Radius.circular(32)),
                clipBehavior: Clip.antiAlias,
                child: _content(context),
              );
              if (_card) return sheet;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // Under the edge of the screen, for when it springs up.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -48,
                    height: 49,
                    child: ColoredBox(color: ground),
                  ),
                  sheet,
                ],
              );
            },
          ),
        );

  /// Whether it floats, instead of standing on the edge of the screen.
  bool get _card => widget.wide || isDesktopPlatform;

  Widget _content(BuildContext context) {
    ref.watch(
      extensionProvider.select((s) => (s.extensions, s.providerPriority)),
    );
    final l10n = context.l10n;
    final health = ref.watch(
      extensionProvider.select((state) => state.healthStatuses),
    );
    final sources = _sources;
    // One that was added or taken away meanwhile.
    if (!sources.any((e) => e.id == _chosen)) _chosen = _first;
    final source = sources.where((e) => e.id == _chosen).firstOrNull;
    final index = source == null ? 0 : sources.indexOf(source);
    final silent = source != null && _silent(source.id);
    final note = source == null
        ? l10n.downloadFromAddFirst
        : silent
        ? l10n.downloadFromSilent(source.displayName)
        : l10n.downloadFromNamed(source.displayName);
    final lines = _Lines(
      lines: _lines(context, source),
      enter: _enter,
      way: _way,
      picked: _picked,
      still: _still,
      dense: isDesktopPlatform,
    );
    final from = sources.length < 2
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: widget.wide
                ? const EdgeInsets.only(bottom: 12)
                : const EdgeInsets.only(top: 12),
            child: _Sources(
              sources: sources,
              chosen: index,
              answers: (e) => health[e.id]?.status,
              enter: _enter,
              still: _still,
              onChosen: _choose,
            ),
          );
    final choices = _still
        ? from
        : AnimatedSize(
            duration: const Duration(milliseconds: 460),
            curve: Curves.easeInOutCubicEmphasized,
            alignment: Alignment.topCenter,
            child: from,
          );
    // A card is as tall as its longest list, so that nothing moves away from
    // under the pointer. A sheet grows at its top, above the extensions.
    final longest = !widget.wide || sources.length < 2
        ? null
        : sources.reduce(
            (a, b) => b.qualityOptions.length > a.qualityOptions.length ? b : a,
          );
    final list = Flexible(
      child: SingleChildScrollView(
        child: Stack(
          children: [
            if (longest != null)
              Visibility(
                visible: false,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                child: ExcludeFocus(
                  child: _Lines(
                    lines: _lines(context, longest),
                    enter: kAlwaysCompleteAnimation,
                    way: 1,
                    picked: null,
                    holdsRoom: true,
                    still: true,
                    dense: isDesktopPlatform,
                  ),
                ),
              ),
            lines,
          ],
        ),
      ),
    );
    final choice = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: widget.wide ? [choices, list] : [list, choices],
    );
    final Widget body;
    if (_inner) {
      body = SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSheetHandle(),
            SheetPageHeader(
              // The choice below names the extension where there are several.
              title: sources.length < 2 && !silent ? note : l10n.downloadFrom,
              subtitle: widget.title,
              warning: silent ? note : null,
              trailing: _smallCover(context),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: choice,
              ),
            ),
          ],
        ),
      );
    } else if (widget.wide) {
      body = Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            SizedBox(
              width: 216,
              child: SingleChildScrollView(
                child: _header(context, note, silent: silent),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(child: choice),
          ],
        ),
      );
    } else {
      body = SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_card) const AppSheetHandle(),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                24,
                _card ? 24 : 8,
                24,
                18,
              ),
              child: _header(context, note, silent: silent),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: choice,
              ),
            ),
          ],
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _choose(index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _choose(index + 1),
      },
      child: Focus(autofocus: isDesktopPlatform, child: body),
    );
  }

  /// The cover of a page, where the menu before it shows none of its own.
  Widget? _smallCover(BuildContext context) {
    final scope = SheetPageScope.innerOf(context);
    if (widget.covers.isEmpty ||
        scope == null ||
        scope.endInset > 0 ||
        SheetPageFrame.of(context) == SheetPageForm.panel) {
      return null;
    }
    const size = 48.0;
    return SizedBox.square(
      dimension: size,
      child: widget.covers.length > 1
          ? _Fan(covers: widget.covers, open: _enter)
          : ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _Cover(widget.covers.first, size: size),
            ),
    );
  }

  Widget _header(BuildContext context, String note, {required bool silent}) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final wide = widget.wide;
    final align = wide ? TextAlign.center : TextAlign.start;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: wide
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: theme.textTheme.titleLarge,
          ),
        ),
        if (widget.artist case final artist? when artist.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: theme.textTheme.bodyLarge?.copyWith(color: quiet),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: const Interval(.4, 1),
            switchOutCurve: const Interval(.4, 1),
            layoutBuilder: (current, before) => Stack(
              alignment: wide
                  ? Alignment.center
                  : AlignmentDirectional.centerStart,
              children: [...before, ?current],
            ),
            child: Text(
              note,
              key: ValueKey(note),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13.5,
                color: silent ? theme.colorScheme.error : quiet,
              ),
            ),
          ),
        ),
      ],
    );
    // A phone on its side has less room above the words.
    final size = wide
        ? (MediaQuery.sizeOf(context).height - 210).clamp(96.0, 216.0)
        : 84.0;
    final cover = SizedBox.square(
      key: _coverKey,
      dimension: size,
      child: widget.covers.length > 1
          ? _Fan(covers: widget.covers, open: _enter)
          : CoverFlight(
              flight: _flight,
              source: widget.lifted,
              to: () => _coverRect,
              corner: wide ? 24 / 216 : 16 / 84,
              size: size,
              child: _Cover(
                widget.covers.firstOrNull,
                size: size,
                row: widget.lifted,
              ),
            ),
    );
    return wide
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [cover, const SizedBox(height: 16), words],
          )
        : Row(
            children: [
              cover,
              const SizedBox(width: 18),
              Expanded(child: words),
            ],
          );
  }
}

/// Up to three covers behind each other. They open out of one pile.
class _Fan extends StatelessWidget {
  const _Fan({required this.covers, required this.open});

  final List<String> covers;
  final Animation<double> open;

  @override
  Widget build(BuildContext context) {
    final pictures = [
      for (final cover in covers.take(3))
        ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: SizedBox.square(dimension: 66, child: _Cover(cover, size: 66)),
        ),
    ];
    return FittedBox(
      child: SizedBox.square(
        dimension: 84,
        child: AnimatedBuilder(
          animation: open,
          builder: (context, _) {
            final t = Curves.easeOutBack.transform(_part(open.value, .1, .75));
            return Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                for (var i = pictures.length - 1; i >= 0; i--)
                  Transform.translate(
                    offset: Offset(const [0.0, 10.0, -10.0][i] * t, 0),
                    child: Transform.rotate(
                      angle: const [0.0, .16, -.16][i] * t,
                      child: pictures[i],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A cover, over the picture of its row until it is ready.
class _Cover extends StatelessWidget {
  const _Cover(this.art, {required this.size, this.row});

  final String? art;
  final double size;
  final LiftedCover? row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final decode = CachedCoverImage.cacheExtentForLogicalSize(context, size);
    // The note says that there is no cover, not that one is on its way.
    Widget ground({required bool none}) => switch (row?.image) {
      final picture? => RawImage(image: picture, fit: BoxFit.cover),
      null => ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: !none
            ? null
            : Center(
                child: AppIcon(
                  Icons.music_note,
                  size: size * .4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
    };
    return SizedBox.expand(
      child: (art ?? '').isEmpty
          ? ground(none: true)
          : LocalOrNetworkCoverImage(
              url: art!,
              localCacheWidth: decode,
              networkCacheWidth: decode,
              fadeInDuration: Duration.zero,
              placeholder: (_) => ground(none: false),
              unavailable: (_) => ground(none: true),
            ),
    );
  }
}
