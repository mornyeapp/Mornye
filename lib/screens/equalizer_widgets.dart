part of 'equalizer_screen.dart';

/// iOS section footer: secondary text under the group it explains.
class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final inset = settingsHorizontalInset(context, constraints.maxWidth) + 16;
      final theme = Theme.of(context);
      // The form's notes sit on its control column.
      final column = MornyeSettingsForm.of(context)
          ? settingsFormColumn(constraints.maxWidth)
          : null;
      return Padding(
        padding: column == null
            ? EdgeInsets.fromLTRB(inset, 4, inset, 8)
            : EdgeInsetsDirectional.fromSTEB(
                column.controls,
                0,
                column.right,
                8,
              ),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    },
  );
}

/// iOS "value" cell detail: the current choice in secondary text before the
/// disclosure chevron.
class _DetailValue extends StatelessWidget {
  const _DetailValue(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 160),
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyLarge?.copyWith(color: secondary),
          ),
        ),
        const SizedBox(width: 6),
        AppIcon.adaptive(Icons.chevron_right, size: 20, color: secondary),
      ],
    );
  }
}

/// The desktop form's preset pop-up. A tone matching no preset shows as
/// Custom; saved presets add a button to manage them.
class _FormPresetRow extends ConsumerWidget {
  const _FormPresetRow({required this.onManage});

  final VoidCallback onManage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final saved = ref.watch(equalizerProvider.select((s) => s.presets));
    final selected = ref.watch(_selectedEqualizerPresetProvider);
    final presets = [...EqualizerPreset.builtIn, ...saved];
    final custom = selected == null;
    final offset = custom ? 1 : 0;
    return SettingsFormChoiceRow(
      title: l10n.equalizerPresets,
      labels: [
        if (custom) l10n.equalizerCustom,
        for (final preset in presets) preset.name,
      ],
      selectedIndex: custom ? 0 : presets.indexOf(selected),
      onChanged: (index) {
        if (index < offset) return;
        ref
            .read(equalizerProvider.notifier)
            .applyPreset(presets[index - offset]);
      },
      footer: saved.isEmpty
          ? null
          : SettingsFormPushButton(
              title: l10n.equalizerManagePresets,
              onPressed: onManage,
            ),
    );
  }
}

/// iOS action cell: tinted text that runs a command instead of navigating.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.label,
    required this.onTap,
    this.destructive = false,
    this.last = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool destructive, last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final color = onTap == null
        ? theme.disabledColor
        : destructive
        ? colors.error
        : colors.primary;
    if (MornyeSettingsForm.of(context)) {
      return SettingsFormButtonRow(
        title: label,
        titleColor: destructive ? colors.error : null,
        onPressed: onTap,
      );
    }
    return Semantics(
      button: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onTap,
            highlightColor: colors.onSurface.withValues(alpha: 0.06),
            splashFactory: NoSplash.splashFactory,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.rowPaddingH,
                  vertical: tokens.rowPaddingV,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    label,
                    style: theme.textTheme.bodyLarge?.copyWith(color: color),
                  ),
                ),
              ),
            ),
          ),
          if (!last)
            Divider(
              height: 1,
              indent: tokens.rowPaddingH,
              endIndent: tokens.rowPaddingH,
              color: colors.outlineVariant,
            ),
        ],
      ),
    );
  }
}

class _EqualizerOverview extends ConsumerWidget {
  const _EqualizerOverview({this.onEnabledChanged});

  /// Shows the master switch beside the title; Mornye keeps it in its own
  /// row above.
  final ValueChanged<bool>? onEnabledChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      equalizerProvider.select((state) => state.settings),
    );
    final presetName =
        ref.watch(_selectedEqualizerPresetProvider)?.name ??
        context.l10n.equalizerCustom;
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final enabled = settings.enabled;
    final curveColor = enabled ? colors.primary : colors.outline;
    // Turning the equalizer on or off recolors the title and the curve on
    // the effects spring.
    final recolor = AppMotion.effects(
      context,
      AppMotionSpec(tokens.motionMedium, Curves.linear),
    );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        tokens.rowPaddingH,
        tokens.gapLg,
        tokens.gapLg,
        tokens.gapLg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: recolor.duration,
                      curve: recolor.curve,
                      style: theme.textTheme.headlineSmall!.copyWith(
                        fontWeight: FontWeight.w600,
                        color: enabled
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                      ),
                      child: Text(
                        presetName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(height: tokens.gapXs),
                    Row(
                      children: [
                        const BetaBadge(),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${settings.parametric ? l10n.equalizerFilterCount(settings.filters.length) : l10n.equalizerBandCount(settings.gains.length)} · ${l10n.equalizerPreamp} ${_signed(settings.inputGain)} dB',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onEnabledChanged != null) ...[
                SizedBox(width: tokens.gapMd),
                AppSwitch(
                  value: enabled,
                  semanticLabel: l10n.equalizerEnable,
                  onChanged: onEnabledChanged,
                ),
              ],
            ],
          ),
          SizedBox(height: tokens.gapLg),
          Semantics(
            label: l10n.equalizerCurveDescription,
            child: SizedBox(
              height: 152,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _EqualizerGridPainter(
                        grid: colors.outlineVariant,
                        label: colors.onSurfaceVariant,
                        labelStyle: theme.textTheme.labelSmall!,
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                    ),
                  ),
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: curveColor),
                    duration: recolor.duration,
                    curve: recolor.curve,
                    builder: (context, color, _) => RepaintBoundary(
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _EqualizerCurve(
                          settings: settings,
                          color: color ?? curveColor,
                          labelStyle: theme.textTheme.labelSmall!,
                          textScaler: MediaQuery.textScalerOf(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: tokens.gapSm),
          Text(
            l10n.equalizerCurve,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Every preset, to play one or delete a saved one. A pick plays at once;
/// in the Material style its check settles before the sheet closes.
class _PresetSheet extends ConsumerStatefulWidget {
  const _PresetSheet();

  @override
  ConsumerState<_PresetSheet> createState() => _PresetSheetState();
}

class _PresetSheetState extends ConsumerState<_PresetSheet>
    with SingleTickerProviderStateMixin, SheetChoiceSettle {
  Future<void> _delete(EqualizerPreset preset) async {
    final delete = await showAppConfirmDialog(
      context,
      title: context.l10n.equalizerDeletePresetTitle(preset.name),
      confirmLabel: context.l10n.dialogDelete,
      destructive: true,
    );
    if (!delete) return;
    ref.read(equalizerProvider.notifier).deletePreset(preset.name);
  }

  void _apply(EqualizerPreset preset) {
    if (choiceSettling) return;
    ref.read(equalizerProvider.notifier).applyPreset(preset);
    settleThen(() => Navigator.pop(context));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(equalizerProvider);
    final selected = _matchingPreset(state.settings, state.presets);
    final mornye = context.isMornye;
    // The Material check keeps its place at the end and eases in and out,
    // as in the app's other choice sheets.
    final refreshed = materialRefreshedLayout(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppSheetOptions(
            children: [
              for (final preset in [
                ...EqualizerPreset.builtIn,
                ...state.presets,
              ])
                AppSheetOption(
                  title: Text(preset.name),
                  selected: preset == selected,
                  // iOS lists mark the choice with a trailing checkmark.
                  leading: mornye
                      ? null
                      : preset == selected && !refreshed
                      ? const AppIcon(Icons.check)
                      : const AppIcon(Icons.graphic_eq),
                  trailing:
                      refreshed ||
                          (mornye && preset == selected) ||
                          state.presets.contains(preset)
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (refreshed)
                              SettingsChoiceMark(selected: preset == selected)
                            else if (mornye && preset == selected)
                              AppIcon(
                                Icons.check,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            if (state.presets.contains(preset))
                              AppIconButton(
                                tooltip: context.l10n.equalizerDeletePreset,
                                icon: const AppIcon(Icons.delete_outline),
                                onPressed: () => _delete(preset),
                              ),
                          ],
                        )
                      : null,
                  onTap: () => _apply(preset),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _PresetBar extends ConsumerWidget {
  const _PresetBar({
    required this.busy,
    required this.onApply,
    required this.onSave,
    required this.onReset,
    required this.onAction,
  });

  final bool busy;
  final ValueChanged<EqualizerPreset> onApply;
  final VoidCallback onSave;
  final VoidCallback onReset;
  final ValueChanged<_PresetAction> onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final custom = ref.watch(
      equalizerProvider.select((state) => state.presets),
    );
    final presets = [...EqualizerPreset.builtIn, ...custom];
    final selected = ref.watch(_selectedEqualizerPresetProvider);
    final parametric = ref.watch(
      equalizerProvider.select((state) => state.settings.parametric),
    );
    final l10n = context.l10n;
    final tokens = context.tokens;
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = settingsHorizontalInset(context, constraints.maxWidth);
        final chips = [
          for (final preset in presets)
            AppChoiceChip(
              label: Text(preset.name),
              selected: preset == selected,
              singleChoice: true,
              onSelected: (_) => onApply(preset),
            ),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A mouse cannot swipe a clipped row, so desktop windows wrap
            // every preset onto view.
            if (isDesktopPlatform)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: Wrap(
                  spacing: tokens.gapSm,
                  runSpacing: tokens.gapSm,
                  children: chips,
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: Row(spacing: tokens.gapSm, children: chips),
              ),
            SizedBox(height: tokens.gapMd),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: Row(
                children: [
                  // The button takes the room up to the icons and keeps its
                  // own width at the start, so the icons end the row. A
                  // Flexible beside a Spacer left them mid-row: the two
                  // halved the free width and the button used little of its
                  // half.
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ExpressiveButton(
                        onPressed: onSave,
                        tonal: true,
                        icon: const AppIcon(Icons.bookmark_add_outlined),
                        child: Text(
                          l10n.equalizerSavePreset,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                  ExpressiveIconButton(
                    tooltip: l10n.libraryFilterReset,
                    icon: const AppIcon(Icons.restart_alt),
                    onPressed: onReset,
                  ),
                  AppMenuButton<_PresetAction>(
                    icon: const AppIcon(Icons.more_vert),
                    tooltip: l10n.equalizerPresets,
                    onSelected: onAction,
                    items: [
                      AppMenuItem(
                        value: _PresetAction.manage,
                        label: l10n.equalizerManagePresets,
                        leading: const AppIcon(Icons.tune),
                      ),
                      if (!busy)
                        AppMenuItem(
                          value: _PresetAction.import,
                          label: l10n.equalizerImport,
                          leading: const AppIcon(Icons.file_open_outlined),
                        ),
                      AppMenuItem(
                        value: _PresetAction.export,
                        label: l10n.equalizerExport,
                        leading: const AppIcon(Icons.ios_share),
                      ),
                      if (parametric)
                        AppMenuItem(
                          value: _PresetAction.exportFilters,
                          label: l10n.equalizerExportFilters,
                          leading: const AppIcon(Icons.description_outlined),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BandEditor extends ConsumerWidget {
  const _BandEditor();

  static const _minColumnWidth = 32.0;
  static const _faderHeight = 208.0;

  void _setGain(WidgetRef ref, int index, double value) {
    final settings = ref.read(equalizerProvider).settings;
    if (index >= settings.gains.length) return;
    final gains = [...settings.gains];
    gains[index] = value;
    ref
        .read(equalizerProvider.notifier)
        .update(settings.copyWith(gains: gains));
  }

  Widget _countPicker(BuildContext context, WidgetRef ref, int count) {
    const counts = EqualizerSettings.bandCounts;
    return _Segments(
      labels: [for (final value in counts) '$value'],
      selected: counts.indexOf(count),
      semanticLabel: context.l10n.equalizerBands,
      onChanged: (index) => ref
          .read(equalizerProvider.notifier)
          .update(
            ref.read(equalizerProvider).settings.withBandCount(counts[index]),
          ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    final count = ref.watch(
      equalizerProvider.select((state) => state.settings.gains.length),
    );
    final frequencies = ref.read(equalizerProvider).settings.frequencies;
    if (_desktopEqualizer(context)) {
      return _desktopFaders(context, count, frequencies);
    }
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.gapLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: settingsRowPadding(
              context,
              EdgeInsets.symmetric(horizontal: tokens.gapLg),
            ),
            child: SizedBox(
              width: double.infinity,
              child: _countPicker(context, ref, count),
            ),
          ),
          SizedBox(height: tokens.gapLg),
          LayoutBuilder(
            builder: (context, constraints) {
              final available = constraints.maxWidth - tokens.gapSm * 2;
              final width = math.max(_minColumnWidth, available / count);
              final scrolls = width * count > available + 0.5;
              final faders = Row(
                children: [
                  for (var i = 0; i < count; i++)
                    SizedBox(
                      width: width,
                      child: Consumer(
                        builder: (context, ref, _) {
                          final (gain, _) = ref.watch(
                            equalizerProvider.select((state) {
                              final value = i < state.settings.gains.length
                                  ? state.settings.gains[i]
                                  : 0.0;
                              return (value, value.isNegative);
                            }),
                          );
                          return _BandFader(
                            frequency: frequencies[i],
                            gain: gain,
                            width: width,
                            height: _faderHeight,
                            resetLabel: l10n.libraryFilterReset,
                            onChanged: (v) => _setGain(ref, i, v),
                          );
                        },
                      ),
                    ),
                ],
              );
              return Stack(
                children: [
                  // 0 dB reference across every fader.
                  Positioned(
                    left: tokens.gapSm,
                    right: tokens.gapSm,
                    top: _BandFader.labelExtent + _faderHeight / 2,
                    child: Divider(
                      height: 1,
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  scrolls
                      ? DesktopScrollArrows(
                          builder: (context, controller) =>
                              SingleChildScrollView(
                                controller: controller,
                                scrollDirection: Axis.horizontal,
                                padding: EdgeInsets.symmetric(
                                  horizontal: tokens.gapSm,
                                ),
                                child: faders,
                              ),
                        )
                      : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: tokens.gapSm,
                          ),
                          child: faders,
                        ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

extension on _BandEditor {
  /// A computer's thin faders, side by side on the window background over a
  /// faint 0 dB rule; the band count sits in the section heading.
  Widget _desktopFaders(
    BuildContext context,
    int count,
    List<double> frequencies,
  ) {
    const height = 150.0;
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(24.0, constraints.maxWidth / count);
        final scrolls = width * count > constraints.maxWidth + 0.5;
        final faders = Row(
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                width: width,
                child: Consumer(
                  builder: (context, ref, _) {
                    final (gain, _) = ref.watch(
                      equalizerProvider.select((state) {
                        final value = i < state.settings.gains.length
                            ? state.settings.gains[i]
                            : 0.0;
                        return (value, value.isNegative);
                      }),
                    );
                    return _BandFader(
                      frequency: frequencies[i],
                      gain: gain,
                      width: width,
                      height: height,
                      resetLabel: l10n.libraryFilterReset,
                      onChanged: (v) => _setGain(ref, i, v),
                    );
                  },
                ),
              ),
          ],
        );
        return Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: _BandFader.desktopLabelExtent + height / 2,
              child: SizedBox(
                height: 1,
                child: ColoredBox(
                  color: colors.onSurface.withValues(alpha: 0.1),
                ),
              ),
            ),
            scrolls
                ? DesktopScrollArrows(
                    builder: (context, controller) => SingleChildScrollView(
                      controller: controller,
                      scrollDirection: Axis.horizontal,
                      child: faders,
                    ),
                  )
                : faders,
          ],
        );
      },
    );
  }
}

class _BandFader extends StatelessWidget {
  const _BandFader({
    required this.frequency,
    required this.gain,
    required this.width,
    required this.height,
    required this.resetLabel,
    required this.onChanged,
  });

  final double frequency;
  final double gain;
  final double width;
  final double height;
  final String resetLabel;
  final ValueChanged<double> onChanged;

  /// Height of the gain label and its gap above the fader, so the 0 dB line
  /// can align with the faders' centers.
  static const labelExtent = 32.0 + 4;

  /// The same on a computer, whose gain is an 11 pt line.
  static const desktopLabelExtent = 16.0 + 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final active = gain != 0;
    final mornye = context.isMornye;
    final hz = _frequency(frequency);
    if (_desktopEqualizer(context)) return _desktop(context, hz);
    final valueStyle = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: !active
          ? colors.onSurfaceVariant
          : mornye
          ? colors.primary
          : colors.onSecondaryContainer,
    );
    final semanticLabel = '$hz Hz';
    String semantics(double v) => '${v.toStringAsFixed(1)} dB';
    Widget badge(
      Color fill,
      TextStyle? style, [
      ValueChanged<bool>? onHighlightChanged,
    ]) => Material(
      color: fill,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      animationDuration: tokens.motionFast,
      child: InkWell(
        onTap: active ? () => onChanged(0) : null,
        onHighlightChanged: onHighlightChanged,
        child: Container(
          height: 28,
          constraints: BoxConstraints(maxWidth: width - 2),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_signed(gain), style: style),
          ),
        ),
      ),
    );
    final motion = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Column(
      children: [
        Tooltip(
          message: '$resetLabel $hz Hz',
          child: SizedBox(
            height: 32,
            child: Center(
              // A changed band's gain eases into its badge, which gives
              // under the press that resets it.
              child: materialRefreshedLayout(context)
                  ? TweenAnimationBuilder<double>(
                      tween: Tween(end: active ? 1 : 0),
                      duration: motion.duration,
                      curve: motion.curve,
                      builder: (context, shown, _) {
                        final style = valueStyle?.copyWith(
                          color: Color.lerp(
                            colors.onSurfaceVariant,
                            colors.onSecondaryContainer,
                            shown,
                          ),
                        );
                        final fill = colors.secondaryContainer.withValues(
                          alpha: colors.secondaryContainer.a * shown,
                        );
                        return ExpressivePressable.builder(
                          builder: (context, onHighlightChanged) =>
                              badge(fill, style, onHighlightChanged),
                        );
                      },
                    )
                  // iOS shows the gain as plain tinted text, Material as a
                  // badge.
                  : badge(
                      active && !mornye
                          ? colors.secondaryContainer
                          : Colors.transparent,
                      valueStyle,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: height,
          child: mornye
              ? MornyeLevelSlider(
                  vertical: true,
                  value: gain,
                  min: -15,
                  max: 15,
                  origin: 0,
                  step: 0.5,
                  // The form's knobs are 14.5 pt, as its other sliders'.
                  knobRadius: MornyeSettingsForm.of(context)
                      ? 7.25
                      : ((width - 8) / 2).clamp(9.0, 14.0),
                  semanticLabel: semanticLabel,
                  semanticFormatterCallback: semantics,
                  onChanged: (v) => onChanged(_snap(v, 0.5)),
                )
              : AppSlider(
                  vertical: true,
                  centered: true,
                  value: gain,
                  min: -15,
                  max: 15,
                  trackThickness: (width * 0.4).clamp(12.0, 24.0),
                  thumbLength: (width * 0.75).clamp(24.0, 44.0),
                  semanticLabel: semanticLabel,
                  semanticFormatterCallback: semantics,
                  onChanged: (v) => onChanged(_snap(v, 0.5)),
                ),
        ),
        SizedBox(height: tokens.gapSm),
        SizedBox(
          height: 20,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              hz,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

extension on _BandFader {
  /// The gain in 11 pt over a thin fader with a 14.5 pt knob and the band
  /// in 10 pt gray under it. A click on a changed gain resets the band.
  Widget _desktop(BuildContext context, String hz) {
    final colors = Theme.of(context).colorScheme;
    final note = _desktopNoteStyle(context);
    final active = gain != 0;
    return Column(
      children: [
        SizedBox(
          height: 16,
          child: Semantics(
            button: active,
            label: active ? '$resetLabel $hz Hz' : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: active ? () => onChanged(0) : null,
              // Narrow columns keep a gap between neighbouring gains.
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: width < 40 ? 3 : 0),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _signed(gain),
                    style: note.copyWith(
                      fontSize: width < 40 ? 10 : 11,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: active ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: height,
          child: MornyeLevelSlider(
            vertical: true,
            value: gain,
            min: -15,
            max: 15,
            origin: 0,
            step: 0.5,
            knobRadius: 7.25,
            semanticLabel: '$hz Hz',
            semanticFormatterCallback: (v) => '${v.toStringAsFixed(1)} dB',
            onChanged: (v) => onChanged(_snap(v, 0.5)),
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 14,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(hz, style: note.copyWith(fontSize: 10)),
          ),
        ),
      ],
    );
  }
}

/// A labelled slider row with its live value in a tonal badge.
enum _ToneControl {
  preamp,
  bass,
  treble,
  balance,
  threshold,
  ratio,
  attack,
  release;

  double value(EqualizerSettings settings) => switch (this) {
    preamp => settings.preamp,
    bass => settings.bass,
    treble => settings.treble,
    balance => settings.balance * 100,
    threshold => settings.threshold,
    ratio => settings.ratio,
    attack => settings.attack,
    release => settings.release,
  };

  EqualizerSettings change(EqualizerSettings settings, double value) =>
      switch (this) {
        preamp => settings.copyWith(preamp: value),
        bass => settings.copyWith(bass: value),
        treble => settings.copyWith(treble: value),
        balance => settings.copyWith(balance: value / 100),
        threshold => settings.copyWith(threshold: value),
        ratio => settings.copyWith(ratio: value),
        attack => settings.copyWith(attack: value),
        release => settings.copyWith(release: value),
      };
}

class _SliderTile extends ConsumerWidget {
  const _SliderTile({
    required this.title,
    required this.control,
    required this.min,
    required this.max,
    required this.step,
    required this.unit,
    this.icon,
    this.centered = false,
    this.signed = true,
    this.indented = false,
    this.last = false,
  });

  final IconData? icon;
  final String title;
  final _ToneControl control;
  final double min, max, step;
  final String unit;
  final bool centered, signed;

  /// Aligns an icon-less sub-setting with the text of the rows above it.
  final bool indented;

  /// Ends a Mornye group, which separates rows with hairlines.
  final bool last;

  String _format(double v) {
    final digits = step < 1 ? 1 : 0;
    final text = signed && v > 0
        ? '+${v.toStringAsFixed(digits)}'
        : v.toStringAsFixed(digits).replaceFirst('-', '−');
    return unit == '%' || unit.startsWith(':') ? '$text$unit' : '$text $unit';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (value, inputGain, _, _) = ref.watch(
      equalizerProvider.select((state) {
        final value = control.value(state.settings);
        final gain = control == _ToneControl.preamp
            ? state.settings.inputGain
            : 0.0;
        return (value, gain, value.isNegative, gain.isNegative);
      }),
    );
    final subtitle = control == _ToneControl.preamp
        ? '${context.l10n.equalizerEffectivePreamp}: ${_signed(inputGain)} dB'
        : null;
    final l10n = context.l10n;
    // Balance names its side; a bare sign does not say which ear.
    String format(double v) {
      if (control != _ToneControl.balance) return _format(v);
      final percent = v.abs().toStringAsFixed(0);
      if (percent == '0') return l10n.equalizerBalanceCenter;
      return v < 0
          ? l10n.equalizerBalanceLeft(percent)
          : l10n.equalizerBalanceRight(percent);
    }

    void onChanged(double value) => ref
        .read(equalizerProvider.notifier)
        .update(control.change(ref.read(equalizerProvider).settings, value));
    if (_desktopEqualizer(context)) {
      // A computer's row: the name at the start, a thin slider, and the
      // value in 12 pt gray at the end. A sub-setting starts past the box.
      final indent = indented ? 23.0 : 0.0;
      final note = _desktopNoteStyle(context);
      return SettingsSearchTarget(
        label: title,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: indent, top: 3, bottom: 3),
          child: Row(
            children: [
              SizedBox(
                width: 190 - indent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _desktopTextStyle(context)),
                    if (subtitle != null) Text(subtitle, style: note),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 26,
                  child: MornyeLevelSlider(
                    value: value.clamp(min, max),
                    min: min,
                    max: max,
                    origin: centered ? (min + max) / 2 : null,
                    step: step,
                    knobRadius: 7.25,
                    semanticLabel: title,
                    semanticFormatterCallback: format,
                    onChanged: (v) => onChanged(_snap(v, step).clamp(min, max)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 84,
                child: Text(
                  format(value),
                  textAlign: TextAlign.end,
                  style: note.copyWith(
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final mornye = context.isMornye;
    // The desktop form draws its own slider and no hairlines between rows.
    final levelSlider = mornye && !MornyeSettingsForm.of(context);
    final content = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        tokens.rowPaddingH + (indented && !mornye ? 24 + tokens.rowIconGap : 0),
        tokens.rowPaddingVCompact,
        tokens.rowPaddingH,
        levelSlider ? 0 : tokens.gapXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SliderValueHeader(
            title: title,
            subtitle: subtitle,
            value: format(value),
            // Mornye rows, like iOS Settings, carry no leading glyphs.
            leading: icon == null || mornye
                ? null
                : AppIcon.adaptive(
                    icon!,
                    color: colors.onSurfaceVariant,
                    size: 24,
                  ),
          ),
          if (levelSlider)
            MornyeLevelSlider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              origin: centered ? (min + max) / 2 : null,
              step: step,
              semanticLabel: title,
              semanticFormatterCallback: format,
              onChanged: (v) => onChanged(_snap(v, step).clamp(min, max)),
            )
          else
            AppSlider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              centered: centered,
              semanticLabel: title,
              semanticFormatterCallback: format,
              onChanged: (v) => onChanged(_snap(v, step).clamp(min, max)),
            ),
        ],
      ),
    );
    final row = SliderHoldScope(child: content);
    return SettingsSearchTarget(
      label: title,
      child: levelSlider && !last
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                row,
                Divider(
                  height: 1,
                  indent: tokens.rowPaddingH,
                  endIndent: tokens.rowPaddingH,
                  color: colors.outlineVariant,
                ),
              ],
            )
          : row,
    );
  }
}

class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog();

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    title: Text(context.l10n.equalizerSavePreset),
    content: AppTextField(
      controller: _controller,
      label: context.l10n.equalizerPresetName,
      maxLength: 80,
      autofocus: true,
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      AppDialogAction(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.dialogCancel),
      ),
      AppDialogAction(onPressed: _submit, child: Text(context.l10n.dialogSave)),
    ],
  );
}
