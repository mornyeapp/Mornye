import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/local_player_api.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

class KeyboardShortcutsPage extends ConsumerStatefulWidget {
  const KeyboardShortcutsPage({super.key, this.platform});

  /// Overrides the host platform, which decides Command or Control.
  final TargetPlatform? platform;

  @override
  ConsumerState<KeyboardShortcutsPage> createState() =>
      _KeyboardShortcutsPageState();
}

typedef _Row = (String, DesktopCommand?, List<SingleActivator>);

class _KeyboardShortcutsPageState extends ConsumerState<KeyboardShortcutsPage> {
  bool _global = false;

  @override
  Widget build(BuildContext context) {
    final platform = widget.platform;
    final l10n = context.l10n;
    final showStore = ref.watch(
      settingsProvider.select((s) => s.showExtensionStore),
    );
    final tabs = desktopDestinationTabs(
      showStore: showStore,
      showRadio: ref.watch(settingsProvider.select((s) => s.showsRadioTab)),
    );
    // With an external player the player's keys do nothing; leave them out.
    final player = ref.watch(playerUiEnabledProvider);
    final global = _global && player;
    return MornyeSettingsTheme(
      child: Scaffold(
        body: ListenableBuilder(
          listenable: Listenable.merge([desktopBindings, localPlayerApi]),
          builder: (context, _) {
            List<SingleActivator> keys(DesktopCommand command) =>
                desktopCommandShortcuts(command, platform);
            // Search and Settings also have their own command, listed in one row
            // with the destination's number.
            List<SingleActivator> tabKeys(ShellTab tab) => [
              if (tab == ShellTab.search) ...keys(DesktopCommand.search),
              if (tab == ShellTab.settings) ...keys(DesktopCommand.settings),
              if (tabs.indexOf(tab) < 6)
                desktopDestinationShortcut(tabs.indexOf(tab) + 1, platform),
            ];
            String tabLabel(ShellTab tab) => switch (tab) {
              ShellTab.home => l10n.navHome,
              ShellTab.library => l10n.navLibrary,
              ShellTab.radio => l10n.navRadio,
              ShellTab.repository => l10n.navStore,
              ShellTab.search => l10n.mornyeSearch,
              ShellTab.settings => l10n.navSettings,
            };

            _Row row(String title, DesktopCommand command) => (
              title,
              command,
              global ? [?desktopBindings.globalKey(command)] : keys(command),
            );
            final controls = [
              row(l10n.desktopMenuPlayPause, DesktopCommand.playPause),
              row(l10n.nowPlayingNextTrack, DesktopCommand.next),
              row(l10n.nowPlayingPreviousTrack, DesktopCommand.previous),
              row(l10n.desktopVolumeUp, DesktopCommand.volumeUp),
              row(l10n.desktopVolumeDown, DesktopCommand.volumeDown),
              row(l10n.actionShuffle, DesktopCommand.shuffle),
              row(l10n.desktopRepeat, DesktopCommand.repeat),
              if (global) row(l10n.nowPlayingTabLyrics, DesktopCommand.lyrics),
            ];
            final sections = <(String, List<_Row>)>[
              if (global)
                (l10n.desktopMenuControls, controls)
              else ...[
                (
                  l10n.desktopMenuFile,
                  [
                    row(l10n.openAudioFiles, DesktopCommand.openAudioFiles),
                    row(l10n.openAudioFolder, DesktopCommand.openAudioFolder),
                  ],
                ),
                if (player) (l10n.desktopMenuControls, controls),
                (
                  l10n.desktopShortcutsNavigation,
                  [
                    for (final tab in tabs)
                      (
                        tabLabel(tab),
                        switch (tab) {
                          ShellTab.search => DesktopCommand.search,
                          ShellTab.settings => DesktopCommand.settings,
                          _ => null,
                        },
                        tabKeys(tab),
                      ),
                    row(
                      MaterialLocalizations.of(context).backButtonTooltip,
                      DesktopCommand.back,
                    ),
                    row(l10n.desktopShortcutForward, DesktopCommand.forward),
                    row(l10n.desktopMenuRefresh, DesktopCommand.refresh),
                    (
                      l10n.desktopShortcutDismiss,
                      null,
                      keys(DesktopCommand.dismiss),
                    ),
                  ],
                ),
                (
                  l10n.desktopMenuView,
                  [
                    if (player) ...[
                      row(l10n.nowPlayingTabLyrics, DesktopCommand.lyrics),
                      row(l10n.nowPlayingUpNext, DesktopCommand.upNext),
                    ],
                    // The Mornye sidebar always shows.
                    if (!context.isMornye)
                      row(
                        l10n.desktopShortcutToggleSidebar,
                        DesktopCommand.toggleSidebar,
                      ),
                    if (player)
                      row(
                        l10n.desktopMenuMiniPlayer,
                        DesktopCommand.miniPlayer,
                      ),
                    row(
                      l10n.desktopWindowFullscreen,
                      DesktopCommand.fullScreen,
                    ),
                    row(
                      l10n.desktopWindowBorderless,
                      DesktopCommand.borderless,
                    ),
                  ],
                ),
              ],
            ];

            return CustomScrollView(
              slivers: [
                AppSliverHeader.page(title: l10n.settingsKeyboardShortcuts),
                if (player)
                  SliverLayoutInfoBuilder<double>(
                    select: (constraints) => constraints.crossAxisExtent,
                    builder: (context, width) => SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: settingsHorizontalInset(context, width),
                        vertical: 8,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            SettingsSegmentedChoice<bool>(
                              options: [
                                SettingsSegmentOption(
                                  value: false,
                                  label: l10n.desktopLocalKeys,
                                ),
                                SettingsSegmentOption(
                                  value: true,
                                  label: l10n.desktopGlobalKeys,
                                ),
                              ],
                              selected: global,
                              onChanged: (value) =>
                                  setState(() => _global = value),
                            ),
                            if (global)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  l10n.desktopGlobalHint,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                for (final (title, rows) in sections)
                  ...settingsSectionSlivers(
                    title: title,
                    children: [
                      for (final (label, command, activators) in rows)
                        SettingsItem(
                          title: label,
                          subtitle:
                              global &&
                                  command != null &&
                                  desktopBindings.failed(command)
                              ? l10n.desktopKeyUnavailable
                              : null,
                          showDivider: label != rows.last.$1,
                          onTap: command == null
                              ? null
                              : () => showAppDialog<void>(
                                  context: context,
                                  builder: (_) => _ShortcutEditor(
                                    title: label,
                                    command: command,
                                    global: global,
                                    platform: platform,
                                  ),
                                ),
                          trailing:
                              global &&
                                  command != null &&
                                  desktopBindings.portalLabel(command) != null
                              ? Text(desktopBindings.portalLabel(command)!)
                              : _ShortcutKeys(
                                  activators: activators,
                                  platform: platform,
                                ),
                        ),
                    ],
                  ),
                if (player) ..._apiSection(context),
                const NavBarSliverSpacer(),
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _apiSection(BuildContext context) {
    final l10n = context.l10n;
    final state = localPlayerApi.value;
    final running = state == LocalPlayerStatus.running;
    return settingsSectionSlivers(
      title: 'Stream Deck',
      children: [
        SettingsSwitchItem(
          title: l10n.desktopPlayerApi,
          subtitle: switch (state) {
            LocalPlayerStatus.unavailable => l10n.desktopPlayerApiError,
            LocalPlayerStatus.running => LocalPlayerApi.address,
            _ => l10n.desktopPlayerApiHint,
          },
          value: state != LocalPlayerStatus.off,
          showDivider: running,
          onChanged: state == LocalPlayerStatus.starting
              ? null
              : localPlayerApi.enable,
        ),
        if (running) ...[
          SettingsItem(
            title: l10n.desktopCopyToken,
            onTap: () async {
              final copied = await localPlayerApi.copyToken();
              if (context.mounted) {
                showAppSnackBar(
                  context,
                  content: Text(
                    copied
                        ? l10n.trackCopiedToClipboard
                        : l10n.desktopTokenError,
                  ),
                );
              }
            },
          ),
          SettingsItem(
            title: l10n.desktopRotateToken,
            showDivider: false,
            onTap: () async {
              if (await showAppConfirmDialog(
                context,
                title: l10n.desktopRotateToken,
                message: l10n.desktopRotateHint,
                confirmLabel: l10n.desktopRotateToken,
              )) {
                await localPlayerApi.rotate();
              }
            },
          ),
        ],
      ],
    );
  }
}

class _ShortcutEditor extends StatefulWidget {
  const _ShortcutEditor({
    required this.title,
    required this.command,
    required this.global,
    this.platform,
  });
  final String title;
  final DesktopCommand command;
  final bool global;
  final TargetPlatform? platform;

  @override
  State<_ShortcutEditor> createState() => _ShortcutEditorState();
}

class _ShortcutEditorState extends State<_ShortcutEditor> {
  SingleActivator? _key;
  PhysicalKeyboardKey? _physical;
  ShortcutProblem? _problem;
  bool _saving = false;

  /// Tab moved the focus to a button, which then takes Enter and Space.
  bool _onButton = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_capture);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) desktopBindings.recording = true;
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_capture);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      desktopBindings.recording = false;
    });
    super.dispose();
  }

  KeyEventResult _capture(KeyEvent event) {
    if (_saving || ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) Navigator.pop(context);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab) {
      _onButton = true;
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (_onButton &&
        const [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.numpadEnter,
          LogicalKeyboardKey.space,
        ].contains(event.logicalKey) &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final trigger = event.logicalKey;
    if (trigger == LogicalKeyboardKey.enter && _key != null) {
      _save();
      return KeyEventResult.handled;
    }
    if (LogicalKeyboardKey.collapseSynonyms({trigger}).any(
      (k) => const [
        LogicalKeyboardKey.control,
        LogicalKeyboardKey.alt,
        LogicalKeyboardKey.meta,
        LogicalKeyboardKey.shift,
      ].contains(k),
    )) {
      return KeyEventResult.handled;
    }
    final key = SingleActivator(
      trigger,
      control: keyboard.isControlPressed,
      meta: keyboard.isMetaPressed,
      alt: keyboard.isAltPressed,
      shift: keyboard.isShiftPressed,
    );
    setState(() {
      _problem = DesktopBindings.allowed(key, global: widget.global)
          ? null
          : ShortcutProblem.reserved;
      _key = _problem == null ? key : null;
      _physical = event.physicalKey;
    });
    return KeyEventResult.handled;
  }

  Future<void> _save({bool clear = false, bool reset = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    final problem = await desktopBindings.assign(
      widget.command,
      clear ? null : _key,
      global: widget.global,
      physical: _physical,
      reset: reset,
      platform: widget.platform,
    );
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _problem = problem;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final current = widget.global
        ? desktopBindings.globalKey(widget.command)
        : desktopCommandShortcut(widget.command, widget.platform);
    return AppAlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(switch (_problem) {
            ShortcutProblem.reserved => l10n.desktopKeyReserved,
            ShortcutProblem.duplicate => l10n.desktopKeyConflict,
            ShortcutProblem.unavailable => l10n.desktopKeyUnavailable,
            null => l10n.desktopRecordKey,
          }),
          const SizedBox(height: 12),
          _ShortcutKeys(
            activators: [?(_key ?? current)],
            platform: widget.platform,
          ),
        ],
      ),
      actions: [
        if (!widget.global && desktopBindings.customized(widget.command))
          AppDialogAction(
            onPressed: _saving ? null : () => _save(reset: true),
            child: Text(l10n.libraryFilterReset),
          ),
        if (current != null)
          AppDialogAction(
            onPressed: _saving ? null : () => _save(clear: true),
            child: Text(l10n.dialogClear),
          ),
        AppDialogAction(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          isDefault: true,
          onPressed: _saving || _key == null ? null : () => _save(),
          child: Text(l10n.dialogSave),
        ),
      ],
    );
  }
}

class _ShortcutKeys extends StatelessWidget {
  const _ShortcutKeys({required this.activators, this.platform});

  final List<SingleActivator> activators;
  final TargetPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      activators.isEmpty
          ? context.l10n.desktopUnassigned
          : activators
                .map((activator) => desktopShortcutLabel(activator, platform))
                .join('  ·  '),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
