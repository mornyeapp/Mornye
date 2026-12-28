part of 'appearance_settings_page.dart';

class _ThemePreviewCard extends StatelessWidget {
  const _ThemePreviewCard();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (context.isMornye) {
      return ExcludeSemantics(
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.navLibrary,
                  // The large title of a real page (AppSliverHeader).
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    fontSize: context.tokens.headerExpandedTitleSize,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.7,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    AppIcon(
                      CupertinoIcons.music_note,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 16),
                    Text(
                      context.l10n.appName,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                MornyeTabBar(
                  destinations: [
                    NavigationDestination(
                      icon: const AppIcon(CupertinoIcons.house_fill),
                      label: context.l10n.navHome,
                    ),
                    NavigationDestination(
                      icon: const AppIcon(CupertinoIcons.square_stack_fill),
                      label: context.l10n.navLibrary,
                    ),
                    // The Mornye bar ends in Search; Settings is not a tab.
                    NavigationDestination(
                      icon: const AppIcon(CupertinoIcons.search),
                      label: context.l10n.mornyeSearch,
                    ),
                  ],
                  selectedIndex: 1,
                  onSelected: (_) {},
                  blurEnabled: false,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cardWidth = constraints.maxWidth;
          final previewHeight = (cardWidth * 0.56).clamp(170.0, 220.0);
          final innerWidth = (cardWidth - 48).clamp(220.0, 320.0);
          final innerHeight = (previewHeight * 0.70).clamp(120.0, 160.0);
          final innerPadding = (innerHeight * 0.11).clamp(12.0, 18.0);
          final artworkSize = (innerHeight - (innerPadding * 2)).clamp(
            80.0,
            120.0,
          );

          return Container(
            height: previewHeight,
            width: double.infinity,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(28),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned(
                  top: -(previewHeight * 0.25),
                  right: -(previewHeight * 0.25),
                  child: Container(
                    width: previewHeight,
                    height: previewHeight,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colorScheme.primaryContainer.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: -(previewHeight * 0.15),
                  left: -(previewHeight * 0.15),
                  child: Container(
                    width: previewHeight * 0.75,
                    height: previewHeight * 0.75,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colorScheme.tertiaryContainer.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                ),
                Center(
                  child: Container(
                    width: innerWidth,
                    height: innerHeight,
                    padding: EdgeInsets.all(innerPadding),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 12,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: artworkSize,
                          height: artworkSize,
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: AppIcon(
                            Icons.music_note,
                            color: colorScheme.onPrimary,
                            size: artworkSize * 0.44,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: double.infinity,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: colorScheme.onSurface,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: 80,
                                height: 10,
                                decoration: BoxDecoration(
                                  color: colorScheme.primary,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                              const SizedBox(height: 24),
                              // A narrow card, as at a large Interface size,
                              // shrinks the controls rather than cut them.
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AppIcon(
                                      Icons.skip_previous,
                                      size: 24,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: 12),
                                    AppIcon(
                                      Icons.play_circle_fill,
                                      size: 32,
                                      color: colorScheme.primary,
                                    ),
                                    const SizedBox(width: 12),
                                    AppIcon(
                                      Icons.skip_next,
                                      size: 24,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                PositionedDirectional(
                  bottom: 12,
                  end: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      isDark
                          ? context.l10n.appearanceThemeDark
                          : context.l10n.appearanceThemeLight,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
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

/// Which animations play: what suits the device, all of them, or the parts
/// turned on in the rows below.
class _AnimationChoiceRow extends ConsumerWidget {
  const _AnimationChoiceRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final choice = ref.watch(settingsProvider.select((s) => s.animationChoice));
    return SettingsSegmentedRow(
      icon: Icons.auto_awesome_motion_outlined,
      title: l10n.appearanceAnimations,
      // The system's request for less motion wins over every choice here.
      description: MaterialMotionScope.reduced(context)
          ? l10n.appearanceAnimationsReduced
          : switch (choice) {
              AnimationChoice.automatic =>
                l10n.appearanceAnimationsAutomaticHint,
              AnimationChoice.all => l10n.appearanceAnimationsAllHint,
              AnimationChoice.custom => l10n.appearanceAnimationsCustomHint,
            },
      labels: {
        AnimationChoice.automatic.name: l10n.appearanceAnimationsAutomatic,
        AnimationChoice.all.name: l10n.appearanceAnimationsAll,
        AnimationChoice.custom.name: l10n.appearanceAnimationsCustom,
      },
      selected: choice.name,
      onChanged: (name) => ref
          .read(settingsProvider.notifier)
          .setAnimationChoice(AnimationChoice.values.byName(name)),
    );
  }
}

String _motionAreaTitle(AppLocalizations l10n, MotionArea area) =>
    switch (area) {
      MotionArea.pages => l10n.appearanceAnimationsPages,
      MotionArea.player => l10n.appearanceAnimationsPlayer,
      MotionArea.lyrics => l10n.appearanceAnimationsLyrics,
      MotionArea.pictures => l10n.appearanceAnimationsPictures,
      MotionArea.details => l10n.appearanceAnimationsDetails,
    };

class _MotionAreaSetting extends ConsumerWidget {
  const _MotionAreaSetting(this.area);

  final MotionArea area;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsSwitchItem(
    title: _motionAreaTitle(context.l10n, area),
    subtitle: switch (area) {
      MotionArea.pages => context.l10n.appearanceAnimationsPagesHint,
      MotionArea.player => context.l10n.appearanceAnimationsPlayerHint,
      MotionArea.lyrics => context.l10n.appearanceAnimationsLyricsHint,
      MotionArea.pictures => context.l10n.appearanceAnimationsPicturesHint,
      MotionArea.details => context.l10n.appearanceAnimationsDetailsHint,
    },
    value: ref.watch(
      settingsProvider.select((s) => !s.animationsOff.contains(area)),
    ),
    onChanged: (on) =>
        ref.read(settingsProvider.notifier).setAnimationsIn(area, on),
  );
}

class _AnimationSpeedRow extends ConsumerWidget {
  const _AnimationSpeedRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final speed = ref.watch(
      settingsProvider.select((settings) => settings.animationSpeed),
    );
    return SettingsPercentSlider(
      sliderKey: const ValueKey('animation-speed-slider'),
      title: l10n.appearanceAnimationSpeed,
      description: l10n.appearanceAnimationSpeedShort,
      lowLabel: l10n.appearanceAnimationSpeedSlower,
      highLabel: l10n.appearanceAnimationSpeedFaster,
      min: minAnimationSpeed,
      max: maxAnimationSpeed,
      divisions: 6,
      saved: speed,
      onCommitted: ref.read(settingsProvider.notifier).setAnimationSpeed,
    );
  }
}

class _PerformanceModeSetting extends ConsumerWidget {
  const _PerformanceModeSetting();

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsSwitchItem(
    icon: Icons.bolt_outlined,
    title: context.l10n.appearancePerformanceMode,
    subtitle: context.l10n.appearancePerformanceModeSubtitle,
    value: ref.watch(settingsProvider.select((s) => s.performanceMode)),
    onChanged: ref.read(settingsProvider.notifier).setPerformanceMode,
  );
}

/// The theme card and the glass sample draw their own backgrounds. Move
/// each as a picture so the card's shadows and the sample's backdrop are
/// rendered once per slide. The controls around them stay live.
Widget _appearancePreview(
  WidgetRef ref, {
  bool enabled = true,
  required Widget child,
}) {
  if (!enabled ||
      !usesMornyePhoneGlassSettings ||
      !ref.watch(lowEndDeviceProvider)) {
    return child;
  }
  return _SlidingPreview(child: child);
}

class _SlidingPreview extends StatefulWidget {
  const _SlidingPreview({required this.child});

  final Widget child;

  @override
  State<_SlidingPreview> createState() => _SlidingPreviewState();
}

class _SlidingPreviewState extends State<_SlidingPreview> {
  final _picture = TransitionSnapshotController(watchVideo: false);
  Animation<double>? _slide;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final slide = ModalRoute.of(context)?.animation;
    if (slide != _slide) {
      _slide?.removeStatusListener(_statusChanged);
      _slide = slide;
      _slide?.addStatusListener(_statusChanged);
    }
    _picture.active = slide?.isAnimating ?? false;
  }

  @override
  void didUpdateWidget(_SlidingPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_picture.allowSnapshotting) _picture.clear();
  }

  void _statusChanged(AnimationStatus status) =>
      _picture.active = status.isAnimating;

  @override
  void dispose() {
    _slide?.removeStatusListener(_statusChanged);
    _picture.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _picture,
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: widget.child,
  );
}

class _MornyeGlassClaritySlider extends ConsumerWidget {
  const _MornyeGlassClaritySlider();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clarity = ref.watch(
      themeProvider.select((settings) => settings.mornyeGlassClarity),
    );
    final notifier = ref.read(themeProvider.notifier);
    final theme = Theme.of(context);
    final l10n = context.l10n;
    // Match the renderer's policy without changing the stored clarity value.
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    final phoneGlassLevel = MornyeGlass.phoneChromeLevel;
    final adjustable =
        !contrastBlocked &&
        (phoneGlassLevel != null || ref.watch(mornyeBlurEnabledProvider));
    final sample = MornyeGlassPanel(
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            const AppIcon.adaptive(Icons.music_note_rounded),
            const SizedBox(width: 12),
            Expanded(child: Text('Mornye', style: theme.textTheme.titleMedium)),
            const AppIcon.adaptive(Icons.play_arrow_rounded),
          ],
        ),
      ),
    );
    return Padding(
      padding: settingsRowPadding(
        context,
        const EdgeInsets.fromLTRB(16, 8, 16, 16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.appearanceGlassClarity, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            l10n.appearanceGlassClaritySubtitle,
            style: theme.textTheme.bodySmall,
          ),
          if (!adjustable) ...[
            const SizedBox(height: 8),
            Text(
              contrastBlocked
                  ? l10n.appearanceGlassClarityHighContrast(
                      l10n.appearanceForceBlur,
                    )
                  : l10n.appearanceGlassClarityBlurOff(
                      l10n.appearanceForceBlur,
                    ),
              key: const ValueKey('mornye-glass-clarity-unavailable'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 16),
          _appearancePreview(
            ref,
            enabled: !contrastBlocked,
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        for (final color in [
                          theme.colorScheme.primary,
                          const Color(0xff277f94),
                          const Color(0xffc69756),
                        ])
                          // Preview light glass over a light backdrop, as in the
                          // app. Dense sample colors make white glass look gray.
                          theme.brightness == Brightness.light
                              ? Color.lerp(Colors.white, color, 0.4)!
                              : color,
                      ],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: phoneGlassLevel == null
                        ? sample
                        : MornyeMovingGlass(
                            moving: false,
                            glassLevel: phoneGlassLevel,
                            alwaysAdaptiveBlur: !ref.watch(
                              themeProvider.select(
                                (settings) => settings.mornyeFullLiquidGlass,
                              ),
                            ),
                            child: sample,
                          ),
                  ),
                ),
              ),
            ),
          ),
          AppSlider(
            key: const ValueKey('mornye-glass-clarity'),
            value: clarity,
            divisions: 20,
            label: '${(clarity * 100).round()}%',
            semanticLabel: l10n.appearanceGlassClarity,
            onChanged: adjustable
                ? (value) =>
                      notifier.setMornyeGlassClarity(value, persist: false)
                : null,
            onChangeEnd: adjustable ? notifier.setMornyeGlassClarity : null,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.appearanceGlassTinted,
                style: theme.textTheme.bodySmall,
              ),
              Text(l10n.appearanceGlassClear, style: theme.textTheme.bodySmall),
            ],
          ),
          if (adjustable && clarity >= 0.9) ...[
            const SizedBox(height: 8),
            Text(
              l10n.appearanceGlassClearPerformance,
              key: const ValueKey('mornye-glass-clear-performance'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MornyeAccentPicker extends StatelessWidget {
  const _MornyeAccentPicker({required this.selected, required this.onChanged});

  final MornyeAccent selected;
  final ValueChanged<MornyeAccent> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = {
      MornyeAccent.red: l10n.appearanceAccentRed,
      MornyeAccent.orange: l10n.appearanceAccentOrange,
      MornyeAccent.green: l10n.appearanceAccentGreen,
      MornyeAccent.teal: l10n.appearanceAccentTeal,
      MornyeAccent.blue: l10n.appearanceAccentBlue,
      MornyeAccent.purple: l10n.appearanceAccentPurple,
      MornyeAccent.pink: l10n.appearanceAccentPink,
    };
    // A desktop form's accent row: small swatches, a dot on the chosen one.
    if (MornyeSettingsForm.of(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final accent in MornyeAccent.values)
              _formSwatch(context, accent, labels[accent]!),
          ],
        ),
      );
    }
    return Padding(
      padding: settingsRowPadding(context, const EdgeInsets.all(16)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const count = 7;
          assert(MornyeAccent.values.length == count);
          final width = constraints.maxWidth;
          if (MornyeSettingsTheme.desktopList(context)) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final accent in MornyeAccent.values)
                    _swatch(context, accent, labels[accent]!, _desktop),
                ],
              ),
            );
          }
          final roomy = width >= count * _full + (count - 1) * 8;
          // A phone is a little too narrow for seven full swatches: shrink
          // them to one row rather than leave the last one on its own.
          final size = roomy
              ? _full
              : ((width - (count - 1) * 6) / count).clamp(_smallest, _full);
          final swatches = [
            for (final accent in MornyeAccent.values)
              _swatch(context, accent, labels[accent]!, size),
          ];
          if (roomy || size * count > width) {
            return Wrap(spacing: 8, runSpacing: 8, children: swatches);
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: swatches,
          );
        },
      ),
    );
  }

  static const double _full = 48;
  static const double _smallest = 36;
  static const double _desktop = 24;

  Widget _formSwatch(BuildContext context, MornyeAccent accent, String label) {
    final color = MornyeTheme.accentColor(accent, Theme.of(context).brightness);
    final chosen = selected == accent;
    return Semantics(
      button: true,
      selected: chosen,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => onChanged(accent),
            child: Container(
              width: 16,
              height: 16,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.2),
                  width: 0.5,
                ),
              ),
              child: chosen
                  ? const DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox.square(dimension: 6),
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _swatch(
    BuildContext context,
    MornyeAccent accent,
    String label,
    double size,
  ) {
    final color = MornyeTheme.accentColor(accent, Theme.of(context).brightness);
    final foreground =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Semantics(
      selected: selected == accent,
      child: IconButton(
        tooltip: label,
        onPressed: () => onChanged(accent),
        style: IconButton.styleFrom(
          backgroundColor: color,
          foregroundColor: foreground,
          minimumSize: Size.square(size),
          fixedSize: Size.square(size),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: selected == accent
            ? AppIcon(Icons.check, size: size < _smallest ? 14 : null)
            : SizedBox.square(dimension: size < _smallest ? 14 : 24),
      ),
    );
  }
}

class _ColorPalettePicker extends StatelessWidget {
  final int currentColor;
  final ValueChanged<Color> onColorSelected;
  const _ColorPalettePicker({
    required this.currentColor,
    required this.onColorSelected,
  });

  static const _colors = [
    Color(0xFF1DB954),
    Color(0xFF6750A4),
    Color(0xFF0061A4),
    Color(0xFF006E1C),
    Color(0xFFBA1A1A),
    Color(0xFF984061),
    Color(0xFF7D5260),
    Color(0xFF006874),
  ];

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: _colors.map((color) {
          final isSelected = color.toARGB32() == currentColor;
          final colorHex = color
              .toARGB32()
              .toRadixString(16)
              .padLeft(8, '0')
              .toUpperCase();
          return Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Semantics(
              button: true,
              selected: isSelected,
              label: context.l10n.appearanceSelectAccentColor(colorHex),
              // A swatch gives under the finger, as the icon tiles do.
              child: PhonePressGive(
                child: TvTapTarget(
                  onTap: () => onColorSelected(color),
                  child: _ColorPaletteItem(
                    color: color,
                    isSelected: isSelected,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _ColorPaletteItem extends StatelessWidget {
  final Color color;
  final bool isSelected;

  const _ColorPaletteItem({required this.color, required this.isSelected});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: color,
      brightness: Theme.of(context).brightness,
    );
    final size = 64.0;

    return Stack(
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: Container(color: scheme.primaryContainer)),
                    Expanded(child: Container(color: scheme.tertiaryContainer)),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Container(color: scheme.secondaryContainer),
                    ),
                    Expanded(child: Container(color: scheme.surfaceContainer)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (isSelected)
          Positioned.fill(
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: AppIcon(Icons.check, size: 16, color: scheme.primary),
              ),
            ),
          ),
      ],
    );
  }
}

class _ThemeModeSelector extends StatelessWidget {
  final ThemeMode currentMode;
  final ValueChanged<ThemeMode> onChanged;
  const _ThemeModeSelector({
    required this.currentMode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      final labels = {
        ThemeMode.system: context.l10n.appearanceThemeSystem,
        ThemeMode.light: context.l10n.appearanceThemeLight,
        ThemeMode.dark: context.l10n.appearanceThemeDark,
      };
      return Padding(
        padding: settingsRowPadding(
          context,
          EdgeInsets.symmetric(
            horizontal: context.tokens.rowPaddingH,
            vertical: 12,
          ),
        ),
        child: MornyeSegmentedControl(
          labels: labels.values.toList(),
          selectedIndex: labels.keys.toList().indexOf(currentMode),
          onChanged: (index) => onChanged(labels.keys.elementAt(index)),
          samplesBackdrop: false,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(12),
      child: SettingsSegmentedChoice<ThemeMode>(
        selected: currentMode,
        onChanged: onChanged,
        options: [
          SettingsSegmentOption(
            value: ThemeMode.system,
            icon: Icons.brightness_auto,
            label: context.l10n.appearanceThemeSystem,
          ),
          SettingsSegmentOption(
            value: ThemeMode.light,
            icon: Icons.light_mode,
            label: context.l10n.appearanceThemeLight,
          ),
          SettingsSegmentOption(
            value: ThemeMode.dark,
            icon: Icons.dark_mode,
            label: context.l10n.appearanceThemeDark,
          ),
        ],
      ),
    );
  }
}

class _BorderlessTitleBarSetting extends ConsumerWidget {
  const _BorderlessTitleBarSetting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsChoiceItem<BorderlessTitleBarAutoHide>(
      icon: Icons.vertical_align_top,
      title: l10n.desktopTitleBarAutoHide,
      description: l10n.desktopTitleBarAutoHideHint,
      selected: ref.watch(
        settingsProvider.select((s) => s.borderlessTitleBarAutoHide),
      ),
      choices: [
        AppChoice(
          BorderlessTitleBarAutoHide.never,
          Icons.visibility_outlined,
          l10n.desktopTitleBarNever,
        ),
        AppChoice(
          BorderlessTitleBarAutoHide.nowPlaying,
          Icons.music_note_outlined,
          l10n.desktopTitleBarNowPlaying,
        ),
        AppChoice(
          BorderlessTitleBarAutoHide.always,
          Icons.visibility_off_outlined,
          l10n.desktopTitleBarAlways,
        ),
      ],
      onSelected: ref
          .read(settingsProvider.notifier)
          .setBorderlessTitleBarAutoHide,
    );
  }
}

class _DesktopCloseSetting extends ConsumerWidget {
  const _DesktopCloseSetting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsChoiceItem<DesktopCloseBehavior>(
      icon: Icons.close_fullscreen,
      title: l10n.desktopCloseBehavior,
      description: l10n.desktopCloseHint,
      selected: ref.watch(
        settingsProvider.select((s) => s.desktopCloseBehavior),
      ),
      choices: [
        AppChoice(DesktopCloseBehavior.quit, Icons.close, l10n.updateQuitApp),
        AppChoice(
          DesktopCloseBehavior.whileActive,
          Icons.play_circle_outline,
          l10n.desktopCloseWhileActive,
        ),
        AppChoice(
          DesktopCloseBehavior.always,
          Icons.minimize,
          l10n.desktopCloseAlways,
        ),
      ],
      onSelected: ref.read(settingsProvider.notifier).setDesktopCloseBehavior,
      showDivider: false,
    );
  }
}

/// Scales the whole app. The size applies when the slider is released, so
/// the slider does not move under the pointer while it is dragged.
class _InterfaceSizeSlider extends ConsumerWidget {
  const _InterfaceSizeSlider({this.short = false});

  /// One short line under the slider, as phones have it.
  final bool short;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsPercentSlider(
      sliderKey: const ValueKey('interface-size-slider'),
      title: l10n.appearanceInterfaceSize,
      description: short
          ? l10n.appearanceInterfaceSizeShort
          : l10n.appearanceInterfaceSizeDescription,
      lowLabel: l10n.appearanceInterfaceSizeSmaller,
      highLabel: l10n.appearanceInterfaceSizeLarger,
      min: minInterfaceScale,
      max: maxInterfaceScale,
      divisions: 10,
      saved: ref.watch(
        settingsProvider.select((settings) => settings.interfaceScale),
      ),
      onCommitted: ref.read(settingsProvider.notifier).setInterfaceScale,
    );
  }
}

/// How fast the app's own motion plays ([MotionPace]), in quarter steps
/// from half to twice the designed speed.
class _AnimationSpeedSlider extends ConsumerWidget {
  const _AnimationSpeedSlider();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsPercentSlider(
      sliderKey: const ValueKey('animation-speed-slider'),
      title: l10n.appearanceAnimationSpeed,
      description: l10n.appearanceAnimationSpeedDescription,
      lowLabel: l10n.appearanceAnimationSpeedSlower,
      highLabel: l10n.appearanceAnimationSpeedFaster,
      min: minAnimationSpeed,
      max: maxAnimationSpeed,
      divisions: 6,
      saved: ref.watch(
        settingsProvider.select((settings) => settings.animationSpeed),
      ),
      onCommitted: ref.read(settingsProvider.notifier).setAnimationSpeed,
    );
  }
}

class _HistoryViewSelector extends StatelessWidget {
  final String currentMode;
  final ValueChanged<String> onChanged;
  const _HistoryViewSelector({
    required this.currentMode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (context.isMornye) {
      // A row title over the segmented control, as the page's other choices.
      final labels = {
        'list': context.l10n.appearanceHistoryViewList,
        'grid': context.l10n.appearanceHistoryViewGrid,
      };
      if (MornyeSettingsForm.of(context)) {
        return SettingsSearchTarget(
          label: context.l10n.appearanceHistoryView,
          child: SettingsFormChoiceRow(
            title: context.l10n.appearanceHistoryView,
            labels: labels.values.toList(),
            selectedIndex: currentMode == 'list' ? 0 : 1,
            onChanged: (index) => onChanged(labels.keys.elementAt(index)),
          ),
        );
      }
      return SettingsSearchTarget(
        label: context.l10n.appearanceHistoryView,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.tokens.rowPaddingH,
            vertical: context.tokens.rowPaddingVCompact,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.appearanceHistoryView,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 12),
              MornyeSegmentedControl(
                labels: labels.values.toList(),
                selectedIndex: currentMode == 'list' ? 0 : 1,
                onChanged: (index) => onChanged(labels.keys.elementAt(index)),
                samplesBackdrop: false,
              ),
            ],
          ),
        ),
      );
    }
    final content = Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, bottom: 8),
            child: Text(
              context.l10n.appearanceHistoryView,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SettingsSegmentedChoice<String>(
            selected: currentMode,
            onChanged: onChanged,
            semanticLabel: context.l10n.appearanceHistoryView,
            options: [
              SettingsSegmentOption(
                value: 'list',
                icon: Icons.view_list,
                label: context.l10n.appearanceHistoryViewList,
              ),
              SettingsSegmentOption(
                value: 'grid',
                icon: Icons.grid_view,
                label: context.l10n.appearanceHistoryViewGrid,
              ),
            ],
          ),
        ],
      ),
    );
    return SettingsSearchTarget(
      label: context.l10n.appearanceHistoryView,
      child: content,
    );
  }
}

class _LanguageSelector extends StatelessWidget {
  final String currentLocale;
  final ValueChanged<String> onChanged;
  const _LanguageSelector({
    required this.currentLocale,
    required this.onChanged,
  });

  String _getLanguageName(String code) {
    for (final lang in appLanguageChoices) {
      if (lang.$1 == code) return lang.$2;
    }
    return code;
  }

  @override
  Widget build(BuildContext context) {
    // The desktop Settings form lists the languages in a pop-up.
    if (MornyeSettingsForm.of(context)) {
      return SettingsChoiceItem<String>(
        icon: Icons.language,
        title: context.l10n.appearanceLanguage,
        selected: currentLocale,
        choices: [
          for (final lang in supportedLanguageChoices)
            AppChoice(lang.$1, lang.$3, lang.$2),
        ],
        onSelected: onChanged,
      );
    }
    // The shared row, so it lines up with the other Settings rows.
    return SettingsItem(
      icon: Icons.language,
      title: context.l10n.appearanceLanguage,
      subtitle: _getLanguageName(currentLocale),
      onTap: () => _showLanguagePicker(context),
      showDivider: false,
    );
  }

  void _showLanguagePicker(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    showAppScrollableBottomSheet<void>(
      context: context,
      title: context.l10n.appearanceLanguage,
      builder: (context, controller) => ListView.builder(
        controller: controller,
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: supportedLanguageChoices.length,
        itemBuilder: (context, index) {
          final lang = supportedLanguageChoices[index];
          final isSelected = currentLocale == lang.$1;
          return ConnectedGroupRow(
            index: index,
            count: supportedLanguageChoices.length,
            child: AppSheetOption(
              leading: AppIcon(
                lang.$3,
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              title: Text(
                lang.$2,
                style: TextStyle(
                  color: isSelected
                      ? colorScheme.primary
                      : colorScheme.onSurface,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
              selected: isSelected,
              trailing: isSelected
                  ? AppIcon(Icons.check, color: colorScheme.primary)
                  : null,
              onTap: () {
                onChanged(lang.$1);
                Navigator.pop(context);
              },
            ),
          );
        },
      ),
    );
  }
}
