part of 'setup_screen.dart';

/// What each page of setup asks, in the order the pages run.
enum _SetupStep { welcome, language, storage, notification, nearby, folder }

extension _SetupScreenSteps on _SetupScreenState {
  /// The steps this device shows, as the page view lists them.
  List<_SetupStep> get _steps => [
    _SetupStep.welcome,
    _SetupStep.language,
    if (!_isDesktop && !isAndroidTv) _SetupStep.storage,
    if (_androidSdkVersion >= 33 && !isAndroidTv) _SetupStep.notification,
    if (_asksNearby) _SetupStep.nearby,
    _SetupStep.folder,
  ];

  /// The step count in a ring that fills on a spring as setup goes on.
  Widget _buildStepRing(ColorScheme colorScheme) {
    final progress = (_currentStep + 1) / _totalSteps;
    final stepMotion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Expressive steps fill on a spring around a wavy
          // ring; the fallback jumps straight to the step.
          TweenAnimationBuilder<double>(
            tween: Tween(end: progress),
            duration: stepMotion.duration,
            curve: stepMotion.curve,
            builder: (context, value, _) => AppProgressIndicator.circular(
              wavy: false,
              value: value,
              strokeWidth: 4,
              trackColor: colorScheme.surfaceContainerHighest,
              color: colorScheme.primary,
              strokeCap: StrokeCap.round,
            ),
          ),
          Center(
            child: Text(
              '${_currentStep + 1}/$_totalSteps',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Setup on a Material phone: back and the step ring at the top, the
  /// step's large title and its one decision, and the step's action as the
  /// one filled button at the foot.
  Widget _buildMaterialPhone(ColorScheme colorScheme) {
    final steps = _steps;
    final tokens = context.tokens;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.gapMd,
            tokens.gapSm,
            tokens.gapLg,
            0,
          ),
          child: Row(
            children: [
              if (_currentStep > 0)
                OnboardingBackButton(onPressed: _prevPage)
              else
                SizedBox.square(dimension: tokens.minTouchTarget),
              const Spacer(),
              _buildStepRing(colorScheme),
            ],
          ),
        ),
        Expanded(
          child: PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final step in steps) _phoneStep(step, colorScheme)],
          ),
        ),
        _phoneActionBar(steps[_currentStep.clamp(0, steps.length - 1)]),
      ],
    );
  }

  Widget _phoneStep(_SetupStep step, ColorScheme colorScheme) {
    final l10n = context.l10n;
    OnboardingRowContent granted(String text) => OnboardingRowContent(
      icon: Icons.check_circle_rounded,
      iconColor: colorScheme.primary,
      text: text,
      emphasis: true,
    );
    return switch (step) {
      _SetupStep.welcome => _phoneWelcome(colorScheme),
      _SetupStep.language => _phoneLanguage(colorScheme),
      _SetupStep.storage => _phoneStepPage(
        icon: Icons.folder_rounded,
        title: l10n.setupStorageRequired,
        description: l10n.setupStorageDescription,
        status: _storagePermissionGranted
            ? granted(l10n.setupStorageGranted)
            : null,
      ),
      _SetupStep.notification => _phoneStepPage(
        icon: Icons.notifications_rounded,
        title: l10n.setupNotificationEnable,
        description: l10n.setupNotificationBackgroundDescription,
        status: _notificationPermissionGranted
            ? granted(l10n.setupNotificationGranted)
            : _notificationPermissionSkipped
            ? OnboardingRowContent(
                icon: Icons.notifications_off_outlined,
                text: l10n.setupNotificationSkipped,
              )
            : null,
      ),
      // No Skip: Android 17 blocks Link and network storage without it. A
      // refusal still lets setup go on and leaves a way to ask again.
      _SetupStep.nearby => _phoneStepPage(
        icon: Icons.devices_rounded,
        title: l10n.setupNearbyEnable,
        description: l10n.setupNearbyDescription,
        status: _nearbyGranted ? granted(l10n.setupNearbyGranted) : null,
        extra: _nearbyRefused && !_nearbyGranted
            ? Align(
                alignment: AlignmentDirectional.centerStart,
                child: ExpressiveButton(
                  tonal: true,
                  onPressed: _requestNearbyDevicesOnce,
                  child: Text(l10n.setupNearbyEnable),
                ),
              )
            : null,
      ),
      _SetupStep.folder => _phoneStepPage(
        icon: Icons.create_new_folder_rounded,
        title: l10n.setupFolderChoose,
        description: _platform == TargetPlatform.android
            ? l10n.storageDownloadFolderHint
            : l10n.setupFolderDescription,
        status: _selectedDirectory == null
            ? null
            : OnboardingRowContent(
                icon: Icons.folder_rounded,
                text: _selectedDirectory!,
                trailing: AppIconButton(
                  tooltip: l10n.setupChangeFolderTooltip,
                  icon: const AppIcon(Icons.edit_outlined),
                  onPressed: _selectDirectory,
                ),
              ),
        extra: const ExtensionStorageSetting(),
      ),
    };
  }

  /// A step's page: the heading, then what this step has settled so far.
  Widget _phoneStepPage({
    required IconData icon,
    required String title,
    required String description,
    OnboardingRowContent? status,
    Widget? extra,
  }) {
    final tokens = context.tokens;
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    return ScrollEdgeFade(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          tokens.gapLg,
          tokens.gapLg,
          tokens.gapLg,
          tokens.gapXl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OnboardingHeading(
              icon: icon,
              title: title,
              description: description,
            ),
            AnimatedSwitcher(
              duration: fade.duration,
              switchInCurve: fade.curve,
              switchOutCurve: fade.leaving,
              child: status == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      key: ValueKey(status.text),
                      padding: const EdgeInsets.only(top: 32),
                      child: OnboardingRowBox(
                        first: true,
                        last: true,
                        child: status,
                      ),
                    ),
            ),
            if (extra != null) ...[SizedBox(height: tokens.gapLg), extra],
          ],
        ),
      ),
    );
  }

  /// The app mark and name in the middle of the first page.
  Widget _phoneWelcome(ColorScheme colorScheme) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: context.tokens.gapLg),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset(
                'assets/images/logo-transparent.png',
                width: 96,
                height: 96,
                cacheWidth: (96 * MediaQuery.devicePixelRatioOf(context))
                    .ceil()
                    .clamp(64, 512),
                color: colorScheme.primary,
                fit: BoxFit.contain,
              ),
              SizedBox(height: context.tokens.gapXl),
              Semantics(
                header: true,
                child: Text(
                  context.l10n.appName,
                  textAlign: TextAlign.center,
                  style: onboardingTitleStyle(context),
                ),
              ),
              SizedBox(height: context.tokens.gapMd),
              Text(
                context.l10n.setupDownloadInFlac,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The heading over the languages as one connected run; the chosen row
  /// takes the selected fill and a check.
  Widget _phoneLanguage(ColorScheme colorScheme) {
    final languages = supportedLanguageChoices;
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final last = languages.length - 1;
    return ScrollEdgeFade(
      child: Scrollbar(
        controller: _languageScrollController,
        child: ListView.builder(
          controller: _languageScrollController,
          padding: EdgeInsets.fromLTRB(
            tokens.gapLg,
            tokens.gapLg,
            tokens.gapLg,
            tokens.gapXl,
          ),
          itemCount: languages.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 32),
                child: OnboardingHeading(
                  icon: Icons.translate_rounded,
                  title: context.l10n.setupLanguageTitle,
                  description: context.l10n.setupLanguageDescription,
                ),
              );
            }
            final (code, name, _) = languages[index - 1];
            final selected = _selectedLocale == code;
            return Padding(
              padding: EdgeInsets.only(top: index > 1 ? 2 : 0),
              child: Semantics(
                selected: selected,
                inMutuallyExclusiveGroup: true,
                child: OnboardingRowBox(
                  first: index == 1,
                  last: index - 1 == last,
                  selected: selected,
                  onTap: () => _onLanguageSelected(code),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          code == 'system'
                              ? context.l10n.setupLanguageSystemDefault
                              : name,
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: selected ? FontWeight.w600 : null,
                            color: selected
                                ? colorScheme.onSecondaryContainer
                                : colorScheme.onSurface,
                          ),
                        ),
                      ),
                      if (selected)
                        AppIcon(
                          Icons.check_rounded,
                          size: 24,
                          color: colorScheme.onSecondaryContainer,
                        ),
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

  /// The foot of a step: its action until the step is settled, then Next,
  /// and on the last step Get Started once a folder is chosen.
  Widget _phoneActionBar(_SetupStep step) {
    final l10n = context.l10n;
    if (step == _SetupStep.folder) {
      return _selectedDirectory == null
          ? OnboardingActionBar(
              label: l10n.setupSelectFolder,
              onPressed: _selectDirectory,
            )
          : OnboardingActionBar(
              label: l10n.setupGetStarted,
              loading: _isLoading,
              onPressed: () {
                if (!_isLoading) unawaited(_completeSetup());
              },
            );
    }
    if (_isStepCompleted(_currentStep)) {
      return OnboardingActionBar(label: l10n.setupNext, onPressed: _nextPage);
    }
    return switch (step) {
      _SetupStep.storage => OnboardingActionBar(
        label: l10n.setupGrantPermission,
        onPressed: _requestStoragePermission,
      ),
      _SetupStep.notification => OnboardingActionBar(
        label: l10n.setupEnableNotifications,
        onPressed: _requestNotificationPermission,
        secondaryLabel: l10n.setupSkipForNow,
        onSecondary: () async {
          _setState(() => _notificationPermissionSkipped = true);
          await _saveProgress();
        },
      ),
      _SetupStep.nearby => OnboardingActionBar(
        label: l10n.setupNearbyEnable,
        onPressed: _requestNearbyDevicesOnce,
      ),
      _ => OnboardingActionBar(label: l10n.setupNext, onPressed: _nextPage),
    };
  }

  /// Asks for Nearby devices unless a request is already running.
  void _requestNearbyDevicesOnce() {
    if (!_isLoading) unawaited(_requestNearbyDevices());
  }

  /// Expressive FABs keep their icon leading and show loading in its place.
  Widget _buildExpressiveFab(ColorScheme colorScheme) {
    final isLastStep = _currentStep >= _totalSteps - 1;
    return MaterialExpressiveScope(
      child: isLastStep
          ? M3EExtendedFab(
              label: context.l10n.setupGetStarted,
              icon: _isLoading
                  ? AppLoadingIndicator(size: 24, color: colorScheme.onPrimary)
                  : const AppIcon(Icons.check),
              color: M3EFabColor.primaryFilled,
              onPressed: _isLoading || _selectedDirectory == null
                  ? null
                  : _completeSetup,
            )
          : M3EExtendedFab(
              label: context.l10n.setupNext,
              icon: const AppIcon(Icons.arrow_forward),
              onPressed: !_isLoading && _isStepCompleted(_currentStep)
                  ? _nextPage
                  : null,
            ),
    );
  }

  Widget _buildWelcomeStep(ColorScheme colorScheme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortestSide = MediaQuery.sizeOf(context).shortestSide;
        final textScale = MediaQuery.textScalerOf(
          context,
        ).scale(1.0).clamp(1.0, 1.4);
        final logoSize = (shortestSide * 0.24).clamp(80.0, 104.0);
        final titleGap = (shortestSide * 0.06).clamp(16.0, 32.0);
        final subtitleGap = (shortestSide * 0.04).clamp(8.0, 16.0);
        const totalPadding = 48.0 + _headerHeight;
        final minContentHeight = constraints.maxHeight > totalPadding
            ? constraints.maxHeight - totalPadding
            : 0.0;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24 + _headerHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: minContentHeight,
                maxWidth: 560,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    'assets/images/logo-transparent.png',
                    width: logoSize,
                    height: logoSize,
                    cacheWidth:
                        (logoSize * MediaQuery.devicePixelRatioOf(context))
                            .ceil()
                            .clamp(64, 512),
                    color: colorScheme.primary,
                    fit: BoxFit.contain,
                  ),
                  SizedBox(height: titleGap),
                  Text(
                    context.l10n.appName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                      fontSize:
                          (Theme.of(context).textTheme.displaySmall?.fontSize ??
                              36) *
                          (1 + ((textScale - 1) * 0.18)),
                    ),
                  ),
                  SizedBox(height: subtitleGap),
                  Text(
                    context.l10n.setupDownloadInFlac,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _onLanguageSelected(String locale) {
    _setState(() => _selectedLocale = locale);
    ref.read(settingsProvider.notifier).setLocale(locale);
  }

  Widget _buildLanguageStep(ColorScheme colorScheme) {
    final languages = supportedLanguageChoices;

    return LayoutBuilder(
      builder: (context, constraints) {
        final shortestSide = MediaQuery.sizeOf(context).shortestSide;
        final iconPadding = (shortestSide * 0.06).clamp(16.0, 24.0);
        final iconSize = (shortestSide * 0.12).clamp(32.0, 48.0);
        final titleGap = (shortestSide * 0.06).clamp(16.0, 32.0);
        final descriptionGap = (shortestSide * 0.04).clamp(8.0, 16.0);
        final actionGap = (shortestSide * 0.09).clamp(20.0, 48.0);
        // Desktop already centers setup in a narrow column, so the inset
        // follows this step's width rather than the window's.
        final inset = wideInsetForWidth(
          constraints.maxWidth,
          contentMaxWidth: 560,
        );

        return Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(24 + inset, 24, 24 + inset, 0),
              child: Column(
                children: [
                  Container(
                    padding: EdgeInsets.all(iconPadding),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: AppIcon.adaptive(
                      Icons.translate,
                      size: iconSize,
                      color: colorScheme.primary,
                    ),
                  ),
                  SizedBox(height: titleGap),
                  Text(
                    context.l10n.setupLanguageTitle,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: descriptionGap),
                  Text(
                    context.l10n.setupLanguageDescription,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: actionGap),
                ],
              ),
            ),
            Expanded(
              child: ScrollEdgeFade(
                child: Scrollbar(
                  controller: _languageScrollController,
                  thumbVisibility: true,
                  child: _buildLanguageList(languages, colorScheme, inset),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLanguageList(
    List<(String, String, IconData)> languages,
    ColorScheme colorScheme,
    double inset,
  ) {
    return ListView.builder(
      controller: _languageScrollController,
      padding: EdgeInsets.fromLTRB(24 + inset, 0, 24 + inset, 80),
      itemCount: languages.length,
      itemBuilder: (context, index) {
        final lang = languages[index];
        final code = lang.$1;
        final name = lang.$2;
        final isSelected = _selectedLocale == code;

        // Expressive rows morph into a pill as they become selected.
        final shapeMotion = AppMotion.spatial(
          context,
          const AppMotionSpec(Duration.zero, Curves.linear),
        );
        final fillMotion = AppMotion.effects(
          context,
          const AppMotionSpec(Duration.zero, Curves.linear),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: isSelected ? 1 : 0),
            duration: fillMotion.duration,
            curve: fillMotion.curve,
            builder: (context, fill, child) => TweenAnimationBuilder<double>(
              tween: Tween(
                end: isSelected && materialExpressiveEnabled(context) ? 28 : 16,
              ),
              duration: shapeMotion.duration,
              curve: shapeMotion.curve,
              builder: (context, radius, child) => Material(
                color: Color.lerp(
                  colorScheme.primaryContainer.withValues(alpha: 0),
                  colorScheme.primaryContainer,
                  fill.clamp(0.0, 1.0),
                ),
                borderRadius: BorderRadius.circular(radius.clamp(0.0, 32.0)),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
              child: child,
            ),
            child: InkWell(
              onTap: () => _onLanguageSelected(code),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Icon(
                      lang.$3,
                      color: isSelected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                      size: 22,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        code == 'system'
                            ? context.l10n.setupLanguageSystemDefault
                            : name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: isSelected
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (isSelected)
                      Icon(
                        Icons.check_circle,
                        color: colorScheme.onPrimaryContainer,
                        size: 22,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStorageStep(ColorScheme colorScheme) {
    return _StepLayout(
      title: context.l10n.setupStorageRequired,
      description: context.l10n.setupStorageDescription,
      icon: Icons.folder,
      child: _storagePermissionGranted
          ? _SuccessCard(
              text: context.l10n.setupStorageGranted,
              colorScheme: colorScheme,
            )
          : ExpressiveButton(
              tonal: true,
              onPressed: _requestStoragePermission,
              icon: const Icon(Icons.folder_open),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
              ),
              child: Text(context.l10n.setupGrantPermission),
            ),
    );
  }

  Widget _buildNotificationStep(ColorScheme colorScheme) {
    return _StepLayout(
      title: context.l10n.setupNotificationEnable,
      description: context.l10n.setupNotificationBackgroundDescription,
      icon: Icons.notifications,
      child: _notificationPermissionGranted
          ? _SuccessCard(
              text: context.l10n.setupNotificationGranted,
              colorScheme: colorScheme,
            )
          : _notificationPermissionSkipped
          ? _SuccessCard(
              text: context.l10n.setupNotificationSkipped,
              colorScheme: colorScheme,
              icon: Icons.notifications_off_outlined,
              neutral: true,
            )
          : Column(
              children: [
                ExpressiveButton(
                  tonal: true,
                  onPressed: _requestNotificationPermission,
                  icon: const Icon(Icons.notifications_active),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 16,
                    ),
                  ),
                  child: Text(context.l10n.setupEnableNotifications),
                ),
                ExpressiveButton(
                  text: true,
                  onPressed: () async {
                    _setState(() => _notificationPermissionSkipped = true);
                    await _saveProgress();
                  },
                  child: Text(context.l10n.setupSkipForNow),
                ),
              ],
            ),
    );
  }

  Widget _buildNearbyStep(ColorScheme colorScheme) {
    return _StepLayout(
      title: context.l10n.setupNearbyEnable,
      description: context.l10n.setupNearbyDescription,
      icon: Icons.devices,
      // No Skip: Android 17 blocks Link and network storage without it.
      // A refusal still enables Next, so nobody is stuck here.
      child: _nearbyGranted
          ? _SuccessCard(
              text: context.l10n.setupNearbyGranted,
              colorScheme: colorScheme,
            )
          : ExpressiveButton(
              tonal: true,
              onPressed: _requestNearbyDevices,
              icon: const Icon(Icons.wifi_find),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
              ),
              child: Text(context.l10n.setupNearbyEnable),
            ),
    );
  }

  Widget _buildDirectoryStep(ColorScheme colorScheme) {
    return _StepLayout(
      title: context.l10n.setupFolderChoose,
      description: _platform == TargetPlatform.android
          ? context.l10n.storageDownloadFolderHint
          : context.l10n.setupFolderDescription,
      icon: Icons.create_new_folder,
      child: Column(
        children: [
          if (_selectedDirectory != null)
            AppContentCard(
              color: colorScheme.secondaryContainer,
              mornyeSurface: false,
              child: ListTile(
                leading: Icon(
                  Icons.folder,
                  color: colorScheme.onSecondaryContainer,
                ),
                title: Text(
                  _selectedDirectory!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: AppIconButton(
                  tooltip: context.l10n.setupChangeFolderTooltip,
                  icon: const Icon(Icons.edit),
                  onPressed: _selectDirectory,
                ),
              ),
            )
          else
            ExpressiveButton(
              tonal: true,
              onPressed: _selectDirectory,
              icon: const Icon(Icons.create_new_folder),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
              ),
              child: Text(context.l10n.setupSelectFolder),
            ),
          const ExtensionStorageSetting(),
        ],
      ),
    );
  }
}

class _StepLayout extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final Widget child;

  const _StepLayout({
    required this.title,
    required this.description,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortestSide = MediaQuery.sizeOf(context).shortestSide;
        final iconPadding = (shortestSide * 0.06).clamp(16.0, 24.0);
        final iconSize = (shortestSide * 0.12).clamp(32.0, 48.0);
        final titleGap = (shortestSide * 0.06).clamp(16.0, 32.0);
        final descriptionGap = (shortestSide * 0.04).clamp(8.0, 16.0);
        final actionGap = (shortestSide * 0.09).clamp(20.0, 48.0);
        // Extra bottom padding offsets the 80dp header above the PageView so
        // the content sits at the optical center of the full screen.
        const totalPadding = 48.0 + _headerHeight;
        final minContentHeight = constraints.maxHeight > totalPadding
            ? constraints.maxHeight - totalPadding
            : 0.0;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24 + _headerHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: minContentHeight,
                maxWidth: 560,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: EdgeInsets.all(iconPadding),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      icon,
                      size: iconSize,
                      color: colorScheme.primary,
                    ),
                  ),
                  SizedBox(height: titleGap),
                  Text(
                    title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurface,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: descriptionGap),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: actionGap),
                  child,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SuccessCard extends StatelessWidget {
  final String text;
  final ColorScheme colorScheme;

  final IconData icon;

  /// A plain card for a step that was skipped rather than granted.
  final bool neutral;

  const _SuccessCard({
    required this.text,
    required this.colorScheme,
    this.icon = Icons.check_circle,
    this.neutral = false,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = neutral
        ? colorScheme.onSurfaceVariant
        : colorScheme.onPrimaryContainer;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: neutral
            ? colorScheme.surfaceContainerHighest
            : colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: neutral ? FontWeight.w500 : FontWeight.bold,
                color: foreground,
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
