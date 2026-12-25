import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/place_geometry.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/utils/settings_search_catalog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/error_card.dart' show EmptyState;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';

/// Where a search leads: the row [target] of [part], or the part itself.
typedef SettingsFound = ({SettingsPart part, String? target});

/// Opens a place at a part of it, or at the row a search found.
typedef SettingsPlaceOpener =
    void Function(SettingsPlace place, {SettingsPart? part, String? target});

/// Searches every option of Settings. The field grows out of [from], the
/// button or field that was used.
Future<void> openSettingsSearch(
  BuildContext context, {
  GlobalKey? from,
  required SettingsPlaceOpener onOpen,
}) async {
  final navigator = settingsPlaceNavigator(context);
  final within = navigator.context.findRenderObject();
  final button = from?.currentContext?.findRenderObject();
  final rect = button is RenderBox && button.hasSize && within != null
      ? MatrixUtils.transformRect(
          button.getTransformTo(within),
          Offset.zero & button.size,
        )
      : null;
  final found = await navigator.push(SettingsSearchRoute(from: rect));
  if (found == null || !context.mounted) return;
  onOpen(found.part.place, part: found.part, target: found.target);
}

/// The button that opens the search, in the bar's own tone.
class SettingsSearchButton extends StatelessWidget {
  const SettingsSearchButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppIconButton.filledTonal(
    icon: const AppIcon(Icons.search),
    tooltip: context.l10n.settingsSearchHint,
    style: barControlStyle(Theme.of(context).colorScheme),
    onPressed: onPressed,
  );
}

/// A computer's search field in the corner of Settings, with the keys that
/// open it.
class SettingsSearchField extends StatelessWidget {
  const SettingsSearchField({super.key, required this.onPressed});

  static const double width = 264;
  static const double height = 40;

  /// What a narrow window leaves of [width] beside the profile's button.
  static double widthIn(BuildContext context) =>
      DesktopWindowButtonRoom.searchWidth(context, width: width);

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final keys = desktopCommandShortcuts(DesktopCommand.search).firstOrNull;
    // A narrow window keeps the hint and leaves out the shortcut.
    final room = widthIn(context);
    return Semantics(
      button: true,
      label: context.l10n.settingsSearchHint,
      excludeSemantics: true,
      onTap: onPressed,
      child: SizedBox(
        width: room,
        height: height,
        child: Material(
          color: _fieldColor(context),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            mouseCursor: SystemMouseCursors.text,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  AppIcon(
                    Icons.search,
                    size: 20,
                    color: theme.colorScheme.onSurface,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.l10n.settingsSearchHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: quiet),
                    ),
                  ),
                  if (keys != null && room >= width)
                    Text(
                      desktopShortcutLabel(keys, theme.platform),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: quiet.withValues(alpha: .8),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Color _fieldColor(BuildContext context) => Color.lerp(
  settingsGroupColor(context),
  Theme.of(context).colorScheme.onSurface,
  .04,
)!;

/// The page of the search. It closes with what was found.
class SettingsSearchRoute extends PageRoute<SettingsFound>
    with SteadyStartRoute<SettingsFound> {
  SettingsSearchRoute({this.from});

  /// The button or field that opened it, in the navigator's own room.
  final Rect? from;

  bool get _still => MediaQuery.disableAnimationsOf(navigator!.context);

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration =>
      _still ? Duration.zero : const Duration(milliseconds: 420);
  @override
  Duration get reverseTransitionDuration =>
      _still ? Duration.zero : const Duration(milliseconds: 260);

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 260,
    ratio: 1,
  );

  @override
  Simulation? createSimulation({required bool forward}) => _still
      ? null
      : SpringSimulation(
          MotionPace.spring(_spring),
          controller!.value,
          forward ? 1 : 0,
          0,
          tolerance: const Tolerance(distance: .002, velocity: .02),
          snapToEnd: true,
        );

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: _SearchPage(opening: animation, from: from),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// The rows of one part that match, or the part itself.
class _Found {
  _Found(this.part);

  final SettingsPart part;
  final entries = <SettingsSearchEntry>[];
  bool isPart = false;
  int rank = 9;
}

class _SearchPage extends ConsumerStatefulWidget {
  const _SearchPage({required this.opening, required this.from});

  final Animation<double> opening;
  final Rect? from;

  @override
  ConsumerState<_SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<_SearchPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _typing;
  String _query = '';

  /// Whether the style went to one without places, and the page with it.
  bool _left = false;

  /// The most rows a search shows; more words narrow it down.
  static const int _most = 14;

  /// The most pages whose rows are built for it.
  static const int _mostParts = 6;

  Map<SettingsPart, List<SettingsSearchEntry>>? _entries;
  Object? _entriesOf;

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _typing?.cancel();
    if (value.trim().isEmpty) {
      _show(value);
    } else {
      _typing = Timer(const Duration(milliseconds: 120), () => _show(value));
    }
    // The field's own button changes with the first letter.
    setState(() {});
  }

  void _show(String value) {
    if (!mounted || value.trim() == _query) return;
    setState(() => _query = value.trim());
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _close([SettingsFound? found]) {
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop(found);
    }
  }

  void _clearOrClose() {
    if (_text.text.isEmpty) return _close();
    _text.clear();
    _changed('');
    _focus.requestFocus();
  }

  void _submit(String value) {
    _typing?.cancel();
    _show(value);
    final first = _find(context.l10n).firstOrNull;
    if (first == null || _query.isEmpty) return;
    _close((part: first.part, target: first.entries.firstOrNull?.targetLabel));
  }

  Map<SettingsPart, List<SettingsSearchEntry>> _index(AppLocalizations l10n) {
    final (builtInPlayer, radio) = ref.read(
      settingsProvider.select((s) => (s.usesBuiltInPlayer, s.showsRadioTab)),
    );
    final season = ref.read(holidaySeasonProvider);
    final of = (l10n, builtInPlayer, radio, season);
    if (_entries != null && _entriesOf == of) return _entries!;
    _entriesOf = of;
    return _entries = settingsPartEntries(
      l10n,
      SettingsSearchCatalog(
        l10n,
        androidAudio: Platform.isAndroid,
        builtInPlayer: builtInPlayer,
        showsRadioTab: radio,
        holidaySeason: season,
        mornye: false,
      ),
    );
  }

  /// How well [title] answers: from its start, from a word, from within, or
  /// only by what the row is also called.
  static int _rank(String title, SettingsSearchQuery query) {
    final name = title.toLowerCase();
    final first = query.terms.first;
    if (name.startsWith(first)) return 0;
    if (name.split(_betweenWords).any((word) => word.startsWith(first))) {
      return 1;
    }
    return name.contains(first) ? 2 : 3;
  }

  static final _betweenWords = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  List<_Found> _find(AppLocalizations l10n) {
    final index = _index(l10n);
    final parts = [
      for (final place in SettingsPlace.values)
        ...settingsPlaceParts(ref, place),
    ];
    if (_query.isEmpty) return _mostChanged(l10n, index, parts);
    final query = SettingsSearchQuery(_query);
    final hits = <({int rank, SettingsPart part, SettingsSearchEntry? entry})>[
      for (final part in parts) ...[
        if (query.matches(
          SettingsSearchQuery.normalize([
            part.title(l10n),
            part.place.title(l10n),
            ...settingsPartKeywords(part),
          ]),
        ))
          (
            rank: math.min(
              _rank(part.title(l10n), query),
              _rank(part.place.title(l10n), query),
            ),
            part: part,
            entry: null,
          ),
        for (final entry in index[part] ?? const <SettingsSearchEntry>[])
          if (entry.matches(query))
            (rank: _rank(entry.title, query), part: part, entry: entry),
      ],
    ];
    // One letter is in every row, so it only finds words that start with it.
    final loosest = query.terms.first.length < 2 ? 1 : 3;
    final found = <SettingsPart, _Found>{};
    var rows = 0;
    for (var rank = 0; rank <= loosest; rank++) {
      for (final hit in hits) {
        if (hit.rank != rank || rows == _most) continue;
        final part = found.putIfAbsent(
          hit.part,
          () => _Found(hit.part)..rank = rank,
        );
        final entry = hit.entry;
        if (entry == null) {
          part.isPart = true;
        } else if (part.entries.any(
          (other) => other.targetLabel == entry.targetLabel,
        )) {
          continue;
        } else {
          part.entries.add(entry);
        }
        rows++;
      }
    }
    return found.values.toList();
  }

  /// What people come to Settings for, before a word is typed.
  static List<_Found> _mostChanged(
    AppLocalizations l10n,
    Map<SettingsPart, List<SettingsSearchEntry>> index,
    List<SettingsPart> parts,
  ) => [
    for (final (part, label) in [
      (SettingsPart.theme, l10n.sectionTheme),
      (SettingsPart.sound, l10n.equalizerTitle),
      (SettingsPart.quality, l10n.downloadAskBeforeDownload),
      (SettingsPart.reading, l10n.lyricsTextSize),
      (SettingsPart.storage, l10n.cacheClearAll),
    ])
      if (parts.contains(part))
        for (final entry in index[part] ?? const <SettingsSearchEntry>[])
          if (entry.targetLabel == label) _Found(part)..entries.add(entry),
  ];

  Rect _fieldIn(Size size, EdgeInsets padding, double room) {
    final from = widget.from;
    if (isDesktopPlatform) {
      if (from != null) return from;
      return Rect.fromLTWH(
        size.width - room - SettingsSearchField.width,
        padding.top + 16,
        SettingsSearchField.width,
        SettingsSearchField.height,
      );
    }
    const height = 54.0;
    final top = padding.top + (PlaceHead.bar - height) / 2;
    if (settingsPlaceBeside(context)) {
      final width = math.min(760.0, size.width - 48);
      return Rect.fromLTWH((size.width - width) / 2, top, width, height);
    }
    final margin = placeMargin(phone: materialPhoneLayout(context));
    return Rect.fromLTWH(margin, top, size.width - margin * 2, height);
  }

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      if (!_left) leaveSettingsPlaces(ModalRoute.of(context)!);
      _left = true;
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }
    _left = false;
    ref.watch(
      settingsProvider.select((s) => (s.usesBuiltInPlayer, s.showsRadioTab)),
    );
    final l10n = context.l10n;
    final surface = Theme.of(context).colorScheme.surface;
    final padding = MediaQuery.paddingOf(context);
    final found = _find(l10n);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final field = _fieldIn(
              size,
              padding,
              math.max(24, DesktopWindowButtonRoom.trailingOf(context) + 12),
            );
            final top = isDesktopPlatform
                ? math.max(96.0, field.bottom + 20)
                : field.bottom + 8;
            final side = settingsPlaceBeside(context)
                ? math.max(0.0, (size.width - 792) / 2)
                : placeMargin(phone: materialPhoneLayout(context)) - 16;
            return Stack(
              fit: StackFit.expand,
              children: [
                FadeTransition(
                  opacity: widget.opening.drive(const _From(0, .6)),
                  child: ColoredBox(color: surface),
                ),
                FadeTransition(
                  opacity: widget.opening.drive(const _From(.4, 1)),
                  child: MornyeSettingsTheme(child: _results(found, top, side)),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: top + 6,
                  child: IgnorePointer(
                    child: FadeTransition(
                      opacity: widget.opening.drive(const _From(0, .6)),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0, 1 - 14 / (top + 6), 1],
                            colors: [
                              surface,
                              surface,
                              surface.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: widget.opening,
                  builder: (context, child) => Positioned.fromRect(
                    rect: Rect.lerp(
                      widget.from ?? field,
                      field,
                      widget.opening.value,
                    )!,
                    child: child!,
                  ),
                  child: _field(context),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _field(BuildContext context) {
    final theme = Theme.of(context);
    final computer = isDesktopPlatform;
    final style = computer
        ? theme.textTheme.bodyMedium
        : theme.textTheme.bodyLarge?.copyWith(fontSize: 17);
    return Material(
      color: _fieldColor(context),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      // A button that still grows has no room for the row yet.
      child: LayoutBuilder(
        builder: (context, constraints) => OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          maxWidth: math.max(constraints.maxWidth, 180),
          child: Row(
            children: [
              SizedBox(width: computer ? 14 : 13),
              AppIcon(
                Icons.search,
                size: computer ? 20 : 22,
                color: theme.colorScheme.onSurface,
              ),
              SizedBox(width: computer ? 8 : 12),
              Expanded(
                child: FadeTransition(
                  opacity: widget.opening.drive(const _From(.3, .8)),
                  child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    autofocus: true,
                    onChanged: _changed,
                    onSubmitted: _submit,
                    textInputAction: TextInputAction.search,
                    autocorrect: false,
                    style: style,
                    decoration: InputDecoration(
                      isCollapsed: true,
                      contentPadding: EdgeInsets.zero,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: context.l10n.settingsSearchHint,
                      hintStyle: style?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
              FadeTransition(
                opacity: widget.opening.drive(const _From(.5, 1)),
                child: AppIconButton(
                  icon: AppIcon(Icons.close, size: computer ? 18 : 22),
                  tooltip: _text.text.isEmpty
                      ? MaterialLocalizations.of(context).closeButtonTooltip
                      : context.l10n.dialogClear,
                  onPressed: _clearOrClose,
                ),
              ),
              SizedBox(width: computer ? 0 : 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _results(List<_Found> found, double top, double side) {
    final l10n = context.l10n;
    final view = MediaQuery.of(context);
    var built = 0;
    return CustomScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: top)),
        if (found.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(top: isDesktopPlatform ? 40 : 24),
              child: EmptyState(
                icon: Icons.search,
                title: l10n.settingsSearchNoResults(_query),
              ),
            ),
          )
        else ...[
          if (_query.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side + 22, 8, side + 22, 0),
              sliver: SliverToBoxAdapter(
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.settingsSearchMostChanged,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          for (final result in found)
            SliverPadding(
              key: ValueKey(result.part),
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: _FoundPart(
                found: result,
                lift:
                    _liftedParts.contains(result.part) && built++ < _mostParts,
                onOpen: (target) => _close((part: result.part, target: target)),
              ),
            ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(
            height: math.max(view.padding.bottom, view.viewInsets.bottom) + 32,
          ),
        ),
      ],
    );
  }
}

/// 0 up to [from] and 1 past [to].
class _From extends Animatable<double> {
  const _From(this.from, this.to);

  final double from;
  final double to;

  @override
  double transform(double t) => ((t - from) / (to - from)).clamp(0.0, 1.0);
}

/// The parts whose pages only read settings. The others look at the network,
/// the disk or the servers as they open, so a search links to their rows.
final _liftedParts = SettingsPart.values.toSet().difference(const {
  SettingsPart.network,
  SettingsPart.devices,
  SettingsPart.extensions,
  SettingsPart.storage,
  SettingsPart.about,
});

/// What a search found in one part: the rows themselves, with their switches
/// and sliders, and a link for a row that cannot leave its page.
class _FoundPart extends StatefulWidget {
  const _FoundPart({
    required this.found,
    required this.lift,
    required this.onOpen,
  });

  final _Found found;
  final bool lift;
  final ValueChanged<String?> onOpen;

  @override
  State<_FoundPart> createState() => _FoundPartState();
}

class _FoundPartState extends State<_FoundPart>
    with SingleTickerProviderStateMixin {
  final _rows = SettingsFoundRows();
  late final _entrance = AnimationController(
    vsync: this,
    upperBound: SettingsRowEntrance.seconds,
    duration: MotionPace.duration(const Duration(milliseconds: 900)),
  );

  /// Whether the page has told which rows it has.
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      MediaQuery.disableAnimationsOf(context)
          ? _entrance.value = _entrance.upperBound
          : unawaited(_entrance.forward());
      setState(() => _asked = true);
    });
  }

  @override
  void dispose() {
    _entrance.dispose();
    _rows.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final found = widget.found;
    final part = found.part;
    final place = part.place.title(l10n);
    // A place with a single part, or one named after it, goes by its own
    // name.
    final alone = part.place.parts.length == 1 || part.title(l10n) == place;
    final name = alone ? place : part.title(l10n);
    final labels = {for (final entry in found.entries) entry.targetLabel};
    return SettingsPartScope(
      entrance: _entrance,
      child: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: _FoundIn(
              title: alone ? place : '$place · $name',
              onTap: () => widget.onOpen(null),
            ),
          ),
          if (widget.lift && labels.isNotEmpty)
            SettingsPartScope(
              entrance: _entrance,
              only: labels,
              found: _rows,
              onRow: widget.onOpen,
              child: PageColumn(active: true, child: settingsPartSliver(part)),
            ),
          if (_asked || !widget.lift)
            PageColumn(
              active: true,
              child: ListenableBuilder(
                listenable: _rows,
                builder: (context, _) {
                  final links = [
                    if (found.isPart && found.entries.isEmpty)
                      SettingsItem(
                        icon: part.place.icon,
                        title: name,
                        subtitle: alone ? null : place,
                        onTap: () => widget.onOpen(null),
                      ),
                    for (final entry in found.entries)
                      if (!widget.lift || !_rows.contains(entry.targetLabel))
                        SettingsItem(
                          icon: entry.icon,
                          title: entry.title,
                          subtitle: entry.subtitle,
                          onTap: () => widget.onOpen(entry.targetLabel),
                        ),
                  ];
                  return SliverToBoxAdapter(
                    child: links.isEmpty
                        ? const SizedBox.shrink()
                        : SettingsGroup(connected: true, children: links),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// The part that has the rows under it, and the way there.
class _FoundIn extends StatelessWidget {
  const _FoundIn({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return SettingsRowEntrance.of(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 4, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  AppIcon(Icons.chevron_right, size: 18, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
