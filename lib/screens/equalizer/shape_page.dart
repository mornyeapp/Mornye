part of '../equalizer_screen.dart';

enum _SoundAction { save, import, export, exportFilters, reset }

typedef _ShapePageSettings = ({
  bool enabled,

  /// 0 for parametric filters.
  int bands,
  bool autoHeadroom,
  bool limiter,
  bool compressor,
  EqualizerStorageError? error,
});

/// What the whole page depends on. Pulling a band changes none of it, so a
/// drag rebuilds the shape alone.
final _shapePageSettings = equalizerProvider.select<_ShapePageSettings>(
  (state) => (
    enabled: state.settings.enabled,
    bands: state.settings.parametric ? 0 : state.settings.gains.length,
    autoHeadroom: state.settings.autoHeadroom,
    limiter: state.settings.limiter,
    compressor: state.settings.compressor,
    error: state.error,
  ),
);

/// The preset that plays, if any, and the listener's own ones.
final _presetsShown = Provider(
  (ref) => (
    worn: ref.watch(_selectedEqualizerPresetProvider),
    saved: ref.watch(equalizerProvider.select((state) => state.presets)),
  ),
);

/// The Equalizer page of the refreshed Material look: the sound is one shape
/// that is pulled by hand, over its presets and finer settings.
class _ShapePage extends ConsumerStatefulWidget {
  const _ShapePage({
    required this.busy,
    required this.onSave,
    required this.onImport,
    required this.onExport,
    required this.onExportFilters,
    required this.onReset,
  });

  final bool busy;
  final Future<void> Function() onSave, onReset;
  final VoidCallback onImport, onExport, onExportFilters;

  @override
  ConsumerState<_ShapePage> createState() => _ShapePageState();
}

class _ShapePageState extends ConsumerState<_ShapePage> {
  /// The pane's width from which the presets stand beside the shape.
  static const double _sideBySide = 720;

  /// The widest the page grows on a large window.
  static const double _widest = 1400;

  /// What a phone has above the shape and below it, down to the presets.
  static const double _aroundStage = 462;

  final _held = ValueNotifier<double?>(null);
  final _stage = GlobalKey();
  int _filter = 0;
  bool _comparing = false;

  /// Whether the sound without the equalizer stands behind the shape.
  bool _showsWithout = true;
  static const _showsWithoutKey = 'equalizer_shows_without';

  /// Shows how the headphones just chosen sound by themselves.
  bool _revealing = false;
  Timer? _reveal;

  /// The last sound made by hand, kept while presets are tried.
  EqualizerSettings? _hand;

  late final EqualizerController _notifier = ref.read(
    equalizerProvider.notifier,
  );

  EqualizerSettings get _settings => ref.read(equalizerProvider).settings;

  @override
  void initState() {
    super.initState();
    unawaited(
      SharedPreferences.getInstance().then((memory) {
        final shows = memory.getBool(_showsWithoutKey) ?? true;
        if (mounted && !shows) setState(() => _showsWithout = false);
      }),
    );
    // Only a copy that is here already, so opening the page asks nothing of
    // the network.
    if (ref.read(autoEqDirectoryProvider).loaded == null) {
      unawaited(
        ref.read(autoEqDirectoryProvider).kept().then((index) {
          if (mounted && index != null) setState(() {});
        }),
      );
    }
  }

  @override
  void dispose() {
    _reveal?.cancel();
    if (_comparing) {
      final notifier = _notifier;
      // A provider must not change while the page is taken down.
      scheduleMicrotask(() => notifier.compare(false));
    }
    _held.dispose();
    super.dispose();
  }

  void _say(String message) => showAppSnackBar(context, content: Text(message));

  void _compare(bool comparing) {
    if (_comparing == comparing) return;
    HapticFeedback.selectionClick();
    setState(() => _comparing = comparing);
    _notifier.compare(comparing);
  }

  void _showWithout(bool shows) {
    HapticFeedback.selectionClick();
    setState(() => _showsWithout = shows);
    unawaited(
      SharedPreferences.getInstance().then(
        (memory) => memory.setBool(_showsWithoutKey, shows),
      ),
    );
  }

  void _wear(EqualizerPreset preset) {
    HapticFeedback.selectionClick();
    _notifier.update(_wornBy(_settings, preset).copyWith(enabled: true));
  }

  /// A tap on the listener's own sound brings it back, or saves it while it
  /// is the one that plays.
  void _tapHand(BuildContext context, bool plays) {
    if (plays) {
      // From the presets' sheet its name is asked there.
      unawaited(
        SheetPageScope.isIn(context)
            ? continueInSheet(context, widget.onSave)
            : widget.onSave(),
      );
      return;
    }
    if (_hand case final hand?) {
      HapticFeedback.selectionClick();
      _notifier.update(_settings.withToneOf(hand).copyWith(enabled: true));
    }
  }

  void _showBands(int count) {
    final settings = _settings;
    if (count == 0) {
      _notifier.update(settings.copyWith(parametric: true));
    } else {
      _notifier.update(
        settings.withBandCount(count).copyWith(parametric: false),
      );
    }
  }

  Future<void> _openHeadphones() async {
    final l10n = context.l10n;
    final chosen = await _askHeadphones(context, ref);
    if (!mounted || chosen == null) return;
    _reveal?.cancel();
    setState(() => _revealing = true);
    _reveal = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() => _revealing = false);
      _say(l10n.headphonesEvenedFor(chosen.model));
    });
  }

  void _openOutputs() => unawaited(
    showPagedBottomSheet<void>(
      context: context,
      title: context.l10n.equalizerOutputs,
      maxHeightFactor: .85,
      builder: (_) => const _OutputsSheet(),
    ),
  );

  void _openPresets() => unawaited(
    showPagedBottomSheet<void>(
      context: context,
      title: context.l10n.equalizerPresets,
      maxHeightFactor: .85,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: _presetsIn((tiles) => _PresetGrid(tiles: tiles)),
      ),
    ),
  );

  Future<void> _delete(BuildContext context, EqualizerPreset preset) async {
    final delete = await showAppConfirmDialog(
      context,
      title: context.l10n.equalizerDeletePresetTitle(preset.name),
      confirmLabel: context.l10n.dialogDelete,
      destructive: true,
    );
    if (delete) _notifier.deletePreset(preset.name);
  }

  Future<void> _act(_SoundAction action) async {
    switch (action) {
      case _SoundAction.save:
        await widget.onSave();
      case _SoundAction.import:
        widget.onImport();
      case _SoundAction.export:
        widget.onExport();
      case _SoundAction.exportFilters:
        widget.onExportFilters();
      case _SoundAction.reset:
        await widget.onReset();
    }
  }

  /// The listener's own sound, their presets, then the app's.
  Widget _presetsIn(
    Widget Function(List<_PresetTile> tiles) builder, {
    bool deletable = true,
  }) => Consumer(
    builder: (context, ref, _) {
      final (:worn, :saved) = ref.watch(_presetsShown);
      if (worn == null) _hand = _settings;
      return builder([
        if (_hand case final hand?)
          _PresetTile(
            key: const ValueKey('equalizer-hand'),
            name: context.l10n.equalizerCustom,
            settings: worn == null ? null : hand,
            selected: worn == null,
            onTap: () => _tapHand(
              context,
              ref.read(_selectedEqualizerPresetProvider) == null,
            ),
          ),
        for (final preset in [...saved, ...EqualizerPreset.builtIn])
          _PresetTile(
            key: ValueKey('equalizer-preset-${preset.name}'),
            name: preset.name,
            settings: preset.settings,
            selected: identical(preset, worn),
            onTap: () => _wear(preset),
            onDelete: deletable && saved.contains(preset)
                ? () => _delete(context, preset)
                : null,
          ),
      ]);
    },
  );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(_shapePageSettings);
    final artist = ref.watch(
      currentMediaItemProvider.select((item) => item.value?.artist),
    );
    // A sound made by hand stays here when a preset takes its place.
    ref.listen(equalizerProvider, (_, state) {
      if (_matchingPreset(state.settings, state.presets) == null) {
        _hand = state.settings;
      }
    });
    return ValueListenableBuilder<UsbAudioStatus>(
      valueListenable: usbAudioStatus,
      builder: (context, usb, _) => LayoutBuilder(
        builder: (context, constraints) => _page(
          context,
          settings,
          artist: artist,
          width: constraints.maxWidth,
          blocked: _plainUsb(usb),
        ),
      ),
    );
  }

  Widget _page(
    BuildContext context,
    _ShapePageSettings settings, {
    required String? artist,
    required double width,
    required bool blocked,
  }) {
    final l10n = context.l10n;
    final phone = materialPhoneLayout(context);
    final beside = width >= _sideBySide;
    final edge = phone ? 16.0 : 24.0;
    // A window too low for the large title has the switch in its bar.
    final low = !isDesktopPlatform && isShortWindow(MediaQuery.sizeOf(context));
    final spare = beside ? math.max(0.0, width - _widest) : 0.0;
    final side = _PresetGrid.widthOf(width >= 1000 ? 3 : 2);
    // A long title or large text sends the cells to a line of their own.
    final title = l10n.equalizerTitle;
    final inTitle =
        beside &&
        !low &&
        width - spare - AppSliverHeader.headingEndStart(context, title) > 460;
    final noteMargin = EdgeInsets.fromLTRB(
      phone ? edge : 0,
      8,
      phone ? edge : 0,
      8,
    );

    final power = AppSwitch(
      value: settings.enabled && !blocked,
      semanticLabel: l10n.equalizerEnable,
      onChanged: blocked
          ? null
          : (enabled) => _notifier.update(_settings.copyWith(enabled: enabled)),
    );
    final cells = _SoundCells(
      blocked: blocked,
      compact: inTitle,
      onOutputs: _openOutputs,
      onHeadphones: _openHeadphones,
    );
    final header = AppSliverHeader.page(
      title: title,
      alignToContent: false,
      headingNote: const BetaBadge(),
      headingEndFills: inTitle,
      headingEnd: inTitle
          ? Padding(
              padding: EdgeInsetsDirectional.only(end: spare),
              child: Row(
                children: [
                  const BetaBadge(),
                  const SizedBox(width: 16),
                  power,
                  const SizedBox(width: 24),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: cells,
                    ),
                  ),
                ],
              ),
            )
          : power,
      actions: [
        if (low) power,
        AppMenuButton<_SoundAction>(
          icon: const AppIcon(Icons.more_vert),
          tooltip: MaterialLocalizations.of(context).showMenuTooltip,
          onSelected: _act,
          items: [
            AppMenuItem(
              value: _SoundAction.save,
              label: l10n.equalizerSavePreset,
              leading: const AppIcon(Icons.save_outlined),
              kind: MenuKind.asks,
            ),
            if (!widget.busy)
              AppMenuItem(
                value: _SoundAction.import,
                label: l10n.equalizerImport,
                leading: const AppIcon(Icons.file_download_outlined),
              ),
            AppMenuItem(
              value: _SoundAction.export,
              label: l10n.equalizerExport,
              leading: const AppIcon(Icons.share_outlined),
            ),
            if (settings.bands == 0)
              AppMenuItem(
                value: _SoundAction.exportFilters,
                label: l10n.equalizerExportFilters,
                leading: const AppIcon(Icons.format_list_bulleted),
              ),
            AppMenuItem(
              value: _SoundAction.reset,
              label: l10n.libraryFilterReset,
              leading: const AppIcon(Icons.restart_alt),
              kind: MenuKind.asks,
            ),
          ],
        ),
      ],
    );

    final main = [
      _stageOf(
        context,
        enabled: settings.enabled,
        artist: artist,
        blocked: blocked,
        phone: phone,
      ),
      SizedBox(height: phone ? 14 : 18),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: phone ? edge : 0),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SettingsSegmentedChoice<int>(
              semanticLabel: l10n.equalizerBands,
              selected: settings.bands,
              onChanged: _showBands,
              options: [
                for (final count in EqualizerSettings.bandCounts)
                  SettingsSegmentOption(value: count, label: '$count'),
                SettingsSegmentOption(
                  value: 0,
                  label: l10n.equalizerModeParametric,
                ),
              ],
            ),
          ),
        ),
      ),
      if (settings.bands == 0) ...[
        _EngineNotice(margin: noteMargin.copyWith(top: 14, bottom: 0)),
        _FilterPanel(
          selected: _filter,
          onSelected: (index) => setState(() => _filter = index),
          edge: phone ? edge : 0,
        ),
      ],
    ];
    final notes = [
      _problems(context, settings.error, noteMargin),
      if (blocked)
        SettingsInfoCard(
          message: l10n.equalizerDirectUsbNote,
          icon: Icons.usb,
          margin: noteMargin,
        ),
    ];
    final fine = _fineSettings(context, settings, edge: phone ? edge : 0);
    final footnote = Padding(
      padding: EdgeInsets.fromLTRB(phone ? 24 : 8, 20, phone ? 24 : 8, 0),
      child: Text(
        l10n.equalizerBypass,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          header,
          if (beside)
            SliverPadding(
              padding: EdgeInsetsDirectional.fromSTEB(
                edge,
                low ? 8 : 4,
                edge + spare,
                0,
              ),
              sliver: _BesideSliver(
                side: side,
                main: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!inTitle) ...[cells, const SizedBox(height: 12)],
                    ...notes,
                    ...main,
                    fine,
                    footnote,
                  ],
                ),
                aside: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionLabel(context, l10n.equalizerPresets),
                    _presetsIn((tiles) => _PresetGrid(tiles: tiles)),
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: phone ? 0 : edge),
              sliver: SliverList.list(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      phone ? edge : 0,
                      4,
                      phone ? edge : 0,
                      8,
                    ),
                    child: cells,
                  ),
                  ...notes,
                  ...main,
                  const SizedBox(height: 18),
                  _presetsIn(
                    deletable: false,
                    (tiles) => _PresetStrip(
                      edge: phone ? edge : 0,
                      tiles: tiles,
                      onAll: _openPresets,
                    ),
                  ),
                  fine,
                  footnote,
                ],
              ),
            ),
          const SliverPadding(
            padding: EdgeInsets.only(bottom: 40),
            sliver: NavBarSliverSpacer(),
          ),
        ],
      ),
    );
  }

  Widget _problems(
    BuildContext context,
    EqualizerStorageError? storage,
    EdgeInsetsGeometry margin,
  ) => ValueListenableBuilder<String?>(
    valueListenable: playbackEqualizerError,
    builder: (context, error, _) {
      final message = error != null
          ? context.l10n.errorMessage(error)
          : _storageError(context.l10n, storage);
      return message == null
          ? const SizedBox.shrink()
          : SettingsInfoCard(
              message: message,
              icon: Icons.error_outline,
              tone: SettingsInfoTone.error,
              margin: margin,
            );
    },
  );

  Widget _stageOf(
    BuildContext context, {
    required bool enabled,
    required String? artist,
    required bool blocked,
    required bool phone,
  }) {
    final l10n = context.l10n;
    final inside = phone ? 24.0 : 30.0;
    final tall = phone
        ? 338.0
        : isDesktopPlatform
        ? 392.0
        : 432.0;
    final screen = MediaQuery.heightOf(context);
    var height = (screen * .46).clamp(220.0, tall);
    if (phone) {
      // Leaves the presets in view above the player and the tabs.
      final room = screen - MediaQuery.paddingOf(context).vertical;
      height = (room - _aroundStage).clamp(math.min(240.0, height), height);
    }
    return Column(
      key: _stage,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  container: true,
                  label: l10n.equalizerShapeHint,
                  child: Consumer(
                    builder: (context, ref, _) {
                      final (settings, correction) = ref.watch(
                        equalizerProvider.select(
                          (state) => (state.settings, state.correction),
                        ),
                      );
                      return SoundShape(
                        settings: settings,
                        correction: correction?.enabled == true
                            ? correction!.filters
                            : const [],
                        flat: _comparing || _revealing,
                        showsWithout: _showsWithout,
                        blocked: blocked,
                        onBlocked: () => _say(l10n.equalizerDirectUsb),
                        onChanged: _notifier.update,
                        onFull: () => _say(
                          l10n.equalizerFiltersFull(
                            EqualizerSettings.maxFilters,
                          ),
                        ),
                        held: _held,
                        selected: _filter,
                        onSelected: (index) => setState(() => _filter = index),
                        outline: songShapeOf(artist ?? ''),
                        edge: inside,
                        rounded: !phone,
                      );
                    },
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: phone ? 14 : 0,
                right: phone ? 14 : 0,
                child: _ShapeKey(
                  held: _held,
                  hidden: blocked || _comparing || _revealing,
                  showsWithout: _showsWithout,
                  onChanged: _showWithout,
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  // Long words make both a little smaller, never cut off.
                  child: LayoutBuilder(
                    builder: (context, constraints) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: constraints.maxWidth,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          spacing: 8,
                          children: [
                            _CompareButton(
                              comparing: _comparing,
                              onChanged: blocked || !enabled ? null : _compare,
                            ),
                            _StagePill(child: _stageWord(blocked: blocked)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _FrequencyScale(edge: inside),
        const SizedBox(height: 2),
        _ZoneWords(held: _held, edge: inside),
      ],
    );
  }

  /// What the shape shows, in a word or two.
  Widget _stageWord({required bool blocked}) => Consumer(
    builder: (context, ref, _) {
      final l10n = context.l10n;
      return Text(
        _revealing
            ? l10n.headphonesSoundNow
            : _comparing
            ? l10n.equalizerWithout
            : blocked
            ? l10n.equalizerUntouched
            : !ref.watch(_shapePageSettings).enabled
            ? l10n.audioInfoOff
            : l10n.equalizerInput(
                soundGainLabel(ref.watch(_inputGainProvider)),
              ),
      );
    },
  );

  Widget _fineSettings(
    BuildContext context,
    _ShapePageSettings settings, {
    required double edge,
  }) {
    final l10n = context.l10n;
    final margin = EdgeInsets.symmetric(horizontal: edge);
    Widget toggle(
      IconData icon,
      String title,
      String note,
      bool value,
      EqualizerSettings Function(bool value) change,
    ) => SettingsSwitchItem(
      icon: icon,
      title: title,
      subtitle: note,
      value: value,
      onChanged: (value) => _notifier.update(change(value)),
    );
    final tone = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(context, l10n.equalizerTone, edge: edge),
        SettingsGroup(
          connected: true,
          margin: margin,
          children: _toneSliders(l10n, parametric: settings.bands == 0),
        ),
      ],
    );
    final dynamics = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(context, l10n.equalizerDynamics, edge: edge),
        SettingsGroup(
          connected: true,
          margin: margin,
          children: [
            toggle(
              Icons.vertical_align_center,
              l10n.equalizerHeadroom,
              l10n.equalizerHeadroomDescription,
              settings.autoHeadroom,
              (value) => _settings.copyWith(autoHeadroom: value),
            ),
            toggle(
              Icons.verified_user_outlined,
              l10n.equalizerLimiter,
              l10n.equalizerLimiterDescription,
              settings.limiter,
              (value) => _settings.copyWith(limiter: value),
            ),
            toggle(
              Icons.compress_outlined,
              l10n.equalizerCompressor,
              l10n.equalizerCompressorDescription,
              settings.compressor,
              (value) => _settings.copyWith(compressor: value),
            ),
            if (settings.compressor) ..._compressorSliders(l10n),
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 640
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 20,
              children: [
                Expanded(child: tone),
                Expanded(child: dynamics),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [tone, dynamics],
            ),
    );
  }
}

/// A part's name, on the text line of the rows under it.
Widget _sectionLabel(BuildContext context, String title, {double edge = 0}) =>
    Padding(
      padding: EdgeInsets.fromLTRB(edge + 8, 24, edge + 8, 10),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );

/// How [settings] sound with [preset] on. The app's presets keep the number
/// of bands the listener works with; a preset of their own brings its bands.
EqualizerSettings _wornBy(EqualizerSettings settings, EqualizerPreset preset) {
  final worn = settings.withToneOf(preset.settings);
  return worn.parametric || !EqualizerPreset.builtIn.contains(preset)
      ? worn
      : worn.withBandCount(settings.gains.length);
}

/// The main part with a narrower one that stays in view beside it.
class _BesideSliver extends StatelessWidget {
  const _BesideSliver({
    required this.main,
    required this.aside,
    required this.side,
  });

  final Widget main, aside;

  /// The width of [aside].
  final double side;

  @override
  Widget build(BuildContext context) => SliverCrossAxisGroup(
    slivers: [
      SliverCrossAxisExpanded(flex: 1, sliver: SliverToBoxAdapter(child: main)),
      const SliverConstrainedCrossAxis(
        maxExtent: 28,
        sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
      ),
      SliverConstrainedCrossAxis(
        maxExtent: side,
        sliver: SliverToBoxAdapter(child: aside),
      ),
    ],
  );
}

/// The output playing now and its headphones, side by side.
class _SoundCells extends ConsumerWidget {
  const _SoundCells({
    required this.blocked,
    required this.compact,
    required this.onOutputs,
    required this.onHeadphones,
  });

  final bool blocked;

  /// Fits the line of the page's large title.
  final bool compact;
  final VoidCallback onOutputs, onHeadphones;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final (:output, :correction, :everywhere, :speaker) = ref.watch(
      equalizerProvider.select(
        (state) => (
          output: state.output,
          correction: state.correction,
          everywhere: state.own == null,
          speaker: state.headphonesKey == null,
        ),
      ),
    );
    final outputs = output != null && !isDesktopPlatform;
    final suggested =
        correction == null && !blocked && output != null && !output.builtIn
        ? ref.watch(autoEqDirectoryProvider).loaded?.matching(output.name)
        : null;
    final on = correction?.enabled == true && !blocked;
    final cells = [
      if (outputs)
        _SoundCell(
          icon: lyricsOutputIcon(output.type),
          title: lyricsOutputLabel(l10n, output),
          note: everywhere
              ? l10n.equalizerOutputEvery
              : l10n.equalizerOutputThis,
          fill: colors.surfaceContainerHigh,
          ink: colors.onSurface,
          first: true,
          last: false,
          compact: compact,
          onTap: onOutputs,
        ),
      _SoundCell(
        icon: on ? Icons.check_circle : Icons.hearing,
        title: 'AutoEq',
        note: blocked
            ? l10n.headphonesRests
            : correction != null
            ? correction.enabled
                  ? correction.model
                  : l10n.audioInfoOff
            : suggested != null
            ? l10n.headphonesMatchThis
            : speaker
            ? l10n.headphonesOnly
            : l10n.headphonesMatch,
        fill: on
            ? colors.secondaryContainer
            : suggested != null
            ? colors.primary
            : colors.surfaceContainerHigh,
        ink: on
            ? colors.onSecondaryContainer
            : suggested != null
            ? colors.onPrimary
            : colors.onSurface,
        first: !outputs,
        last: true,
        compact: compact,
        onTap: onHeadphones,
      ),
    ];
    return Row(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      spacing: 3,
      children: [
        for (final cell in cells)
          compact
              ? Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: cell,
                  ),
                )
              : Expanded(child: cell),
      ],
    );
  }
}

class _SoundCell extends StatelessWidget {
  const _SoundCell({
    required this.icon,
    required this.title,
    required this.note,
    required this.fill,
    required this.ink,
    required this.first,
    required this.last,
    required this.compact,
    required this.onTap,
  });

  final IconData icon;
  final String title, note;
  final Color fill, ink;
  final bool first, last, compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final round = Radius.circular(compact ? 20 : 28);
    const tight = Radius.circular(8);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadiusDirectional.horizontal(
        start: first ? round : tight,
        end: last ? round : tight,
      ),
    );
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: fill),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, color, child) => ExpressivePressable(
        color: color,
        shape: shape,
        onTap: onTap,
        child: child!,
      ),
      child: Semantics(
        button: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: compact ? 40 : 60),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 14 : 16,
              vertical: compact ? 2 : 9,
            ),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              spacing: 12,
              children: [
                AppIcon(icon, size: compact ? 20 : 24, color: ink),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _line(
                        title,
                        (compact ? text.labelLarge : text.titleSmall)?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          height: compact ? 1.2 : null,
                        ),
                      ),
                      _line(
                        note,
                        (compact ? text.labelSmall : text.bodySmall)?.copyWith(
                          color: ink.withValues(alpha: .82),
                          height: compact ? 1.2 : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(String words, TextStyle? style) =>
      Text(words, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
}

/// A label that lies on the shape in the page's own colour.
class _StagePill extends StatelessWidget {
  const _StagePill({required this.child, this.icon, this.pressed = false});

  final Widget child;
  final IconData? icon;
  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final ink = pressed
        ? theme.colorScheme.onInverseSurface
        : theme.colorScheme.onSurface;
    return AnimatedContainer(
      duration: motion.duration,
      curve: motion.curve,
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: ShapeDecoration(
        color: pressed
            ? theme.colorScheme.inverseSurface
            : theme.scaffoldBackgroundColor,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (icon case final icon?) AppIcon(icon, size: 20, color: ink),
          Flexible(
            child: DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: ink,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// Names the two sounds that the shape shows, over it. The one behind can be
/// put away.
class _ShapeKey extends ConsumerWidget {
  const _ShapeKey({
    required this.held,
    required this.hidden,
    required this.showsWithout,
    required this.onChanged,
  });

  final ValueListenable<double?> held;

  /// A single sound shows, which the word on the shape names.
  final bool hidden;
  final bool showsWithout;
  final ValueChanged<bool> onChanged;

  /// Whether [state] sounds different from no equalizer at all.
  static bool _differs(EqualizerState state) {
    final settings = state.settings;
    if (!settings.enabled) return false;
    return state.correction?.enabled == true ||
        (settings.parametric
            ? settings.filters.any(
                (filter) => filter.enabled && filter.gain != 0,
              )
            : settings.effectiveGains.any((gain) => gain != 0));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = SoundShapeColors.of(context);
    final shown = ref.watch(equalizerProvider.select(_differs)) && !hidden;
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    Widget name(Color color, String words, {bool on = true, IconData? icon}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              AnimatedContainer(
                duration: motion.duration,
                curve: motion.curve,
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? color : color.withValues(alpha: 0),
                  border: Border.all(color: color, width: 2),
                ),
              ),
              Text(
                words,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: on
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (icon != null)
                AppIcon(
                  icon,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
            ],
          ),
        );
    return ValueListenableBuilder(
      valueListenable: held,
      // The value of what is held stands here.
      builder: (context, hz, child) {
        final clear = shown && hz == null;
        return IgnorePointer(
          ignoring: !clear,
          child: ExcludeSemantics(
            excluding: !shown,
            child: AnimatedOpacity(
              opacity: clear ? 1 : 0,
              duration: motion.duration,
              curve: motion.curve,
              child: child,
            ),
          ),
        );
      },
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IgnorePointer(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: name(colors.shape, l10n.equalizerKeyWith),
                ),
              ),
              Semantics(
                button: true,
                toggled: showsWithout,
                label: l10n.equalizerWithout,
                excludeSemantics: true,
                onTap: () => onChanged(!showsWithout),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(!showsWithout),
                  // A finger needs more height than the words.
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: () => onChanged(!showsWithout),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 40),
                          child: name(
                            colors.taken,
                            l10n.equalizerKeyWithout,
                            on: showsWithout,
                            icon: showsWithout
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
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

/// Plays the song without the equalizer for as long as it is held.
class _CompareButton extends StatelessWidget {
  const _CompareButton({required this.comparing, required this.onChanged});

  final bool comparing;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    final words = context.l10n.equalizerCompare;
    return Semantics(
      button: true,
      toggled: comparing,
      enabled: change != null,
      label: words,
      excludeSemantics: true,
      // A screen reader cannot hold, so a tap turns it over.
      onTap: change == null ? null : () => change(!comparing),
      child: Focus(
        canRequestFocus: change != null,
        onFocusChange: (focused) {
          if (!focused && comparing) change?.call(false);
        },
        onKeyEvent: (_, event) {
          if (change == null ||
              (event.logicalKey != LogicalKeyboardKey.space &&
                  event.logicalKey != LogicalKeyboardKey.enter)) {
            return KeyEventResult.ignored;
          }
          if (event is! KeyRepeatEvent) change(event is KeyDownEvent);
          return KeyEventResult.handled;
        },
        child: Builder(
          builder: (context) => RawGestureDetector(
            gestures: {
              // The finger may wander while it holds.
              if (change != null)
                EagerGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      EagerGestureRecognizer
                    >(EagerGestureRecognizer.new, (_) {}),
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => change?.call(true),
              onPointerUp: (_) => change?.call(false),
              onPointerCancel: (_) => change?.call(false),
              child: Opacity(
                opacity: change == null ? .5 : 1,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: StadiumBorder(
                      side:
                          Focus.of(context).hasFocus &&
                              FocusManager.instance.highlightMode ==
                                  FocusHighlightMode.traditional
                          ? BorderSide(
                              width: 3,
                              color: Theme.of(context).colorScheme.secondary,
                              strokeAlign: BorderSide.strokeAlignOutside,
                            )
                          : BorderSide.none,
                    ),
                  ),
                  child: _StagePill(
                    icon: Icons.compare_arrows,
                    pressed: comparing,
                    child: Text(words),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The frequencies under the shape: one for each band where they fit.
class _FrequencyScale extends ConsumerWidget {
  const _FrequencyScale({required this.edge});

  final double edge;

  static const _axis = <double>[
    20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, //
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bands = ref.watch(_shapePageSettings).bands;
    final marks = bands == 0 ? _axis : EqualizerSettings.frequenciesOf(bands);
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth - 2 * edge;
          final slot = room / marks.length;
          final every = math.max(1, (scaler.scale(31) / slot).ceil());
          return SizedBox(
            height: scaler.scale(18),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < marks.length; i += every)
                  Positioned(
                    left: edge + SoundAxis.placeOf(marks[i]) * room - 24,
                    width: 48,
                    child: Text(
                      _frequency(marks[i]),
                      textAlign: TextAlign.center,
                      textScaler: scaler,
                      maxLines: 1,
                      style: style,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// What the frequencies mean in words. The word of the band in hand lights
/// up.
class _ZoneWords extends StatelessWidget {
  const _ZoneWords({required this.held, required this.edge});

  final ValueNotifier<double?> held;
  final double edge;

  static String _name(AppLocalizations l10n, SoundZone zone) => switch (zone) {
    SoundZone.deep => l10n.equalizerZoneDeep,
    SoundZone.bass => l10n.equalizerZoneBass,
    SoundZone.warmth => l10n.equalizerZoneWarmth,
    SoundZone.voices => l10n.equalizerZoneVoices,
    SoundZone.clarity => l10n.equalizerZoneClarity,
    SoundZone.air => l10n.equalizerZoneAir,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxWidth - 2 * edge;
          return SizedBox(
            height: scaler.scale(30),
            child: ValueListenableBuilder<double?>(
              valueListenable: held,
              builder: (context, hz, _) {
                final active = hz == null ? null : SoundZone.at(hz);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final zone in SoundZone.values)
                      Positioned(
                        left: edge + SoundAxis.placeOf(zone.from) * room - 6,
                        width:
                            (SoundAxis.placeOf(zone.to) -
                                    SoundAxis.placeOf(zone.from)) *
                                room +
                            12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: AnimatedContainer(
                            duration: motion.duration,
                            curve: motion.curve,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: ShapeDecoration(
                              shape: const StadiumBorder(),
                              color: zone == active
                                  ? colors.secondaryContainer
                                  : colors.secondaryContainer.withValues(
                                      alpha: 0,
                                    ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _name(l10n, zone),
                                textScaler: scaler,
                                maxLines: 1,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: zone == active
                                      ? colors.onSecondaryContainer
                                      : colors.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// A preset as a small picture of its sound.
class _PresetTile extends StatelessWidget {
  const _PresetTile({
    super.key,
    required this.name,
    required this.settings,
    required this.selected,
    required this.onTap,
    this.onDelete,
  });

  final String name;

  /// The sound it shows. Null for the listener's own while that plays, which
  /// a tap saves.
  final EqualizerSettings? settings;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  /// The picture of a preset, which never changes.
  static final _curves = Expando<Float64List>();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final saves = settings == null;
    Widget picture(Color color) => switch (settings) {
      final settings? => SoundPicture(
        curve: _curves[settings] ??= soundCurve(settings),
        color: color,
      ),
      null => Consumer(
        builder: (context, ref, _) => SoundPicture(
          curve: soundCurve(
            ref.watch(equalizerProvider.select((state) => state.settings)),
          ),
          color: color,
        ),
      ),
    };
    return Semantics(
      button: true,
      selected: selected,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1 : 0),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, on, _) {
          final shown = on.clamp(0.0, 1.0);
          final ink = Color.lerp(
            colors.onSurface,
            colors.onSecondaryContainer,
            shown,
          )!;
          return ExpressivePressable(
            color: Color.lerp(
              colors.surfaceContainerHigh,
              colors.secondaryContainer,
              shown,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(math.max(0, 24 + 14 * on)),
            ),
            onTap: onTap,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: picture(
                      Color.lerp(
                        colors.onSurfaceVariant.withValues(alpha: .28),
                        colors.primary,
                        shown,
                      )!,
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: 13,
                  end: onDelete == null ? 6 : 32,
                  top: 11,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.3),
                    style: text.labelLarge?.copyWith(
                      color: ink,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0,
                    ),
                  ),
                ),
                if (saves)
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 7,
                    child: Center(
                      // Keeps the words readable over a deep cut.
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: colors.primary,
                          shape: const StadiumBorder(),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              AppIcon(
                                Icons.save_outlined,
                                size: 18,
                                color: colors.onPrimary,
                              ),
                              Flexible(
                                child: Text(
                                  context.l10n.dialogSave,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.labelLarge?.copyWith(
                                    color: colors.onPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (onDelete case final delete?)
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    child: AppIconButton(
                      tooltip: context.l10n.equalizerDeletePreset,
                      iconSize: 18,
                      color: ink,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const AppIcon(Icons.close, size: 18),
                      onPressed: delete,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Every preset in columns.
class _PresetGrid extends StatelessWidget {
  const _PresetGrid({required this.tiles});

  final List<_PresetTile> tiles;

  static const double _gap = 8;
  static const double _tile = 104;

  static double widthOf(int columns) => columns * (_tile + _gap) - _gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = math.max(
        2,
        ((constraints.maxWidth + _gap) / (_tile + _gap)).floor(),
      );
      final width = (constraints.maxWidth - (columns - 1) * _gap) / columns;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final tile in tiles)
            SizedBox(
              key: tile.key,
              width: width.floorToDouble(),
              height: 98,
              child: tile,
            ),
        ],
      );
    },
  );
}

/// The presets in one line that is pushed aside, and all of them at its end.
class _PresetStrip extends StatefulWidget {
  const _PresetStrip({
    required this.tiles,
    required this.edge,
    required this.onAll,
  });

  final List<_PresetTile> tiles;
  final double edge;
  final VoidCallback onAll;

  @override
  State<_PresetStrip> createState() => _PresetStripState();
}

class _PresetStripState extends State<_PresetStrip> {
  static const double _tile = 104, _gap = 8;
  final _scroll = ScrollController();

  int get _selected => widget.tiles.indexWhere((tile) => tile.selected);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _show(jump: true);
    });
  }

  @override
  void didUpdateWidget(_PresetStrip old) {
    super.didUpdateWidget(old);
    final before = old.tiles
        .where((tile) => tile.selected)
        .map((tile) => tile.key)
        .firstOrNull;
    final now = _selected < 0 ? null : widget.tiles[_selected].key;
    if (before != now) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show();
      });
    }
  }

  /// Brings the preset that plays into view.
  void _show({bool jump = false}) {
    if (_selected < 0 || !_scroll.hasClients) return;
    final position = _scroll.position;
    final start = _selected * (_tile + _gap);
    final view = position.viewportDimension - 2 * widget.edge;
    if (start >= position.pixels && start + _tile <= position.pixels + view) {
      return;
    }
    final to = start.clamp(0.0, position.maxScrollExtent);
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (jump || motion.duration == Duration.zero) {
      _scroll.jumpTo(to);
    } else {
      unawaited(
        _scroll.animateTo(to, duration: motion.duration, curve: motion.curve),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      height: _tile,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: widget.edge),
        clipBehavior: Clip.none,
        itemCount: widget.tiles.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: _gap),
        itemBuilder: (context, i) => SizedBox(
          width: _tile,
          child: i < widget.tiles.length
              ? widget.tiles[i]
              : ExpressivePressable(
                  color: colors.surfaceContainerHigh,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  onTap: widget.onAll,
                  child: Semantics(
                    button: true,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 6,
                      children: [
                        AppIcon(
                          Icons.grid_view,
                          color: colors.onSurfaceVariant,
                        ),
                        Text(
                          context.l10n.libraryFilterAll,
                          style: Theme.of(context).textTheme.labelLarge,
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

/// The parametric filters by number, and the selected one in detail.
class _FilterPanel extends ConsumerWidget {
  const _FilterPanel({
    required this.selected,
    required this.onSelected,
    required this.edge,
  });

  final int selected;
  final ValueChanged<int> onSelected;
  final double edge;

  /// Adds a filter where the others leave the most room.
  void _add(BuildContext context, WidgetRef ref) {
    final settings = ref.read(equalizerProvider).settings;
    if (settings.filters.length >= EqualizerSettings.maxFilters) {
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.equalizerFiltersFull(EqualizerSettings.maxFilters),
        ),
      );
      return;
    }
    final places = [
      0.0,
      for (final filter in settings.filters)
        SoundAxis.placeOf(filter.frequency),
      1.0,
    ]..sort();
    var at = .5, room = 0.0;
    for (var i = 1; i < places.length; i++) {
      if (places[i] - places[i - 1] > room) {
        room = places[i] - places[i - 1];
        at = (places[i] + places[i - 1]) / 2;
      }
    }
    ref
        .read(equalizerProvider.notifier)
        .update(
          settings.copyWith(
            enabled: true,
            filters: [
              ...settings.filters,
              EqualizerFilter(
                frequency: roundedFrequency(SoundAxis.frequencyAt(at)),
                gain: 3,
              ),
            ],
          ),
        );
    onSelected(settings.filters.length);
  }

  void _change(WidgetRef ref, int index, EqualizerFilter next) {
    final settings = ref.read(equalizerProvider).settings;
    if (index >= settings.filters.length) return;
    ref
        .read(equalizerProvider.notifier)
        .update(
          settings.copyWith(
            filters: [
              for (final (i, filter) in settings.filters.indexed)
                i == index ? next : filter,
            ],
          ),
        );
  }

  void _remove(WidgetRef ref, int index) {
    final settings = ref.read(equalizerProvider).settings;
    if (index >= settings.filters.length) return;
    onSelected(math.max(0, math.min(index, settings.filters.length - 2)));
    ref
        .read(equalizerProvider.notifier)
        .update(
          settings.copyWith(filters: [...settings.filters]..removeAt(index)),
        );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(
      equalizerProvider.select((state) => state.settings.filters),
    );
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final index = selected < filters.length ? selected : 0;
    final filter = index < filters.length ? filters[index] : null;
    const types = EqualizerFilterType.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.symmetric(horizontal: edge),
          child: Row(
            spacing: 8,
            children: [
              for (final (i, filter) in filters.indexed)
                Semantics(
                  label: l10n.equalizerFilterNumber(i + 1),
                  child: Opacity(
                    opacity: filter.enabled ? 1 : .6,
                    child: AppChoiceChip(
                      key: ValueKey('equalizer-filter-$i'),
                      singleChoice: true,
                      selected: i == index,
                      label: Text(
                        '${i + 1}  ${soundFrequencyLabel(filter.frequency)}',
                      ),
                      onSelected: (_) => onSelected(i),
                    ),
                  ),
                ),
              AppChoiceChip(
                selected: false,
                icon: const AppIcon(Icons.add),
                label: Text(l10n.equalizerAddFilter),
                onSelected: (_) => _add(context, ref),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filter == null)
          Padding(
            padding: EdgeInsets.fromLTRB(edge + 8, 4, edge + 8, 8),
            child: Text(
              l10n.equalizerShapeEmpty,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          )
        else
          SettingsGroup(
            margin: EdgeInsets.symmetric(horizontal: edge),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsSegmentedChoice<EqualizerFilterType>(
                      semanticLabel: l10n.equalizerFilterNumber(index + 1),
                      selected: filter.type,
                      onChanged: (type) =>
                          _change(ref, index, filter.copyWith(type: type)),
                      options: [
                        for (final type in types)
                          SettingsSegmentOption(
                            value: type,
                            label: _filterTypeLabel(l10n, type),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final sliders = _filterSliders(
                          l10n,
                          filter,
                          (next) => _change(ref, index, next),
                        );
                        return constraints.maxWidth < 620
                            ? Column(children: sliders)
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 24,
                                children: [
                                  for (final slider in sliders)
                                    Expanded(child: slider),
                                ],
                              );
                      },
                    ),
                    Row(
                      children: [
                        AppSwitch(
                          value: filter.enabled,
                          semanticLabel: l10n.equalizerFilterNumber(index + 1),
                          onChanged: (enabled) => _change(
                            ref,
                            index,
                            filter.copyWith(enabled: enabled),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: ExpressiveButton(
                              text: true,
                              onPressed: () => _remove(ref, index),
                              icon: AppIcon(
                                Icons.delete_outline,
                                color: colors.error,
                              ),
                              child: Text(
                                l10n.equalizerRemoveFilter,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: colors.error),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Whether the output playing now has its own sound, and those that do.
class _OutputsSheet extends ConsumerWidget {
  const _OutputsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(equalizerProvider);
    final notifier = ref.read(equalizerProvider.notifier);
    final l10n = context.l10n;
    final output = state.output;
    final own = state.own != null;
    String sound(EqualizerSettings settings, String key) => [
      settings.enabled
          ? _matchingPreset(settings, state.presets)?.name ??
                l10n.equalizerCustom
          : l10n.audioInfoOff,
      if (state.headphones[key]?.enabled == true) 'AutoEq',
    ].join(', ');
    final saved = state.outputs.values.toList().reversed.toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (output != null)
            SettingsGroup(
              connected: true,
              children: [
                SettingsSwitchItem(
                  icon: lyricsOutputIcon(output.type),
                  title: l10n.equalizerOutputOnly(
                    lyricsOutputLabel(l10n, output),
                  ),
                  subtitle: own
                      ? l10n.equalizerOutputOnlyHint
                      : l10n.equalizerOutputUseHint(
                          lyricsOutputLabel(l10n, output),
                        ),
                  value: own,
                  onChanged: (value) => value
                      ? notifier.bindOutput()
                      : unawaited(_OutputList._forget(context, ref, output)),
                ),
              ],
            ),
          SettingsSectionHeader(title: l10n.equalizerSavedSounds),
          SettingsGroup(
            connected: true,
            children: [
              SettingsItem(
                icon: Icons.graphic_eq,
                title: l10n.equalizerOutputOthers,
                subtitle: sound(state.general, ''),
              ),
              for (final entry in saved)
                SettingsItem(
                  key: ValueKey('equalizer-output-${entry.output.key}'),
                  icon: lyricsOutputIcon(entry.output.type),
                  title: lyricsOutputLabel(l10n, entry.output),
                  subtitle: sound(entry.settings, entry.output.key),
                  trailing: AppIconButton(
                    tooltip: l10n.dialogRemove,
                    onPressed: () =>
                        _OutputList._forget(context, ref, entry.output),
                    icon: const AppIcon(Icons.close),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
