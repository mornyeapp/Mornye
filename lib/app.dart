import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/screens/tutorial_screen.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/app_icon_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/app_orientation.dart';
import 'package:mornye/services/app_status_bar.dart';
import 'package:mornye/services/desktop_holiday_icon.dart';
import 'package:mornye/services/frame_boost.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/link_source_presence.dart';
import 'package:mornye/services/link/sync/link_app_settings_sync.dart';
import 'package:mornye/services/link/sync/link_profile_sync.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/services/link/sync/link_sync_runner.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_scroll_physics.dart';
import 'package:mornye/theme/dynamic_color_wrapper.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/android_keyboard_lifecycle.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/computer_scrollbar.dart';
import 'package:mornye/widgets/desktop/desktop_idle_page.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart'
    show DesktopScrollbarRoom;
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopOwnTitleBarPlatform, desktopSoftwareRendering;
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_tray.dart';
import 'package:mornye/widgets/desktop/keyboard_focus_ring.dart';
import 'package:mornye/widgets/desktop/library_drop_target.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/link_pair_request_dialog.dart';
import 'package:mornye/widgets/link/link_refusal_notices.dart';
import 'package:mornye/widgets/lyrics_accessibility.dart';
import 'package:mornye/widgets/mornye_glass_preparation.dart';
import 'package:mornye/widgets/opening/app_opening.dart';
import 'package:mornye/widgets/playback_feedback.dart';
import 'package:mornye/widgets/theme_reveal.dart';
import 'package:mornye/widgets/tv/tv_idle_screen.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

String initialLocationForAppState({
  required bool isFirstLaunch,
  required bool hasCompletedTutorial,
}) {
  if (isFirstLaunch) return '/setup';
  if (!hasCompletedTutorial) return '/tutorial';
  return '/';
}

final _routerProvider = Provider<GoRouter>((ref) {
  final routingSettings = ref.watch(
    settingsProvider.select(
      (settings) => (
        isFirstLaunch: settings.isFirstLaunch,
        hasCompletedTutorial: settings.hasCompletedTutorial,
      ),
    ),
  );

  final initialLocation = initialLocationForAppState(
    isFirstLaunch: routingSettings.isFirstLaunch,
    hasCompletedTutorial: routingSettings.hasCompletedTutorial,
  );

  return GoRouter(
    navigatorKey: AppNavigationService.rootNavigatorKey,
    observers: [AppOrientationObserver()],
    initialLocation: initialLocation,
    routes: [
      GoRoute(path: '/', builder: (context, state) => const MainShell()),
      GoRoute(
        path: '/setup',
        builder: (context, state) => _tvFramed(context, const SetupScreen()),
      ),
      GoRoute(
        path: '/tutorial',
        builder: (context, state) => _tvFramed(context, const TutorialScreen()),
      ),
    ],
    // Safety net: if a deep link URL (e.g. Spotify/Deezer) somehow reaches
    // GoRouter, redirect to home instead of showing "Page Not Found".
    errorBuilder: (context, state) => const MainShell(),
  );
});

Widget _tvFramed(BuildContext context, Widget page) =>
    tvRoom(context) ? TvPageFrame(child: page) : page;

/// iOS-style fluid scroll on mobile and macOS: momentum glide + bounce instead
/// of the Android clamping stop. With [androidGlide] the bounce stays and the
/// glide between the ends is Android's. Widgets that set explicit physics
/// (queue filter PageView, bottom sheets) are unaffected.
class _FluidScrollBehavior extends _VerticalScrollbarBehavior {
  const _FluidScrollBehavior({this.androidGlide = false});

  final bool androidGlide;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => androidGlide
      ? const AndroidGlideScrollPhysics(parent: AlwaysScrollableScrollPhysics())
      : const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  bool shouldNotify(_FluidScrollBehavior oldDelegate) =>
      androidGlide != oldDelegate.androidGlide;
}

/// Desktop scrollbars serve vertical content only. Rows that scroll
/// sideways (carousels, shelves, recent cards) already show arrows and read
/// cleaner without a bar.
class _VerticalScrollbarBehavior extends MaterialScrollBehavior {
  const _VerticalScrollbarBehavior();

  /// Holiday snow falls behind what a page scrolls, on phones and tablets.
  /// A list inside another list is part of that page already.
  static Widget _snowBehind(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (child is SnowBackdrop || isDesktopPlatform || isAndroidTv) return child;
    if (axisDirectionToAxis(details.direction) == Axis.horizontal ||
        Scrollable.maybeOf(context, axis: Axis.vertical) != null) {
      return child;
    }
    return SnowBackdrop(child: child);
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => _snowBehind(
    context,
    super.buildOverscrollIndicator(context, child, details),
    details,
  );

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    // A list without overscroll effects comes here without its backdrop.
    child = _snowBehind(context, child, details);
    if (axisDirectionToAxis(details.direction) == Axis.horizontal) {
      return child;
    }
    Widget scrollbar(BuildContext context, Widget child) => isDesktopPlatform
        ? ComputerScrollbar(controller: details.controller, child: child)
        : super.buildScrollbar(context, child, details);
    return desktopOwnTitleBarPlatform
        ? DesktopScrollbarRoom(scrollbar: scrollbar, child: child)
        : scrollbar(context, child);
  }
}

/// Mobile and macOS use the fluid bounce. Windows and Linux keep Material's
/// desktop behavior: clamping physics with scrollbars. The Material style on
/// Android ([materialStyle]) bounces too, but a flick carries a list as far
/// as it does in Android's own lists.
@visibleForTesting
ScrollBehavior appScrollBehavior({
  required bool disableOverscrollEffects,
  bool materialStyle = false,
}) {
  if (disableOverscrollEffects) {
    return const _VerticalScrollbarBehavior().copyWith(overscroll: false);
  }
  if (isDesktopPlatform && defaultTargetPlatform != TargetPlatform.macOS) {
    return const _VerticalScrollbarBehavior();
  }
  return _FluidScrollBehavior(
    androidGlide:
        materialStyle && defaultTargetPlatform == TargetPlatform.android,
  );
}

/// Fades the app content in on phones and tablets after an orientation change
/// or a width change across the shell's rail breakpoint (fold/unfold,
/// split-screen resize). Flutter reflows the layout in a single frame, so
/// without this the new layout pops in. Desktop windows skip it: maximize,
/// Snap and edge drags would blink the whole window from opacity 0, and the
/// desktop shell does not use this breakpoint.
class _OrientationFade extends StatefulWidget {
  final Widget child;

  const _OrientationFade({required this.child});

  @override
  State<_OrientationFade> createState() => _OrientationFadeState();
}

class _OrientationFadeState extends State<_OrientationFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  );
  late final _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );
  Orientation? _lastOrientation;
  double? _lastWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final orientationChanged =
        _lastOrientation != null && orientation != _lastOrientation;
    final crossedRailBreakpoint =
        _lastWidth != null &&
        useNavigationRailForWidth(_lastWidth!) !=
            useNavigationRailForWidth(width);
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      if (_controller.isAnimating) _controller.value = 1;
    } else if (orientationChanged || crossedRailBreakpoint) {
      // The new layout fades in on the style's effects spring. It starts
      // from nothing on purpose: the layout under it has just changed.
      final fade = AppMotion.effects(
        context,
        const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOut),
      );
      _controller.duration = fade.duration;
      _opacity.curve = fade.curve;
      _controller.forward(from: 0);
    }
    _lastOrientation = orientation;
    _lastWidth = width;
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(opacity: _opacity, child: widget.child);
  }
}

/// The [MaterialApp.builder] of [MornyeApp]: the app-wide layers around the
/// router's [child].
@visibleForTesting
Widget buildAppContent(
  BuildContext context,
  Widget? child, {
  required bool heroAnimationsEnabled,
}) {
  Widget appContent = ThemeReveal(
    child: AppScaffoldMessenger(
      child: PlaybackFeedback(
        child: DesktopLibraryDropTarget(
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
  if (!isDesktopPlatform) {
    appContent = _OrientationFade(child: appContent);
  }
  // HeroMode only affects heroes below a *route* subtree. At this level it
  // sits above the router's Navigator, so the controller never encounters it
  // while collecting heroes. Removing the inherited controller disables
  // flights on the root Navigator.
  if (!heroAnimationsEnabled) {
    appContent = HeroControllerScope.none(child: appContent);
  }
  // Above the root navigator, so shortcuts and the macOS menu bar also reach
  // Now Playing, dialogs and pushed pages. It stays outside every conditional
  // wrapper: remounting it would mount a second macOS menu bar before the
  // first is gone.
  if (isDesktopPlatform) {
    appContent = DesktopIdlePage(
      child: DesktopTray(
        child: KeyboardFocusRing(child: DesktopShortcuts(child: appContent)),
      ),
    );
  }
  if (isAndroidTv) appContent = _TvPicture(child: appContent);
  return _AppMaterialMotion(child: _AppMediaQuery(child: appContent));
}

/// Keeps the app off the edges a television may cut off. Material's pages
/// reach those edges with their colour and only keep their content away, so
/// they are told where the edges are.
class _TvPicture extends StatelessWidget {
  const _TvPicture({required this.child});

  final Widget child;

  static EdgeInsets _atLeast(EdgeInsets insets, EdgeInsets least) =>
      EdgeInsets.fromLTRB(
        math.max(insets.left, least.left),
        math.max(insets.top, least.top),
        math.max(insets.right, least.right),
        math.max(insets.bottom, least.bottom),
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final inset = context.isMornye;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Padding(
        padding: inset
            ? _atLeast(
                media.padding,
                const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
              )
            : EdgeInsets.zero,
        child: MediaQuery(
          data: inset
              ? media.removePadding(
                  removeLeft: true,
                  removeTop: true,
                  removeRight: true,
                  removeBottom: true,
                )
              : media.copyWith(
                  padding: _atLeast(media.padding, tvSafeInsets),
                  viewPadding: _atLeast(media.viewPadding, tvSafeInsets),
                ),
          child: TvIdleScreen(
            active: !inset,
            child: TvNavigation(child: child),
          ),
        ),
      ),
    );
  }
}

// The Linux runner can answer after the first frame. Watch only the renderer
// here, above the window scope, so title bar changes leave the app alone.
final _motionCeiling = Provider<MaterialMotionTier>((ref) {
  final renderer = desktopSoftwareRendering;
  if (renderer != null) {
    renderer.addListener(ref.invalidateSelf);
    ref.onDispose(() => renderer.removeListener(ref.invalidateSelf));
    if (renderer.value) return MaterialMotionTier.low;
  }
  return ref.watch(materialMotionTierProvider);
});

/// Keep the same wrapper when switching styles or moving a window. Rebuilding
/// the budget must not remount a navigator, menu bar or active drag.
class _AppMaterialMotion extends ConsumerWidget {
  const _AppMaterialMotion({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = isAndroidTv || context.isMornye
        ? MaterialMotionTier.flagship
        : ref.watch(_motionCeiling);
    final (choice, off) = ref.watch(
      settingsProvider.select((s) => (s.animationChoice, s.animationsOff)),
    );
    return MaterialMotionScope(
      tier: tier,
      // Mornye draws one design; its savings are [calmAnimationsProvider]'s.
      choice: isAndroidTv || context.isMornye
          ? AnimationChoice.automatic
          : choice,
      off: off,
      child: child,
    );
  }
}

/// Treats the display as one continuous surface so bottom sheets and dialogs
/// stay centered on large/foldable devices. The window metrics are read here
/// rather than in [buildAppContent], so a resize rebuilds only these layers
/// and passes the app content through unchanged. The Interface size setting
/// scales everything below it.
class _AppMediaQuery extends ConsumerWidget {
  final Widget child;

  const _AppMediaQuery({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mediaQuery = MediaQuery.of(context);
    final interfaceScale = ref.watch(
      settingsProvider.select((settings) => settings.interfaceScale),
    );
    return MediaQuery(
      data: mediaQuery.copyWith(
        displayFeatures: const [],
        // Some platforms report only Reduce Motion. Let the opening, page
        // transitions and controls that read disableAnimations agree.
        disableAnimations:
            mediaQuery.disableAnimations || mediaQuery.reduceMotion,
        navigationMode: isAndroidTv
            ? NavigationMode.directional
            : mediaQuery.navigationMode,
      ),
      child: AppOpening(
        child: AndroidKeyboardLifecycle(
          child: MornyeGlassPreparation(
            child: AdaptiveUiScaler(
              userScale: interfaceScale,
              child: PageScalePolicy(
                lowEnd:
                    ref.watch(calmAnimationsProvider(MotionArea.pages)) ||
                    MaterialMotionScope.of(context, MotionArea.pages) ==
                        MaterialMotionTier.low,
                child: LyricsAccessibility(child: HolidaySnow(child: child)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A live subscription for each paired computer, independent of the player.
/// Forgetting one drops only its subscriptions and their timers.
final _linkPairedSyncProvider = Provider<void>((ref) {
  final servers = ref.watch(
    linkClientControllerProvider.select((state) => state.servers),
  );
  for (final server in servers) {
    final id = server.serverId;
    ref.listen(linkSyncRunnerForServerProvider(id), (_, _) {});
    ref.listen(linkSoundSyncRunnerForServerProvider(id), (_, _) {});
    ref.listen(linkProfileSyncRunnerForServerProvider(id), (_, _) {});
    ref.listen(linkAppSettingsSyncRunnerForServerProvider(id), (_, _) {});
  }
});

class MornyeApp extends ConsumerWidget {
  final bool disableOverscrollEffects;

  const MornyeApp({super.key, this.disableOverscrollEffects = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the equalizer loaded for the app's lifetime without rebuilding.
    ref.listen(equalizerProvider, (_, _) {});
    // The launcher icon follows the app's color when asked to.
    if (AppIconService.platformOffers) ref.listen(appIconProvider, (_, _) {});
    if (desktopHolidayIconOffered) {
      ref.listen(desktopHolidayIconProvider, (_, _) {});
    }
    // The status bar follows its setting from the first frame on.
    AppStatusBar.setAlwaysHidden(ref.read(settingsProvider).hideStatusBar);
    ref.listen(
      settingsProvider.select((s) => s.hideStatusBar),
      (_, hidden) => AppStatusBar.setAlwaysHidden(hidden),
    );
    setFrameBoostWanted(ref.read(settingsProvider).performanceMode);
    ref.listen(
      settingsProvider.select((s) => s.performanceMode),
      (_, on) => setFrameBoostWanted(on),
    );
    // On phones, keeps the link to a paired computer, its sync and the
    // remote control features running.
    if (ref.read(linkClientSupportedProvider)) {
      ref.listen(_linkPairedSyncProvider, (_, _) {});
      ref.listen(linkPhoneFeaturesProvider, (_, _) {});
      ref.listen(linkTransferOfferNoticesProvider, (_, _) {});
      // Hides a computer's songs while it is not connected.
      ref.listen(linkSourcePresenceProvider, (_, _) {});
      // Shares this phone with other phones when the owner turned it on.
      if (!isDesktopPlatform) ref.listen(linkDesktopHostProvider, (_, _) {});
    }
    // On computers, asks the owner about phones that pair without a PIN and
    // says what a phone did not allow.
    if (isDesktopPlatform) {
      ref.listen(linkPairRequestNoticesProvider, (_, _) {});
      ref.listen(linkRefusalNoticesProvider, (_, _) {});
    }
    final router = ref.watch(_routerProvider);
    final localeString = ref.watch(settingsProvider.select((s) => s.locale));
    final heroAnimationsEnabled = ref.watch(
      settingsProvider.select((s) => s.heroAnimationsEnabled),
    );
    // The motion presets read the pace as each animation starts.
    MotionPace.speed = ref.watch(
      settingsProvider.select((s) => s.animationSpeed),
    );
    final locale = localeFromSetting(localeString);
    // An animated Theme rebuilds every colour consumer on every tick.
    final instantMaterial =
        !isAndroidTv &&
        (ref.watch(chosenMotionTierProvider(MotionArea.pages)) ??
                ref.watch(_motionCeiling)) ==
            MaterialMotionTier.low;

    return DynamicColorWrapper(
      builder: (lightTheme, darkTheme, themeMode) {
        final isMornye = lightTheme.extension<MornyeTheme>() != null;
        final reduceMotion = MaterialMotionScope.reduced(context);
        final themeMotion = isMornye
            ? MornyeMotion.effects
            : AppMotionSpec(
                MotionPace.duration(const Duration(milliseconds: 250)),
                Easing.standard,
              );
        return MaterialApp.router(
          title: AppInfo.appName,
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: themeMode,
          scrollBehavior: appScrollBehavior(
            disableOverscrollEffects:
                disableOverscrollEffects &&
                ref.watch(chosenMotionTierProvider(MotionArea.details)) !=
                    MaterialMotionTier.flagship,
            materialStyle: !isMornye,
          ),
          // Under a growing shape the new theme is there at once.
          themeAnimationDuration:
              reduceMotion ||
                  ThemeReveal.isRunning.value ||
                  (!isMornye && instantMaterial)
              ? Duration.zero
              : themeMotion.duration,
          themeAnimationCurve: themeMotion.curve,
          builder: (context, child) => buildAppContent(
            context,
            child,
            heroAnimationsEnabled: heroAnimationsEnabled,
          ),
          routerConfig: router,
          locale: locale,
          localeResolutionCallback: (deviceLocale, supportedLocales) {
            return resolveSupportedLocale(
              locale ?? deviceLocale,
              supportedLocales,
            );
          },
          localizationsDelegates: appLocalizationsDelegates,
          // ARB files below the translation threshold remain bundled so
          // translators can test them, but production users should only be
          // offered locales selected by the completion checker.
          supportedLocales: filteredSupportedLocales,
        );
      },
    );
  }
}
