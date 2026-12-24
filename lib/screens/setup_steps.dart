part of 'setup_screen.dart';

/// The pages of setup on Android TV and on a Material computer.
extension _SetupScreenSteps on _SetupScreenState {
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
        // The bottom padding balances the header, so the content sits at the
        // screen's centre.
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
      // The end keeps the last language clear of the floating Next button.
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

  /// The step's action or what it has settled.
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
        // The bottom padding balances the header, so the content sits at the
        // screen's centre.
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
