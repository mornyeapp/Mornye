import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart'
    show desktopNowPlayingOpen;
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/desktop_window_buttons.dart';
import 'package:mornye/widgets/settings_choice_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';

String desktopWindowModeLabel(BuildContext context, DesktopWindowMode mode) =>
    switch (mode) {
      DesktopWindowMode.windowed => context.l10n.desktopWindowed,
      DesktopWindowMode.fullscreen => context.l10n.desktopWindowFullscreen,
      DesktopWindowMode.borderless => context.l10n.desktopWindowBorderless,
    };

Future<void> _chooseMode(BuildContext context) async {
  final selected = await showAppBottomSheet<DesktopWindowMode>(
    context: context,
    title: context.l10n.desktopWindowMode,
    builder: (context) => SettingsGroup(
      children: [
        for (final mode in DesktopWindowMode.values)
          SettingsItem(
            title: desktopWindowModeLabel(context, mode),
            selected: desktopWindowMode.value == mode,
            trailing: SettingsChoiceMark(
              selected: desktopWindowMode.value == mode,
            ),
            showDivider: mode != DesktopWindowMode.values.last,
            onTap: () => Navigator.pop(context, mode),
          ),
      ],
    ),
  );
  if (selected == null || !context.mounted) return;
  await _applyMode(context, selected);
}

Future<void> _applyMode(BuildContext context, DesktopWindowMode mode) async {
  final changed = await setDesktopWindowMode(mode);
  if (!changed && context.mounted) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.desktopWindowModeUnavailable),
    );
  }
}

class DesktopWindowModeSetting extends StatelessWidget {
  const DesktopWindowModeSetting({super.key});

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<DesktopWindowMode>(
        valueListenable: desktopWindowMode,
        // The desktop Settings form picks the mode from a pop-up.
        builder: (context, mode, _) => MornyeSettingsForm.of(context)
            ? SettingsChoiceItem<DesktopWindowMode>(
                icon: Icons.desktop_windows_outlined,
                title: context.l10n.desktopWindowMode,
                selected: mode,
                choices: [
                  for (final mode in DesktopWindowMode.values)
                    AppChoice(
                      mode,
                      Icons.desktop_windows_outlined,
                      desktopWindowModeLabel(context, mode),
                    ),
                ],
                onSelected: (mode) => unawaited(_applyMode(context, mode)),
              )
            : SettingsItem(
                icon: Icons.desktop_windows_outlined,
                title: context.l10n.desktopWindowMode,
                subtitle: desktopWindowModeLabel(context, mode),
                onTap: () => unawaited(_chooseMode(context)),
              ),
      );
}

/// Borderless window controls stay above pages and dialogs, and so do the
/// window buttons of a windowed page without a native title bar. Fullscreen
/// keeps the entire surface for content. The mini player supplies its own
/// controls.
class DesktopWindowFrame extends ConsumerWidget {
  const DesktopWindowFrame({
    super.key,
    required this.child,
    this.showControls = true,
    this.navigatorKey,
  });

  final Widget child;
  final bool showControls;
  final GlobalKey<NavigatorState>? navigatorKey;

  void _chooseWindowMode() {
    final context = (navigatorKey ?? AppNavigationService.rootNavigatorKey)
        .currentState
        ?.overlay
        ?.context;
    if (context != null) unawaited(_chooseMode(context));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isDesktopPlatform) return child;
    final autoHide = ref.watch(
      settingsProvider.select((s) => s.borderlessTitleBarAutoHide),
    );
    return DesktopWindowModeScope(
      windowControls: showControls,
      child: ValueListenableBuilder<DesktopWindowMode>(
        valueListenable: desktopWindowMode,
        // The page color, for screens that show before or without the shell.
        child: DesktopTitleBarColor(
          color: Theme.of(context).colorScheme.surface,
          child: DesktopWindowBrightness(
            brightness: Theme.of(context).brightness,
            child: child,
          ),
        ),
        builder: (context, mode, child) {
          final borderless =
              showControls && mode == DesktopWindowMode.borderless;
          final canHide =
              borderless &&
              !MediaQuery.accessibleNavigationOf(context) &&
              autoHide != BorderlessTitleBarAutoHide.never;
          // Keep the same navigator path and only follow the player when
          // it can affect the title bar or the placement of its controls.
          return ValueListenableBuilder<bool>(
            valueListenable: canHide
                ? desktopNowPlayingOpen
                : const AlwaysStoppedAnimation(false),
            child: child,
            builder: (context, playerOpen, child) => _frame(
              context,
              child!,
              borderless: borderless,
              floating:
                  canHide &&
                  (playerOpen || autoHide == BorderlessTitleBarAutoHide.always),
            ),
          );
        },
      ),
    );
  }

  Widget _frame(
    BuildContext context,
    Widget child, {
    required bool borderless,
    required bool floating,
  }) {
    final left = Directionality.of(context) == TextDirection.rtl;
    final ownTitleBar = desktopOwnTitleBarFor(context);
    if (desktopOwnTitleBarPlatform) {
      // Dialogs, sheets and pages without a bar of their own start under
      // the window buttons; the shell takes this row back for its pages.
      final media = MediaQuery.of(context);
      child = MediaQuery(
        data: ownTitleBar
            ? media.copyWith(
                padding: media.padding.copyWith(
                  top: desktopTitleBarHeightFor(context),
                ),
              )
            : media,
        child: DesktopTopRowGestures(enabled: ownTitleBar, child: child),
      );
    }
    // The replacement title bar sits above the root navigator. Give
    // its tooltips an overlay while keeping the navigator mounted.
    return Overlay.wrap(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              if (borderless && !floating)
                _BorderlessWindowControls(onChooseMode: _chooseWindowMode)
              else
                const SizedBox.shrink(),
              Expanded(child: child),
            ],
          ),
          if (floating)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: RepaintBoundary(
                child: _AutoHideTitleBar(
                  child: _BorderlessWindowControls(
                    onChooseMode: _chooseWindowMode,
                    floating: true,
                  ),
                ),
              ),
            ),
          if (borderless)
            PositionedDirectional(
              bottom: 0,
              end: 0,
              child: MouseRegion(
                cursor: left
                    ? SystemMouseCursors.resizeDownLeft
                    : SystemMouseCursors.resizeDownRight,
                child: GestureDetector(
                  key: const ValueKey('desktop-window-resize'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) =>
                      unawaited(resizeDesktopWindow(fromLeft: left)),
                  child: Padding(
                    padding: EdgeInsets.all(context.tokens.gapXs),
                    child: AppIcon(
                      left ? Icons.south_west : Icons.south_east,
                      size: 16,
                    ),
                  ),
                ),
              ),
            ),
          // Windows puts them at the right in every language.
          if (ownTitleBar)
            const Positioned(
              top: 0,
              right: 0,
              child: RepaintBoundary(child: DesktopWindowButtons()),
            ),
        ],
      ),
    );
  }
}

/// The edge and the revealed bar share one mouse region. Crossing from one
/// to the other never starts a hide timer. Only this layer follows hover.
class _AutoHideTitleBar extends StatefulWidget {
  const _AutoHideTitleBar({required this.child});

  final Widget child;

  @override
  State<_AutoHideTitleBar> createState() => _AutoHideTitleBarState();
}

class _AutoHideTitleBarState extends State<_AutoHideTitleBar> {
  Timer? _hide;
  bool _hovered = false;
  bool _focused = false;
  bool _pressed = false;
  bool _visible = false;

  void _update() {
    _hide?.cancel();
    if (_hovered || _focused || _pressed) {
      if (!_visible) setState(() => _visible = true);
    } else if (_visible) {
      _hide = Timer(const Duration(milliseconds: 450), () {
        setState(() => _visible = false);
      });
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.effectsFast,
    );
    return MouseRegion(
      hitTestBehavior: _visible
          ? HitTestBehavior.translucent
          : HitTestBehavior.deferToChild,
      onEnter: (_) {
        _hovered = true;
        _update();
      },
      onExit: (_) {
        _hovered = false;
        _update();
      },
      child: Listener(
        onPointerDown: (_) {
          _pressed = true;
          _update();
        },
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: Stack(
          children: [
            Focus(
              canRequestFocus: false,
              onFocusChange: (focused) {
                _focused = focused;
                _update();
              },
              child: IgnorePointer(
                ignoring: !_visible,
                child: AnimatedOpacity(
                  opacity: _visible ? 1 : 0,
                  duration: fade.duration,
                  curve: fade.curve,
                  child: widget.child,
                ),
              ),
            ),
            // Reach past the 8 window pixels Windows reserves for resizing,
            // even at the smallest Interface size.
            if (!_visible)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: context.tokens.gapMd / AdaptiveUiScale.of(context),
                child: const Listener(behavior: HitTestBehavior.opaque),
              ),
          ],
        ),
      ),
    );
  }

  void _release() {
    _pressed = false;
    _update();
  }
}

class _BorderlessWindowControls extends StatelessWidget {
  const _BorderlessWindowControls({
    required this.onChooseMode,
    this.floating = false,
  });

  final VoidCallback onChooseMode;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final buttons = [
      AppIconButton(
        tooltip: context.l10n.desktopWindowMode,
        icon: const AppIcon(Icons.desktop_windows_outlined),
        onPressed: onChooseMode,
      ),
      AppIconButton(
        tooltip: desktopTooltip(
          context,
          context.l10n.desktopWindowed,
          DesktopCommand.borderless,
        ),
        icon: const AppIcon(Icons.filter_none),
        onPressed: () => unawaited(leaveDesktopWindowMode()),
      ),
      AppIconButton(
        tooltip: context.l10n.desktopMinimizeWindow,
        icon: const AppIcon(Icons.minimize),
        onPressed: minimizeDesktopWindow,
      ),
      AppIconButton(
        tooltip: context.l10n.desktopZoomWindow,
        icon: const AppIcon(Icons.crop_square),
        onPressed: zoomDesktopWindow,
      ),
      AppIconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        icon: const AppIcon(Icons.close),
        onPressed: closeDesktopWindow,
      ),
    ];
    final drag = DesktopWindowDragArea(
      frameless: true,
      zoomOnDoubleClick: true,
      child: SizedBox(
        height: context.tokens.minTouchTarget,
        width: floating ? context.tokens.minTouchTarget : null,
        child: floating
            ? AppIcon(
                Icons.drag_indicator,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              )
            : Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  context.l10n.desktopWindowBorderless,
                  style: theme.textTheme.labelLarge,
                ),
              ),
      ),
    );
    if (floating) {
      final gap = context.tokens.gapSm;
      final width =
          (buttons.length + 1) * context.tokens.minTouchTarget + 2 * gap;
      final insets = desktopNowPlayingOpen.value
          ? DesktopNowPlaying.windowControlInsets(context, width)
          : EdgeInsets.zero;
      return Padding(
        padding: insets.add(EdgeInsets.all(gap)),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh.withValues(
                alpha: 0.96,
              ),
              elevation: 2,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [drag, ...buttons],
              ),
            ),
          ),
        ),
      );
    }
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: context.tokens.gapMd),
        child: Row(
          children: [
            Expanded(child: drag),
            ...buttons,
          ],
        ),
      ),
    );
  }
}
