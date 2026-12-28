import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/app_crash_banner.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/runtime_profile_provider.dart'
    show mornyeGlassLevelProvider;
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/user_facing_error.dart' show isRateLimitMessage;
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart' show MenuKind;
import 'package:mornye/utils/ordered_range_selection.dart';

part 'log_screen_widgets.dart';

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  String _selectedLevel = 'ALL';
  String _searchQuery = '';
  bool _autoScroll = true;
  bool _selectionMode = false;
  final Set<LogEntry> _selectedEntries = <LogEntry>{};
  LogEntry? _selectionAnchor;
  int? _logUpdateFrame;
  int _scrollGeneration = 0;

  /// Whether the reader scrolled away from the newest row: more than
  /// [_readingFrom] of the list is below the screen.
  bool _reading = false;
  static const double _readingFrom = 24;

  final List<String> _levels = ['ALL', 'DEBUG', 'INFO', 'WARN', 'ERROR'];

  @override
  void initState() {
    super.initState();
    LogBuffer().addListener(_onLogUpdate);
    LogBuffer().startNativeLogPolling();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    LogBuffer().removeListener(_onLogUpdate);
    LogBuffer().stopNativeLogPolling();
    final frame = _logUpdateFrame;
    if (frame != null) WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onLogUpdate() {
    if (_logUpdateFrame != null) return;
    // A burst of Dart logs can notify once per entry. Read the final buffer
    // once before the next frame, including selection pruning and tailing.
    _logUpdateFrame = WidgetsBinding.instance.scheduleFrameCallback((_) {
      _logUpdateFrame = null;
      if (!mounted) return;
      if (_selectionMode) {
        final currentEntries = LogBuffer().entries.toSet();
        _selectedEntries.removeWhere(
          (entry) => !currentEntries.contains(entry),
        );
        if (_selectedEntries.isEmpty) {
          _selectionMode = false;
          _selectionAnchor = null;
        } else if (!_selectedEntries.contains(_selectionAnchor)) {
          _selectionAnchor = _selectedEntries.last;
        }
      }
      setState(() {});
      if (_autoScroll && !_reading && _scrollController.hasClients) {
        _scrollToLatest(++_scrollGeneration);
      }
    });
  }

  void _onScroll() {
    final position = _scrollController.position;
    if (position.userScrollDirection == ScrollDirection.idle) return;
    _scrollGeneration++;
    // A reader who scrolled away from the newest row is left there; the
    // page follows again once they are back at it.
    _reading = position.extentAfter > _readingFrom;
  }

  /// Turning it on takes the reader back to the newest row at once.
  void _toggleAutoScroll() {
    setState(() => _autoScroll = !_autoScroll);
    if (!_autoScroll) return;
    _reading = false;
    if (_scrollController.hasClients) _scrollToLatest(++_scrollGeneration);
  }

  Future<void> _scrollToLatest(int generation) async {
    final jump = MediaQuery.disableAnimationsOf(context);
    await WidgetsBinding.instance.endOfFrame;
    while (mounted &&
        generation == _scrollGeneration &&
        _autoScroll &&
        !_reading &&
        !_selectionMode &&
        _scrollController.hasClients) {
      final position = _scrollController.position;
      if (position.extentAfter <= 0.5) return;
      if (jump) {
        position.jumpTo(position.maxScrollExtent);
      } else {
        await position.animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      }
      // A lazy list refines its extent as new multiline rows are laid out.
      // Follow that estimate until the final row is actually visible.
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  List<LogEntry> get _filteredLogs {
    return LogBuffer().filter(
      level: _selectedLevel,
      search: _searchQuery.isEmpty ? null : _searchQuery,
    );
  }

  Future<String> _exportLogs() => LogBuffer().exportWithDeviceInfo(
    glassLevel: ProviderScope.containerOf(
      context,
      listen: false,
    ).read(mornyeGlassLevelProvider).name,
  );

  void _copyLogs() async {
    final logs = await _exportLogs();
    Clipboard.setData(ClipboardData(text: logs));
    if (mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.logCopied),
        duration: const Duration(seconds: 2),
      );
    }
  }

  void _enterSelectionMode(LogEntry entry) {
    setState(() {
      _selectionMode = true;
      _autoScroll = false;
      _selectedEntries.add(entry);
      _selectionAnchor = entry;
    });
  }

  void _toggleEntrySelection(LogEntry entry) {
    if (!_selectionMode) return;
    setState(() {
      _selectionAnchor = toggleOrderedSelection(
        selected: _selectedEntries,
        target: entry,
      );
      if (_selectedEntries.isEmpty) _selectionMode = false;
    });
  }

  void _selectRangeTo(LogEntry entry) {
    setState(() {
      _selectionMode = true;
      _autoScroll = false;
      _selectionAnchor = addOrderedSelectionRange(
        selected: _selectedEntries,
        visibleItems: _filteredLogs,
        target: entry,
        anchor: _selectionAnchor,
      );
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _selectionMode = false;
      _selectedEntries.clear();
      _selectionAnchor = null;
    });
  }

  void _toggleSelectAllVisible() {
    final visibleLogs = _filteredLogs;
    final allVisibleSelected =
        visibleLogs.isNotEmpty && visibleLogs.every(_selectedEntries.contains);
    setState(() {
      if (allVisibleSelected) {
        _selectedEntries.removeAll(visibleLogs);
      } else {
        _selectedEntries.addAll(visibleLogs);
      }
      _selectionMode = _selectedEntries.isNotEmpty;
      _selectionAnchor = _selectedEntries.isEmpty
          ? null
          : allVisibleSelected
          ? _selectedEntries.last
          : visibleLogs.lastOrNull;
    });
  }

  Future<void> _copySelectedLogs() async {
    final selectedInUserOrder = _selectedEntries.toList(growable: false);
    if (selectedInUserOrder.isEmpty) return;
    await Clipboard.setData(
      ClipboardData(text: formatLogEntries(selectedInUserOrder)),
    );
    if (!mounted) return;
    _exitSelectionMode();
    showAppSnackBar(
      context,
      content: Text(context.l10n.logCopied),
      duration: const Duration(seconds: 2),
    );
  }

  void _shareLogs() async {
    final subject = context.l10n.logShareSubject(context.l10n.appName);
    final logs = await _exportLogs();
    SharePlus.instance.share(ShareParams(text: logs, subject: subject));
  }

  void _shareSelectedLogs() {
    final selectedInUserOrder = _selectedEntries.toList(growable: false);
    if (selectedInUserOrder.isEmpty) return;
    SharePlus.instance.share(
      ShareParams(
        text: formatLogEntries(selectedInUserOrder),
        subject: context.l10n.logShareSubject(context.l10n.appName),
      ),
    );
  }

  Future<void> _clearLogs() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.logClearLogsTitle,
      message: context.l10n.logClearLogsMessage,
      confirmLabel: context.l10n.dialogClear,
      cancelIsDefault: true,
      destructive: true,
    );
    if (!confirmed) return;
    _selectionMode = false;
    _selectedEntries.clear();
    _selectionAnchor = null;
    LogBuffer().clear();
  }

  Future<void> _showLevelPicker(BuildContext context) async {
    final level = await showAppBottomSheet<String>(
      context: context,
      title: context.l10n.logFilterLevel,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroup(
          children: [
            for (final level in _levels)
              SettingsItem(
                title: _levelLabel(context, level),
                selected: level == _selectedLevel,
                trailing: SettingsChoiceMark(selected: level == _selectedLevel),
                showDivider: level != _levels.last,
                onTap: () => Navigator.pop(sheetContext, level),
              ),
          ],
        ),
      ),
    );
    if (level != null && mounted) setState(() => _selectedLevel = level);
  }

  // Level names stay as the entries print them; only "all" is a word.
  String _levelLabel(BuildContext context, String level) =>
      level == 'ALL' ? context.l10n.logLevelAll : level;

  Color _getLevelColor(String level, ColorScheme colorScheme) {
    switch (level) {
      case 'ERROR':
      case 'FATAL':
        return colorScheme.error;
      case 'WARN':
        return colorScheme.tertiary;
      case 'INFO':
        return colorScheme.primary;
      case 'DEBUG':
      default:
        return colorScheme.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final logs = _filteredLogs;
    final isFiltered = _selectedLevel != 'ALL' || _searchQuery.isNotEmpty;

    return MornyeSettingsTheme(
      child: PopScope(
        canPop: !_selectionMode,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && _selectionMode) _exitSelectionMode();
        },
        child: Scaffold(
          body: CustomScrollView(
            controller: _scrollController,
            slivers: [
              AppSliverHeader.page(
                title: _selectionMode
                    ? context.l10n.selectionSelected(_selectedEntries.length)
                    : context.l10n.logTitle,
                leading: _selectionMode
                    ? AppIconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        icon: const AppIcon.adaptive(Icons.close),
                        onPressed: _exitSelectionMode,
                      )
                    : null,
                actions: _selectionMode
                    ? [
                        AppIconButton(
                          icon: AppIcon(
                            logs.isNotEmpty &&
                                    logs.every(_selectedEntries.contains)
                                ? Icons.deselect
                                : Icons.select_all,
                          ),
                          tooltip:
                              logs.isNotEmpty &&
                                  logs.every(_selectedEntries.contains)
                              ? context.l10n.actionDeselect
                              : context.l10n.actionSelectAll,
                          onPressed: _toggleSelectAllVisible,
                        ),
                        AppIconButton(
                          icon: const AppIcon.adaptive(Icons.copy),
                          tooltip: context.l10n.logCopyLogs,
                          onPressed: _selectedEntries.isEmpty
                              ? null
                              : _copySelectedLogs,
                        ),
                        AppIconButton(
                          icon: const AppIcon.adaptive(Icons.share),
                          tooltip: context.l10n.logShareLogs,
                          onPressed: _selectedEntries.isEmpty
                              ? null
                              : _shareSelectedLogs,
                        ),
                      ]
                    : [
                        AppIconButton(
                          icon: AppIcon.adaptive(
                            _autoScroll
                                ? Icons.vertical_align_bottom
                                : Icons.vertical_align_center,
                          ),
                          tooltip: _autoScroll
                              ? context.l10n.logAutoScrollOn
                              : context.l10n.logAutoScrollOff,
                          onPressed: _toggleAutoScroll,
                        ),
                        AppIconButton(
                          icon: const AppIcon.adaptive(Icons.copy),
                          tooltip: context.l10n.logCopyLogs,
                          onPressed: _copyLogs,
                        ),
                        AppMenuButton<String>(
                          icon: const AppIcon.adaptive(Icons.more_vert),
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).showMenuTooltip,
                          onSelected: (value) async {
                            switch (value) {
                              case 'share':
                                _shareLogs();
                                break;
                              case 'clear':
                                await _clearLogs();
                                break;
                            }
                          },
                          items: [
                            AppMenuItem(
                              value: 'share',
                              label: context.l10n.logShareLogs,
                              leading: const AppIcon.adaptive(Icons.share),
                            ),
                            AppMenuItem(
                              value: 'clear',
                              label: context.l10n.logClearLogs,
                              leading: const AppIcon.adaptive(
                                Icons.delete_outline,
                              ),
                              kind: MenuKind.asks,
                            ),
                          ],
                        ),
                      ],
              ),

              const SliverToBoxAdapter(child: AppCrashBanner(diagnostic: true)),
              ...settingsSectionSlivers(
                title: context.l10n.logFilterSection,
                children: [
                  if (MornyeSettingsForm.of(context))
                    SettingsFormChoiceRow(
                      title: context.l10n.logFilterLevel,
                      labels: [
                        for (final level in _levels)
                          _levelLabel(context, level),
                      ],
                      selectedIndex: _levels.indexOf(_selectedLevel),
                      onChanged: (index) =>
                          setState(() => _selectedLevel = _levels[index]),
                      note: context.l10n.logFilterBySeverity,
                    )
                  else if (context.isMornye && !isDesktopPlatform)
                    SettingsItem(
                      icon: Icons.filter_list,
                      title: context.l10n.logFilterLevel,
                      subtitle: _levelLabel(context, _selectedLevel),
                      onTap: () => _showLevelPicker(context),
                    )
                  else
                    Padding(
                      padding: settingsRowPadding(
                        context,
                        const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      child: Row(
                        children: [
                          if (!MornyeSettingsTheme.desktopList(context)) ...[
                            AppIcon(
                              Icons.filter_list,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 16),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.l10n.logFilterLevel,
                                  style: Theme.of(context).textTheme.bodyLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  context.l10n.logFilterBySeverity,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          ExpressiveButton(
                            tonal: true,
                            onPressed: () => _showLevelPicker(context),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsetsDirectional.only(
                                start: 16,
                                end: 10,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                Text(
                                  _levelLabel(context, _selectedLevel),
                                  style: TextStyle(
                                    color: _selectedLevel == 'ALL'
                                        ? null
                                        : _getLevelColor(
                                            _selectedLevel,
                                            colorScheme,
                                          ),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Icon(
                                  context.adaptiveIcon(Icons.arrow_drop_down),
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (context.isMornye &&
                      isDesktopPlatform &&
                      !MornyeSettingsForm.of(context) &&
                      !MornyeSettingsTheme.desktopList(context))
                    Divider(
                      height: 1,
                      indent: 56,
                      endIndent: 20,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                    ),
                  Padding(
                    padding: settingsRowPadding(
                      context,
                      EdgeInsets.symmetric(
                        horizontal: context.isMornye ? 16 : 20,
                        vertical: 12,
                      ),
                    ),
                    child: AppSearchField(
                      compact:
                          MornyeSettingsForm.of(context) ||
                          MornyeSettingsTheme.desktopList(context),
                      controller: _searchController,
                      hintText: context.l10n.logSearchHint,
                      clearTooltip: context.l10n.logClearSearch,
                      onClear: () => setState(() => _searchQuery = ''),
                      onChanged: (value) =>
                          setState(() => _searchQuery = value),
                    ),
                  ),
                ],
              ),

              SliverToBoxAdapter(
                child: SettingsSectionHeader(
                  title: isFiltered
                      ? context.l10n.logEntriesFiltered(logs.length)
                      : context.l10n.logEntries(logs.length),
                ),
              ),

              SliverToBoxAdapter(
                child: _LogSummaryCard(logs: LogBuffer().entries),
              ),

              // The desktop Settings form says it as a note on its column.
              logs.isEmpty && MornyeSettingsForm.of(context)
                  ? SliverToBoxAdapter(
                      child: SettingsInfoCard(
                        icon: Icons.article_outlined,
                        title: isFiltered ? null : context.l10n.logNoLogsYet,
                        message: isFiltered
                            ? context.l10n.logNoFilterMatches
                            : context.l10n.logNoLogsYetSubtitle,
                      ),
                    )
                  : logs.isEmpty
                  ? SliverToBoxAdapter(
                      child: SettingsGroup(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 48,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(
                                  Icons.article_outlined,
                                  size: 48,
                                  color: colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  isFiltered
                                      ? context.l10n.logNoFilterMatches
                                      : context.l10n.logNoLogsYet,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyLarge
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                                if (!isFiltered) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    context.l10n.logNoLogsYetSubtitle,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.7),
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    )
                  : SliverLayoutInfoBuilder<double>(
                      select: (constraints) => constraints.crossAxisExtent,
                      builder: (context, width) => SliverSettingsGroup(
                        // In the desktop form the rows' text starts on the
                        // control column, under the section header.
                        margin: MornyeSettingsForm.of(context)
                            ? EdgeInsetsDirectional.fromSTEB(
                                settingsFormColumn(width).controls - 8,
                                4,
                                settingsFormColumn(width).right - 8,
                                4,
                              )
                            : EdgeInsets.symmetric(
                                horizontal: settingsHorizontalInset(
                                  context,
                                  width,
                                ),
                                vertical: 4,
                              ),
                        itemCount: logs.length,
                        itemBuilder: (context, index) {
                          final log = logs[index];
                          return _LogEntryTile(
                            entry: log,
                            levelColor: _getLevelColor(log.level, colorScheme),
                            showDivider: index < logs.length - 1,
                            selectionMode: _selectionMode,
                            selected: _selectedEntries.contains(log),
                            onTap: () => _toggleEntrySelection(log),
                            onLongPress: () => _selectionMode
                                ? _selectRangeTo(log)
                                : _enterSelectionMode(log),
                          );
                        },
                      ),
                    ),

              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }
}
