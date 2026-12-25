part of 'equalizer_screen.dart';

/// The equalizer's column on a computer, about a utility window's width.
const double _desktopEqualizerWidth = 760;

/// Mornye on a computer, where the page is a compact utility layout.
bool _desktopEqualizer(BuildContext context) =>
    context.isMornye && isDesktopPlatform;

TextStyle _desktopNoteStyle(BuildContext context) {
  final theme = Theme.of(context);
  return TextStyle(
    fontFamily: theme.textTheme.bodyMedium?.fontFamily,
    fontSize: 11,
    height: 14 / 11,
    color: theme.colorScheme.onSurfaceVariant,
  );
}

TextStyle _desktopTextStyle(BuildContext context) {
  final theme = Theme.of(context);
  return TextStyle(
    fontFamily: theme.textTheme.bodyMedium?.fontFamily,
    fontSize: 13,
    height: 16 / 13,
    color: theme.colorScheme.onSurface,
  );
}

/// A 15 pt section title with optional controls at the row's end.
class _DesktopHeading extends StatelessWidget {
  const _DesktopHeading({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trailing = this.trailing;
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing],
        ],
      ),
    );
  }
}

/// The preset as a pop-up button, as the reference's equalizer window has.
/// Its menu also saves, manages, imports and shares presets.
class _DesktopPresetPullDown extends ConsumerWidget {
  const _DesktopPresetPullDown({
    required this.onSave,
    required this.onManage,
    required this.onImport,
    required this.onExport,
    required this.onExportFilters,
  });

  final VoidCallback onSave;
  final VoidCallback onManage;
  final VoidCallback? onImport;
  final VoidCallback onExport;
  final VoidCallback? onExportFilters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final saved = ref.watch(equalizerProvider.select((s) => s.presets));
    final selected = ref.watch(_selectedEqualizerPresetProvider);
    final presets = [...EqualizerPreset.builtIn, ...saved];
    Future<void> choose(BuildContext button) async {
      // Each row hands back what it does, run once the menu has left.
      final chosen = await showMornyeContextMenu<VoidCallback>(
        context: button,
        builder: (menuContext) {
          MornyeMenuAction row(String label, VoidCallback? run) =>
              MornyeMenuAction(
                icon: null,
                label: label,
                onPressed: run == null
                    ? null
                    : () => Navigator.pop(menuContext, run),
              );
          return MornyeContextMenu(
            dense: true,
            groups: [
              [
                if (selected == null)
                  MornyeMenuAction(
                    icon: null,
                    label: l10n.equalizerCustom,
                    selected: true,
                    onPressed: null,
                  ),
                for (final preset in presets)
                  MornyeMenuAction(
                    icon: null,
                    label: preset.name,
                    selected: preset == selected,
                    onPressed: () => Navigator.pop(
                      menuContext,
                      () => ref
                          .read(equalizerProvider.notifier)
                          .applyPreset(preset),
                    ),
                  ),
              ],
              [
                row(l10n.equalizerSavePreset, onSave),
                if (saved.isNotEmpty)
                  row(l10n.equalizerManagePresets, onManage),
              ],
              [
                row(l10n.equalizerImport, onImport),
                row(l10n.equalizerExport, onExport),
                if (onExportFilters case final exportFilters?)
                  row(l10n.equalizerExportFilters, exportFilters),
              ],
            ],
          );
        },
      );
      chosen?.call();
    }

    return Semantics(
      label: l10n.equalizerPresets,
      child: Builder(
        builder: (button) => CompactMenuPress(
          onOpen: () => choose(button),
          builder: (context, onPressed) => ExpressiveButton(
            text: true,
            onPressed: onPressed,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    selected?.name ?? l10n.equalizerCustom,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(CupertinoIcons.chevron_up_chevron_down, size: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The response curve on the window background, with its caption and the
/// band or filter count under it in 11 pt gray.
class _DesktopCurve extends ConsumerWidget {
  const _DesktopCurve();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      equalizerProvider.select((state) => state.settings),
    );
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final curveColor = settings.enabled ? colors.primary : colors.outline;
    final recolor = AppMotion.effects(
      context,
      AppMotionSpec(context.tokens.motionMedium, Curves.linear),
    );
    final labelStyle = theme.textTheme.labelSmall!.copyWith(fontSize: 10);
    final note = _desktopNoteStyle(context);
    final count = settings.parametric
        ? l10n.equalizerFilterCount(settings.filters.length)
        : '${settings.gains.length} ${l10n.equalizerBands.toLowerCase()}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: l10n.equalizerCurveDescription,
          child: SizedBox(
            height: 140,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _EqualizerGridPainter(
                      // The painter halves this for its guides, so it must
                      // be opaque: a faint hairline on the window.
                      grid: Color.alphaBlend(
                        colors.onSurface.withValues(alpha: 0.28),
                        colors.surface,
                      ),
                      label: colors.onSurfaceVariant,
                      labelStyle: labelStyle,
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
                        labelStyle: labelStyle,
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: Text(l10n.equalizerCurve, style: note)),
            Text(
              '$count · ${l10n.equalizerPreamp} '
              '${_signed(ref.watch(_inputGainProvider))} dB',
              style: note.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The headphones evened out now with a checkbox, and a button to choose
/// them.
class _DesktopHeadphones extends ConsumerWidget {
  const _DesktopHeadphones();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final correction = ref.watch(
      equalizerProvider.select((state) => state.correction),
    );
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DesktopHeading(
          title: 'AutoEq',
          trailing: DesktopPushButton(
            label: correction == null
                ? l10n.headphonesMatch
                : l10n.headphonesAnother,
            onPressed: () => _askHeadphones(context, ref),
          ),
        ),
        if (correction != null)
          DesktopCheckRow(
            title: correction.model,
            note: l10n.headphonesMeasuredByOne(correction.source),
            value: correction.enabled,
            onChanged: ref
                .read(equalizerProvider.notifier)
                .setHeadphonesEnabled,
          ),
      ],
    );
  }
}

/// The band count as a pointer-sized segmented control.
class _DesktopBandCount extends ConsumerWidget {
  const _DesktopBandCount();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const counts = EqualizerSettings.bandCounts;
    final count = ref.watch(
      equalizerProvider.select((state) => state.settings.gains.length),
    );
    return Semantics(
      label: context.l10n.equalizerBands,
      child: SizedBox(
        width: 184,
        child: MornyeSegmentedControl(
          compact: true,
          labels: [for (final value in counts) '$value'],
          selectedIndex: counts.indexOf(count),
          samplesBackdrop: false,
          onChanged: (index) => ref
              .read(equalizerProvider.notifier)
              .update(
                ref
                    .read(equalizerProvider)
                    .settings
                    .withBandCount(counts[index]),
              ),
        ),
      ),
    );
  }
}
