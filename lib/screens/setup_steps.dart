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

  /// Back and the step ring above the steps.
  Widget _buildStepHeader(ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        children: [
          if (_currentStep > 0)
            AppIconButton.filledTonal(
              onPressed: _prevPage,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const Icon(Icons.arrow_back),
              style: IconButton.styleFrom(
                backgroundColor: colorScheme.surfaceContainerHighest,
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
            )
          else
            const SizedBox(width: 48),
          const Spacer(),
          _buildStepRing(colorScheme),
        ],
      ),
    );
  }

  /// Setup on a Material phone: the wizard's steps without their own action
  /// buttons, and the step's action as one filled button at the foot.
  Widget _buildMaterialPhone(ColorScheme colorScheme) {
    final steps = _steps;
    return Column(
      children: [
        _buildStepHeader(colorScheme),
        Expanded(
          child: PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final step in steps)
                switch (step) {
                  _SetupStep.welcome => _buildWelcomeStep(
                    colorScheme,
                    footInset: 0,
                  ),
                  _SetupStep.language => _buildLanguageStep(
                    colorScheme,
                    listEnd: 24,
                  ),
                  _SetupStep.storage => _buildStorageStep(
                    colorScheme,
                    phone: true,
                  ),
                  _SetupStep.notification => _buildNotificationStep(
                    colorScheme,
                    phone: true,
                  ),
                  _SetupStep.nearby => _buildNearbyStep(
                    colorScheme,
                    phone: true,
                  ),
                  _SetupStep.folder => _buildDirectoryStep(
                    colorScheme,
                    phone: true,
                  ),
                },
            ],
          ),
        ),
        _phoneActionBar(steps[_currentStep.clamp(0, steps.length - 1)]),
      ],
    );
  }

  /// The foot of a step: its action until the step is settled, then Next,
  /// and on the last step Get Started once a folder is chosen.
  Widget _phoneActionBar(_SetupStep step) {
    final l10n = context.l10n;
    if (step == _SetupStep.folder) {
      return _selectedDirectory == null
          ? _phoneFoot(
              label: l10n.setupSelectFolder,
              onPressed: _selectDirectory,
            )
          : _phoneFoot(
              label: l10n.setupGetStarted,
              loading: _isLoading,
              onPressed: () {
                if (!_isLoading) unawaited(_completeSetup());
              },
            );
    }
    if (_isStepCompleted(_currentStep)) {
      return _phoneFoot(label: l10n.setupNext, onPressed: _nextPage);
    }
    return switch (step) {
      _SetupStep.storage => _phoneFoot(
        label: l10n.setupGrantPermission,
        onPressed: _requestStoragePermission,
      ),
      _SetupStep.notification => _phoneFoot(
        label: l10n.setupEnableNotifications,
        onPressed: _requestNotificationPermission,
        secondaryLabel: l10n.setupSkipForNow,
        onSecondary: () async {
          _setState(() => _notificationPermissionSkipped = true);
          await _saveProgress();
        },
      ),
      _SetupStep.nearby => _phoneFoot(
        label: l10n.setupNearbyEnable,
        onPressed: _requestNearbyDevicesOnce,
      ),
      _ => _phoneFoot(label: l10n.setupNext, onPressed: _nextPage),
    };
  }

  /// The tutorial's foot button, with an optional quiet text action under it.
  Widget _phoneFoot({
    required String label,
    required VoidCallback? onPressed,
    bool loading = false,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final scale = responsiveScale(context: context, min: 0.86, max: 1.05);
    final textScale = effectiveTextScale(context);
    final secondary = secondaryLabel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: SizedBox(
                width: double.infinity,
                height: (56 * scale) + ((textScale - 1) * 6),
                child: ExpressiveButton(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                  child: loading
                      ? AppLoadingIndicator(
                          size: 20,
                          color: colorScheme.onPrimary,
                        )
                      : Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ),
          ),
          if (secondary != null) ...[
            const SizedBox(height: 8),
            ExpressiveButton(
              text: true,
              onPressed: onSecondary,
              child: Text(secondary),
            ),
          ],
        ],
      ),
    );
  }

  /// Asks for Nearby devices unless a request is already running.
  void _requestNearbyDevicesOnce() {
    if (!_isLoading) unawaited(_requestNearbyDevices());
  }

  /// [footInset] balances the header so the content sits at the screen's
  /// centre; a phone's foot button already does.
  Widget _buildWelcomeStep(
    ColorScheme colorScheme, {
    double footInset = _headerHeight,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortestSide = MediaQuery.sizeOf(context).shortestSide;
        final textScale = MediaQuery.textScalerOf(
          context,
        ).scale(1.0).clamp(1.0, 1.4);
        final logoSize = (shortestSide * 0.24).clamp(80.0, 104.0);
        final titleGap = (shortestSide * 0.06).clamp(16.0, 32.0);
        final subtitleGap = (shortestSide * 0.04).clamp(8.0, 16.0);
        final totalPadding = 48.0 + footInset;
        final minContentHeight = constraints.maxHeight > totalPadding
            ? constraints.maxHeight - totalPadding
            : 0.0;

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + footInset),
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
                  if (!isAndroidTv) ...[
                    SizedBox(height: titleGap),
                    _buildRestoreAction(colorScheme),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Restoring a backup, or word that one was restored.
  Widget _buildRestoreAction(ColorScheme colorScheme) {
    if (_backupRestored) return _buildRestoredNote(colorScheme);
    return ExpressiveButton(
      text: true,
      onPressed: _isLoading ? null : _restoreBackup,
      icon: _restoringBackup
          ? AppLoadingIndicator(size: 18, color: colorScheme.primary)
          : const Icon(Icons.settings_backup_restore),
      child: Text(context.l10n.setupRestoreBackup),
    );
  }

  Widget _buildRestoredNote(ColorScheme colorScheme, {double? fontSize}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppIcon(Icons.check_circle, size: 20, color: colorScheme.primary),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          context.l10n.setupBackupRestored,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontSize: fontSize,
          ),
        ),
      ),
    ],
  );

  void _onLanguageSelected(String locale) {
    _setState(() => _selectedLocale = locale);
    ref.read(settingsProvider.notifier).setLocale(locale);
  }

  /// [listEnd] keeps the last language clear of a floating Next button.
  Widget _buildLanguageStep(ColorScheme colorScheme, {double listEnd = 80}) {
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
                  child: _buildLanguageList(
                    languages,
                    colorScheme,
                    inset,
                    listEnd,
                  ),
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
    double listEnd,
  ) {
    return ListView.builder(
      controller: _languageScrollController,
      padding: EdgeInsets.fromLTRB(24 + inset, 0, 24 + inset, listEnd),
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

  // With [phone] the step's action is the foot button, so the page shows
  // only what the step has settled.
  Widget _buildStorageStep(ColorScheme colorScheme, {bool phone = false}) {
    return _StepLayout(
      title: context.l10n.setupStorageRequired,
      description: context.l10n.setupStorageDescription,
      icon: Icons.folder,
      footInset: phone ? 0 : _headerHeight,
      child: _storagePermissionGranted
          ? _SuccessCard(
              text: context.l10n.setupStorageGranted,
              colorScheme: colorScheme,
            )
          : phone
          ? null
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

  Widget _buildNotificationStep(ColorScheme colorScheme, {bool phone = false}) {
    return _StepLayout(
      title: context.l10n.setupNotificationEnable,
      description: context.l10n.setupNotificationBackgroundDescription,
      icon: Icons.notifications,
      footInset: phone ? 0 : _headerHeight,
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
          : phone
          ? null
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

  Widget _buildNearbyStep(ColorScheme colorScheme, {bool phone = false}) {
    return _StepLayout(
      title: context.l10n.setupNearbyEnable,
      description: context.l10n.setupNearbyDescription,
      icon: Icons.devices,
      footInset: phone ? 0 : _headerHeight,
      // No Skip: Android 17 blocks Link and network storage without it.
      // A refusal still enables Next, so nobody is stuck here; the button
      // stays to ask again.
      child: _nearbyGranted
          ? _SuccessCard(
              text: context.l10n.setupNearbyGranted,
              colorScheme: colorScheme,
            )
          : phone && !_nearbyRefused
          ? null
          : ExpressiveButton(
              tonal: true,
              onPressed: phone
                  ? _requestNearbyDevicesOnce
                  : _requestNearbyDevices,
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

  Widget _buildDirectoryStep(ColorScheme colorScheme, {bool phone = false}) {
    return _StepLayout(
      title: context.l10n.setupFolderChoose,
      description: _platform == TargetPlatform.android
          ? context.l10n.storageDownloadFolderHint
          : context.l10n.setupFolderDescription,
      icon: Icons.create_new_folder,
      footInset: phone ? 0 : _headerHeight,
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
                  // A phone shows the whole chosen path, not its start.
                  maxLines: phone ? 3 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
                // Says what else choosing this folder does, once it does.
                subtitle: _folderIsOwnChoice
                    ? Text(
                        context.l10n.setupFolderLibraryNote,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      )
                    : null,
                trailing: AppIconButton(
                  tooltip: context.l10n.setupChangeFolderTooltip,
                  icon: const Icon(Icons.edit),
                  onPressed: _selectDirectory,
                ),
              ),
            )
          else if (!phone)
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

  /// The step's action or what it has settled; none leaves the text alone.
  final Widget? child;

  /// Bottom padding that balances the header, so the content sits at the
  /// optical centre of the screen; a phone's foot button already does.
  final double footInset;

  const _StepLayout({
    required this.title,
    required this.description,
    required this.icon,
    required this.child,
    this.footInset = _headerHeight,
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
        final totalPadding = 48.0 + footInset;
        final minContentHeight = constraints.maxHeight > totalPadding
            ? constraints.maxHeight - totalPadding
            : 0.0;
        final status = child;

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + footInset),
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
                  if (status != null) ...[SizedBox(height: actionGap), status],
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
