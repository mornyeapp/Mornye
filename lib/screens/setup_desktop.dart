part of 'setup_screen.dart';

/// Widest the Mornye computer setup column gets, a panel's reading width.
const double _desktopColumnWidth = 440;

/// Tallest the Mornye computer setup panel gets, so the buttons stay close
/// to the step instead of at the bottom of a tall window.
const double _desktopPanelHeight = 380;

/// Height of the Mornye computer setup's push buttons and fields.
const double _desktopControlHeight = 28;

/// Setup on a Mornye computer: one centered panel of small type, a glyph,
/// a bold title, a gray note and push buttons at the bottom right.
extension _SetupScreenDesktop on _SetupScreenState {
  Widget _buildDesktopPanel(ColorScheme colorScheme) {
    final isLastStep = _currentStep >= _totalSteps - 1;
    final canGoOn = isLastStep
        ? !_isLoading && _selectedDirectory != null
        : !_isLoading && _isStepCompleted(_currentStep);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: _desktopColumnWidth,
            maxHeight: _desktopPanelHeight,
          ),
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _buildDesktopWelcomeStep(colorScheme),
                    _buildDesktopLanguageStep(colorScheme),
                    _buildDesktopDirectoryStep(colorScheme),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  _DesktopStepDots(step: _currentStep, count: _totalSteps),
                  const Spacer(),
                  if (_currentStep > 0) ...[
                    _DesktopPushButton(
                      label: MaterialLocalizations.of(
                        context,
                      ).backButtonTooltip,
                      onPressed: _isLoading ? null : _prevPage,
                    ),
                    const SizedBox(width: 12),
                  ],
                  _DesktopPushButton(
                    accent: true,
                    busy: isLastStep && _isLoading,
                    label: isLastStep
                        ? context.l10n.setupGetStarted
                        : context.l10n.setupNext,
                    onPressed: canGoOn
                        ? (isLastStep ? _completeSetup : _nextPage)
                        : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopWelcomeStep(ColorScheme colorScheme) {
    const logoSize = 64.0;
    return _DesktopStep(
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
    );
  }

  Widget _buildDesktopLanguageStep(ColorScheme colorScheme) {
    final languages = supportedLanguageChoices;
    final index = languages.indexWhere((lang) => lang.$1 == _selectedLocale);
    return _DesktopStep(
      leading: _DesktopStepGlyph(CupertinoIcons.globe),
      title: context.l10n.setupLanguageTitle,
      message: context.l10n.setupLanguageDescription,
      child: _DesktopPopUpButton(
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
    return _DesktopStep(
      leading: _DesktopStepGlyph(CupertinoIcons.folder_badge_plus),
      title: context.l10n.setupFolderChoose,
      message: context.l10n.setupFolderDescription,
      child: Column(
        children: [
          if (directory != null)
            Row(
              children: [
                Expanded(child: _DesktopPathField(path: directory)),
                const SizedBox(width: 8),
                _DesktopPushButton(
                  label: context.l10n.setupChangeFolderTooltip,
                  onPressed: _isLoading ? null : _selectDirectory,
                ),
              ],
            )
          else
            _DesktopPushButton(
              label: context.l10n.setupSelectFolder,
              onPressed: _isLoading ? null : _selectDirectory,
            ),
          const ExtensionStorageSetting(panel: true),
        ],
      ),
    );
  }
}

/// One step of the desktop panel, centered: [leading], a bold title, a gray
/// note and the step's control.
class _DesktopStep extends StatelessWidget {
  const _DesktopStep({
    required this.leading,
    required this.title,
    required this.message,
    this.titleSize = 17,
    this.child,
  });

  final Widget leading;
  final String title;
  final double titleSize;
  final String message;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              leading,
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (child case final child?) ...[
                const SizedBox(height: 20),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A step's small gray glyph, as the Repo's first form shows.
class _DesktopStepGlyph extends StatelessWidget {
  const _DesktopStepGlyph(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Icon(
    icon,
    size: 40,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// Where setup stands, as small dots: the current step in the accent.
class _DesktopStepDots extends StatelessWidget {
  const _DesktopStepDots({required this.step, required this.count});

  final int step;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: '${step + 1}/$count',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Padding(
              padding: EdgeInsetsDirectional.only(end: i < count - 1 ? 6 : 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == step
                      ? colors.primary
                      : colors.onSurface.withValues(alpha: 0.2),
                ),
                child: const SizedBox.square(dimension: 6),
              ),
            ),
        ],
      ),
    );
  }
}

/// A push button: a small gray capsule, or the accent one for the default
/// action. A press dims it.
class _DesktopPushButton extends StatelessWidget {
  const _DesktopPushButton({
    required this.label,
    required this.onPressed,
    this.accent = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool accent;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final enabled = onPressed != null;
    // White on the accent in both themes, as a default push button.
    final foreground = accent
        ? Colors.white
        : colors.onSurface.withValues(alpha: enabled ? 1 : 0.35);
    final fill = accent
        ? colors.primary
        : colors.onSurface.withValues(alpha: dark ? 0.10 : 0.06);
    return CupertinoButton(
      onPressed: onPressed,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      minimumSize: Size(
        72,
        MediaQuery.textScalerOf(context).scale(_desktopControlHeight),
      ),
      borderRadius: BorderRadius.circular(_desktopControlHeight / 2),
      color: fill,
      disabledColor: accent
          ? colors.primary.withValues(alpha: 0.4)
          : colors.onSurface.withValues(alpha: dark ? 0.06 : 0.04),
      pressedOpacity: 0.6,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            AppLoadingIndicator(size: 13, strokeWidth: 2, color: foreground),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              fontWeight: accent ? FontWeight.w600 : FontWeight.w400,
              color: foreground,
            ),
          ),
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

/// A pop-up button with a thin border: the chosen option and the up and
/// down chevrons, opening the options as a menu on press.
class _DesktopPopUpButton extends StatefulWidget {
  const _DesktopPopUpButton({
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    required this.semanticLabel,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final String semanticLabel;

  @override
  State<_DesktopPopUpButton> createState() => _DesktopPopUpButtonState();
}

class _DesktopPopUpButtonState extends State<_DesktopPopUpButton> {
  static const double _height = 24;
  static const double _textInset = 10;

  bool _open = false;

  Future<void> _choose(BuildContext button) async {
    if (_open) return;
    setState(() => _open = true);
    // A native pop-up opens with the chosen row over the button's text.
    final box = button.findRenderObject() as RenderBox?;
    final row = widget.selectedIndex.clamp(0, widget.labels.length - 1);
    final anchor = box == null || !box.hasSize
        ? null
        : box.localToGlobal(
                Offset(
                  _textInset - compactMenuCheckedTextStart,
                  (box.size.height - compactMenuRowHeight) / 2 -
                      compactMenuVerticalPadding -
                      row * compactMenuRowHeight,
                ),
              ) &
              Size.zero;
    final chosen = await showMornyeContextMenu<int>(
      context: button,
      anchor: anchor,
      builder: (menuContext) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            for (final (index, label) in widget.labels.indexed)
              MornyeMenuAction(
                icon: null,
                label: label,
                selected: index == widget.selectedIndex,
                onPressed: () => Navigator.pop(menuContext, index),
              ),
          ],
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (chosen != null && chosen != widget.selectedIndex) {
      widget.onChanged(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final index = widget.selectedIndex;
    final label = index >= 0 && index < widget.labels.length
        ? widget.labels[index]
        : '';
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      value: label,
      excludeSemantics: true,
      child: Builder(
        builder: (button) => CompactMenuPress(
          onOpen: () => _choose(button),
          builder: (context, onPressed) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: Container(
              constraints: BoxConstraints(
                minWidth: 200,
                minHeight: MediaQuery.textScalerOf(context).scale(_height),
              ),
              padding: const EdgeInsetsDirectional.only(
                start: _textInset,
                end: 8,
              ),
              decoration: BoxDecoration(
                // Darker while its menu is open, as a held native button.
                color: colors.onSurface.withValues(alpha: _open ? 0.08 : 0),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: colors.onSurface.withValues(alpha: 0.15),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Icon(
                    CupertinoIcons.chevron_up_chevron_down,
                    size: 12,
                    color: colors.onSurfaceVariant,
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
