part of 'setup_screen.dart';

/// Height of the Mornye computer setup's fields, level with its buttons.
const double _desktopControlHeight = DesktopPushButton.height;

/// Setup on a Mornye computer: one centered panel of small type, a glyph,
/// a bold title, a gray note and push buttons at the bottom right.
extension _SetupScreenDesktop on _SetupScreenState {
  Widget _buildDesktopPanel(ColorScheme colorScheme) {
    final isLastStep = _currentStep >= _totalSteps - 1;
    final canGoOn = isLastStep
        ? !_isLoading && _selectedDirectory != null
        : !_isLoading && _isStepCompleted(_currentStep);
    return DesktopStepPanel(
      step: _currentStep,
      count: _totalSteps,
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _buildDesktopWelcomeStep(colorScheme),
          _buildDesktopLanguageStep(colorScheme),
          _buildDesktopDirectoryStep(colorScheme),
        ],
      ),
      actions: [
        if (_currentStep > 0)
          DesktopPushButton(
            label: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _isLoading ? null : _prevPage,
          ),
        DesktopPushButton(
          accent: true,
          busy: isLastStep && _isLoading,
          label: isLastStep
              ? context.l10n.setupGetStarted
              : context.l10n.setupNext,
          onPressed: canGoOn ? (isLastStep ? _completeSetup : _nextPage) : null,
        ),
      ],
    );
  }

  Widget _buildDesktopWelcomeStep(ColorScheme colorScheme) {
    const logoSize = 64.0;
    return DesktopStep(
      leading: Image.asset(
        'assets/images/logo-transparent.png',
        width: logoSize,
        height: logoSize,
        cacheWidth: (logoSize * MediaQuery.devicePixelRatioOf(context))
            .ceil()
            .clamp(64, 512),
        color: colorScheme.primary,
        fit: BoxFit.contain,
      ),
      title: context.l10n.appName,
      titleSize: 26,
      message: context.l10n.setupDownloadInFlac,
      child: _backupRestored
          ? _buildRestoredNote(colorScheme, fontSize: 13)
          : DesktopPushButton(
              label: context.l10n.setupRestoreBackup,
              busy: _restoringBackup,
              onPressed: _isLoading ? null : _restoreBackup,
            ),
    );
  }

  Widget _buildDesktopLanguageStep(ColorScheme colorScheme) {
    final languages = supportedLanguageChoices;
    final index = languages.indexWhere((lang) => lang.$1 == _selectedLocale);
    return DesktopStep(
      leading: const DesktopStepGlyph(Icon(CupertinoIcons.globe)),
      title: context.l10n.setupLanguageTitle,
      message: context.l10n.setupLanguageDescription,
      child: SettingsFormPopUp.outlined(
        semanticLabel: context.l10n.setupLanguageTitle,
        labels: [
          for (final lang in languages)
            lang.$1 == 'system'
                ? context.l10n.setupLanguageSystemDefault
                : lang.$2,
        ],
        selectedIndex: index < 0 ? 0 : index,
        onChanged: (chosen) => _onLanguageSelected(languages[chosen].$1),
      ),
    );
  }

  Widget _buildDesktopDirectoryStep(ColorScheme colorScheme) {
    final directory = _selectedDirectory;
    return DesktopStep(
      leading: const DesktopStepGlyph(Icon(CupertinoIcons.folder_badge_plus)),
      title: context.l10n.setupFolderChoose,
      message: context.l10n.setupFolderDescription,
      child: Column(
        children: [
          if (directory != null)
            Row(
              children: [
                Expanded(child: _DesktopPathField(path: directory)),
                const SizedBox(width: 8),
                DesktopPushButton(
                  label: context.l10n.setupChangeFolderTooltip,
                  onPressed: _isLoading ? null : _selectDirectory,
                ),
              ],
            )
          else
            DesktopPushButton(
              label: context.l10n.setupSelectFolder,
              onPressed: _isLoading ? null : _selectDirectory,
            ),
          // Says what else choosing this folder does, once it does.
          if (_folderIsOwnChoice)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  context.l10n.setupFolderLibraryNote,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    height: 1.3,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          const ExtensionStorageSetting(panel: true),
        ],
      ),
    );
  }
}

/// The chosen folder as a read-only field with a thin border.
class _DesktopPathField extends StatelessWidget {
  const _DesktopPathField({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      constraints: BoxConstraints(
        minHeight: MediaQuery.textScalerOf(
          context,
        ).scale(_desktopControlHeight),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.onSurface.withValues(alpha: 0.15)),
      ),
      child: Row(
        children: [
          Icon(CupertinoIcons.folder, size: 15, color: colors.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              path,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
