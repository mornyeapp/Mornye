import 'dart:async';
import 'dart:io' show File, Platform;
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus, XFile;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/lyrics_share_screen.dart'
    show LyricsCardSaver, saveShareCardWithSystemDialog;
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/widget_capture.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show
        DesktopTitleBarColor,
        DesktopWindowDragArea,
        desktopTitleBarHeightFor,
        desktopTitleBarInContentFor,
        desktopWindowControlsWidthFor,
        desktopWindowFullScreen;
import 'package:mornye/widgets/played_songs_actions.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settled_blur.dart';

export 'package:mornye/providers/listening_rewind_provider.dart';

part 'listening_rewind_share_card.dart';
part 'listening_rewind_story.dart';
part 'listening_rewind_slides.dart';
part 'listening_rewind_widgets.dart';

String listeningRewindPeriodLabel(
  BuildContext context,
  ListeningRewindPeriod period,
) => switch (period) {
  ListeningRewindPeriod.weeks => context.l10n.listeningRewindLastWeeks(4),
  ListeningRewindPeriod.quarter => context.l10n.listeningRewindLastMonths(3),
  ListeningRewindPeriod.halfYear => context.l10n.listeningRewindLastMonths(6),
  ListeningRewindPeriod.year => context.l10n.listeningRewindThisYear(
    DateTime.now().year,
  ),
};

/// Asks for a window, then plays its Rewind.
Future<void> showListeningRewind(BuildContext context) async {
  const icons = {
    ListeningRewindPeriod.weeks: Icons.today,
    ListeningRewindPeriod.quarter: Icons.date_range,
    ListeningRewindPeriod.halfYear: Icons.event_outlined,
    ListeningRewindPeriod.year: Icons.auto_awesome,
  };
  // Opened from the Library tab: the sheet and the story cover the shell
  // chrome instead of sliding beneath the tab bar and mini player.
  final period = await showAppBottomSheet<ListeningRewindPeriod>(
    context: context,
    useRootNavigator: true,
    title: context.l10n.listeningRewindChoosePeriod,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(bottom: sheetContext.tokens.gapLg),
      // A computer's panel lists the windows as its small option rows.
      child: sheetContext.isMornye && isDesktopPlatform
          ? AppSheetOptions(
              children: [
                for (final period in ListeningRewindPeriod.values)
                  AppSheetOption(
                    leading: Icon(icons[period]),
                    title: Text(
                      listeningRewindPeriodLabel(sheetContext, period),
                    ),
                    onTap: () => Navigator.pop(sheetContext, period),
                  ),
              ],
            )
          : SettingsGroup(
              children: [
                for (final period in ListeningRewindPeriod.values)
                  SettingsItem(
                    icon: icons[period],
                    showIconInMornye: true,
                    title: listeningRewindPeriodLabel(sheetContext, period),
                    showDivider: period != ListeningRewindPeriod.values.last,
                    onTap: () => Navigator.pop(sheetContext, period),
                  ),
              ],
            ),
    ),
  );
  if (period == null || !context.mounted) return;
  await openListeningRewind(context, period);
}

/// Plays the Rewind of [period] above the shell chrome.
Future<void> openListeningRewind(
  BuildContext context,
  ListeningRewindPeriod period,
) => Navigator.of(context, rootNavigator: true).push(
  SteadyPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => ListeningRewindScreen(period: period),
  ),
);

/// The permanent way in, on the listening statistics screen: a row that asks
/// for any window.
class ListeningRewindEntry extends StatelessWidget {
  const ListeningRewindEntry({super.key});

  @override
  Widget build(BuildContext context) => SettingsGroup(
    children: [
      SettingsItem(
        icon: Icons.auto_awesome,
        showIconInMornye: true,
        title: context.l10n.listeningRewind,
        subtitle: context.l10n.listeningRewindDescription,
        showDivider: false,
        onTap: () => showListeningRewind(context),
      ),
    ],
  );
}

/// The Library's seasonal Rewind banner. It shows only while
/// [listeningRewindSpotlightProvider] has a Rewind to offer and opens that
/// window directly.
class ListeningRewindBanner extends ConsumerWidget {
  const ListeningRewindBanner({super.key, this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spotlight = ref.watch(listeningRewindSpotlightProvider).value;
    final child = switch (spotlight) {
      null => null,
      ListeningRewindSpotlight.monthly => _MonthlyRewindBanner(margin: margin),
      ListeningRewindSpotlight.yearly => _YearlyRewindBanner(margin: margin),
    };
    // Grows in on the default spatial spring rather than shifting the list
    // when the check completes. Reduced motion shows it at once: a size
    // animation of no length would finish inside its own layout.
    final grow = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.standard,
    );
    final banner = child ?? const SizedBox(width: double.infinity);
    if (grow.duration == Duration.zero) return banner;
    return AnimatedSize(
      duration: grow.duration,
      curve: grow.curve,
      alignment: Alignment.topCenter,
      child: banner,
    );
  }
}

/// The four-weekly invitation: a quiet tonal card.
class _MonthlyRewindBanner extends StatelessWidget {
  const _MonthlyRewindBanner({this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final mornye = context.isMornye;
    // Mornye keeps its neutral control fill and accent tint. Material keeps
    // the card neutral too: the statistics hero is the strong container.
    final foreground = colors.onSurface;
    final accent = mornye ? colors.primary : colors.tertiary;
    final onAccent = mornye ? colors.onPrimary : colors.onTertiary;
    // A Material phone matches the Library's boxed rows: their surface, the
    // second line and chevron one step quieter than the title.
    final phone = materialPhoneLayout(context);
    final quiet = phone ? colors.onSurfaceVariant : foreground;
    return AppContentCard(
      margin: margin,
      color: phone ? settingsGroupColor(context) : colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: context.tokens.borderRadiusCard,
      ),
      onTap: () => openListeningRewind(context, ListeningRewindPeriod.weeks),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            AppShapeBadge(
              kind: AppShapes.badge,
              size: 48,
              color: accent,
              child: AppIcon(Icons.auto_awesome, color: onAccent),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.listeningRewind,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.listeningRewindMonthlyReady,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(color: quiet),
                  ),
                ],
              ),
            ),
            AppIcon(Icons.chevron_right, color: quiet),
          ],
        ),
      ),
    );
  }
}

/// From this width the yearly banner has room to set its ghost year before
/// the Play button instead of under it.
const double _yearlyBannerRoomyWidth = 600;

/// The once-a-year invitation: a poster with the year set large behind the
/// title. Material fills it with one tonal colour; Mornye and TV keep a
/// gradient with an expressive shape beside the year.
class _YearlyRewindBanner extends StatelessWidget {
  const _YearlyRewindBanner({this.margin});

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final year = '${DateTime.now().year}';
    final tonal = materialRefreshedLayout(context);
    final foreground = tonal ? colors.onPrimaryContainer : colors.onPrimary;
    final radius = context.isMornye
        ? BorderRadius.circular(28)
        : context.tokens.borderRadiusCard;
    void open() => openListeningRewind(context, ListeningRewindPeriod.year);
    Widget content({bool roomy = false}) => Stack(
      children: [
        PositionedDirectional(
          // Ends 16 dp short of the Play button, which then cuts no digit.
          end: roomy ? 20 + 48 + 16 : -8,
          bottom: -28,
          child: ExcludeSemantics(
            child: Text(
              year,
              style: textTheme.displayLarge?.copyWith(
                fontSize: 112,
                height: 1,
                fontWeight: FontWeight.w900,
                color: foreground.withValues(alpha: tonal ? 0.08 : 0.16),
              ),
            ),
          ),
        ),
        if (!tonal)
          PositionedDirectional(
            end: 96,
            top: -18,
            child: AppShapeBadge(
              kind: AppShapes.badge,
              size: 64,
              color: foreground.withValues(alpha: 0.12),
              child: const SizedBox.shrink(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        AppIcon(
                          Icons.auto_awesome,
                          size: 18,
                          color: foreground,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          l10n.listeningRewindYearEyebrow,
                          style: textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                            color: foreground,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.listeningRewindYearTitle(year),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.listeningRewindYearBanner,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium?.copyWith(
                        color: foreground.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: tonal ? colors.primary : foreground,
                  shape: const CircleBorder(),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: AppIcon(
                    Icons.play_arrow_rounded,
                    color: tonal ? colors.onPrimary : colors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (tonal) {
      // Spans the list's column like the rows below it.
      return Padding(
        padding: margin ?? EdgeInsets.zero,
        child: LayoutBuilder(
          builder: (context, constraints) => ExpressivePressable(
            color: colors.primaryContainer,
            shape: RoundedRectangleBorder(borderRadius: radius),
            onTap: open,
            child: content(
              roomy: constraints.maxWidth >= _yearlyBannerRoomyWidth,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Material(
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colors.primary, colors.tertiary],
            ),
          ),
          child: InkWell(onTap: open, child: content()),
        ),
      ),
    );
  }
}

class ListeningRewindScreen extends ConsumerWidget {
  const ListeningRewindScreen({super.key, required this.period});

  final ListeningRewindPeriod period;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rewind = ref.watch(listeningRewindProvider(period));
    final mornye = context.isMornye;
    final colors = Theme.of(context).colorScheme;
    final background = mornye ? Colors.black : colors.surface;
    final foreground = mornye ? Colors.white : colors.onSurface;
    Widget message(String text) =>
        _RewindMessage(text: text, foreground: foreground);
    return DesktopTopRowPage(
      color: background,
      child: Scaffold(
        backgroundColor: background,
        body: rewind.when(
          loading: () => Center(child: AppLoadingIndicator(color: foreground)),
          error: (_, _) => message(context.l10n.listeningRewindLoadError),
          data: (rewind) => rewind.isEmpty
              ? message(
                  ref.watch(
                        settingsProvider.select(
                          (s) => s.listeningStatisticsEnabled,
                        ),
                      )
                      ? context.l10n.listeningRewindEmpty
                      : context.l10n.listeningRewindRecordingOff,
                )
              : _RewindStory(rewind: rewind, period: period),
        ),
      ),
    );
  }
}

class _RewindMessage extends StatelessWidget {
  const _RewindMessage({required this.text, required this.foreground});

  final String text;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    if (_desktopChrome(context)) {
      // A short centered gray line under the window's title bar row.
      return Stack(
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Text(
                  text,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    height: 1.35,
                    color: foreground.withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: _DesktopRewindBar(color: foreground),
          ),
        ],
      );
    }
    return _phoneMessage(context);
  }

  Widget _phoneMessage(BuildContext context) => SafeArea(
    child: Stack(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(color: foreground),
            ),
          ),
        ),
        PositionedDirectional(
          top: 8,
          end: math.max(8, DesktopWindowButtonRoom.trailingOf(context)),
          child: _CloseButton(color: foreground),
        ),
      ],
    ),
  );
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => AppIconButton(
    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
    color: color,
    icon: AppIcon.adaptive(Icons.close, color: color),
    onPressed: () => Navigator.of(context).maybePop(),
  );
}
