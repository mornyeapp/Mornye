import 'dart:async';
import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/screens/recognition/desk/desk_view.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/screens/recognition/recognition_view.dart';
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/services/music_recognition_library.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:url_launcher/url_launcher.dart';

/// Identifies a song playing nearby through the microphone.
///
/// Pops with the words to search for when the person asks to find a song
/// that is not in Mornye.
class MusicRecognitionScreen extends ConsumerStatefulWidget {
  const MusicRecognitionScreen({super.key, this.listenOnOpen = true});

  /// Starts listening as the screen opens, since opening it is the request.
  final bool listenOnOpen;

  @override
  ConsumerState<MusicRecognitionScreen> createState() =>
      _MusicRecognitionScreenState();
}

class _MusicRecognitionScreenState
    extends ConsumerState<MusicRecognitionScreen> {
  late final AppLifecycleListener _lifecycle;

  /// Set while the system settings are open for blocked microphone access.
  bool _awaitingSettings = false;

  /// Set until the first listening starts, so the page opens on it.
  late bool _starts = widget.listenOnOpen;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    if (widget.listenOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_listen(opened: _opening()));
        // Listening has rebuilt the page by the next frame.
        _starts = false;
      });
    }
  }

  /// Ends with the page's way in; null once it is there.
  Future<void>? _opening() {
    final way = ModalRoute.of(context)?.animation;
    if (way == null || way.status != AnimationStatus.forward) return null;
    final opened = Completer<void>();
    void listen(AnimationStatus status) {
      // Leaving on the way in asks for nothing.
      if (status != AnimationStatus.completed) return;
      way.removeStatusListener(listen);
      opened.complete();
    }

    way.addStatusListener(listen);
    return opened.future;
  }

  Future<void> _listen({Future<void>? opened}) async {
    // The microphone would only hear Mornye's own song.
    if (ref.read(playbackPlayingProvider)) {
      unawaited(ref.read(musicPlayerControllerProvider).togglePlayPause(true));
    }
    await ref.read(musicRecognitionProvider.notifier).start(opened: opened);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    _awaitingSettings = true;
    await ref.read(musicRecognitionProvider.notifier).openSettings();
  }

  // Access turned on in the settings would otherwise still read as off.
  void _onResume() {
    if (!_awaitingSettings || !mounted) return;
    _awaitingSettings = false;
    final phase = ref.read(musicRecognitionProvider).phase;
    if (phase == RecognitionPhase.permissionDenied) unawaited(_listen());
  }

  Future<void> _clearHistory() async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.dialogClearHistoryTitle,
      message: l10n.recognizeClearHistoryMessage,
      confirmLabel: l10n.dialogClear,
      destructive: true,
    );
    if (confirmed) {
      await ref.read(recognitionHistoryProvider.notifier).clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (recognitionMoves(context)) {
      final page = isDesktopPlatform
          ? RecognitionDesk.new
          : RecognitionView.new;
      return page(
        listens: widget.listenOnOpen,
        onListen: _listen,
        onOpenSettings: _openSettings,
        onClearHistory: _clearHistory,
        onFind: (song) => _findSong(ref, song),
        onPlay: (song, match) => _playSong(ref, song, match),
        onOpenInShazam: (url) => _openSongPage(context, url),
      );
    }
    // Only the microphone follows the incoming level and progress.
    ref.watch(
      musicRecognitionProvider.select(
        (state) =>
            (state.phase, state.song, state.failure, state.canOpenSettings),
      ),
    );
    final state = ref.read(musicRecognitionProvider);
    final history = ref.watch(recognitionHistoryProvider);
    final controller = ref.read(musicRecognitionProvider.notifier);
    final l10n = context.l10n;
    final inset = 16 + wideListInset(context);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );
    final phase = _starts && state.phase == RecognitionPhase.idle
        ? RecognitionPhase.listening
        : state.phase;

    final stage = switch (phase) {
      RecognitionPhase.idle => _IdleStage(onListen: _listen),
      RecognitionPhase.listening ||
      RecognitionPhase.processing => _ListeningStage(
        searching: state.phase == RecognitionPhase.processing,
        onCancel: controller.cancel,
      ),
      RecognitionPhase.result => _ResultStage(
        song: state.song!,
        onListenAgain: _listen,
      ),
      RecognitionPhase.noMatch => _MessageStage(
        icon: Icons.music_off,
        title: l10n.recognizeNoMatchTitle,
        message: l10n.recognizeNoMatchMessage,
        actionIcon: Icons.mic,
        actionLabel: l10n.recognizeTryAgain,
        onAction: _listen,
      ),
      RecognitionPhase.failed => _failureStage(state.failure),
      RecognitionPhase.permissionDenied => _MessageStage(
        icon: Icons.mic_off,
        title: l10n.recognizePermissionTitle,
        message: l10n.recognizePermissionMessage,
        actionIcon: state.canOpenSettings ? Icons.settings : Icons.mic,
        actionLabel: state.canOpenSettings
            ? l10n.setupOpenSettings
            : l10n.recognizePermissionAllow,
        onAction: state.canOpenSettings ? _openSettings : _listen,
      ),
    };

    final quiet = _quiet(context);
    final room = AppMotion.surface(context);
    final swap = AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      // The old state fades over the room of the new one.
      layoutBuilder: (current, previous) => Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          for (final child in previous)
            Positioned(top: 0, left: 0, right: 0, child: child),
          ?current,
        ],
      ),
      // Listening turns into searching in place.
      child: KeyedSubtree(
        key: ValueKey((
          phase == RecognitionPhase.processing
              ? RecognitionPhase.listening
              : phase,
          state.song?.historyKey,
        )),
        child: stage,
      ),
    );
    final switcher = room.duration == Duration.zero
        ? swap
        : AnimatedSize(
            alignment: Alignment.topCenter,
            duration: room.duration,
            curve: room.curve,
            child: swap,
          );
    final page = Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: l10n.recognizeTitle,
            actions: history.isEmpty || state.isBusy
                ? null
                : [
                    AppIconButton(
                      tooltip: l10n.recognizeClearHistory,
                      icon: const AppIcon.adaptive(Icons.delete_sweep_outlined),
                      onPressed: _clearHistory,
                    ),
                  ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 8, inset, 16),
              child: quiet
                  // A computer keeps the state in a narrow centered column.
                  ? LayoutBuilder(
                      builder: (context, constraints) => Center(
                        child: SizedBox(
                          width: min(constraints.maxWidth, _desktopColumn),
                          child: switcher,
                        ),
                      ),
                    )
                  : switcher,
            ),
          ),
          if (history.isNotEmpty && quiet)
            SliverLayoutInfoBuilder<double>(
              select: (constraints) => constraints.crossAxisExtent,
              builder: (context, width) {
                final side = max(inset, (width - _desktopColumn) / 2);
                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 24, side, 24),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Semantics(
                          header: true,
                          child: Text(
                            l10n.recognizeHistory,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                ),
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 6)),
                      SliverList.builder(
                        itemCount: history.length,
                        itemBuilder: (context, index) => _DesktopHistoryRow(
                          song: history[index],
                          last: index == history.length - 1,
                          onTap: state.isBusy
                              ? null
                              : () => controller.show(history[index]),
                        ),
                      ),
                    ],
                  ),
                );
              },
            )
          else if (history.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: SettingsSectionHeader(title: l10n.recognizeHistory),
            ),
            SliverSettingsGroup(
              margin: EdgeInsets.symmetric(horizontal: inset),
              itemCount: history.length,
              itemBuilder: (context, index) {
                final song = history[index];
                return ListTile(
                  leading: _Cover(url: song.coverUrl, size: 48, thumb: true),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  enabled: !state.isBusy,
                  onTap: () => controller.show(song),
                );
              },
            ),
          ],
          const NavBarSliverSpacer(),
        ],
      ),
    );
    // A computer keeps the window's own background.
    return quiet ? page : MornyeSettingsTheme(child: page);
  }

  Widget _failureStage(RecognitionFailure? failure) {
    final l10n = context.l10n;
    final (icon, title, message) = switch (failure) {
      RecognitionFailure.notEnoughAudio => (
        Icons.hearing,
        l10n.recognizeQuietTitle,
        l10n.recognizeQuietMessage,
      ),
      RecognitionFailure.network => (
        Icons.wifi_off,
        l10n.recognizeNetworkTitle,
        l10n.recognizeNetworkMessage,
      ),
      RecognitionFailure.rateLimited => (
        Icons.timer_off,
        l10n.recognizeRateLimitedTitle,
        l10n.recognizeRateLimitedMessage,
      ),
      RecognitionFailure.microphone => (
        Icons.mic_off,
        l10n.recognizeMicrophoneTitle,
        l10n.recognizeMicrophoneMessage,
      ),
      RecognitionFailure.unavailable || null => (
        Icons.error_outline,
        l10n.recognizeUnavailableTitle,
        l10n.recognizeUnavailableMessage,
      ),
    };
    return _MessageStage(
      icon: icon,
      title: title,
      message: message,
      actionIcon: Icons.mic,
      actionLabel: l10n.recognizeTryAgain,
      onAction: _listen,
    );
  }
}

Future<RecognitionLibraryMatch?> _findSong(
  WidgetRef ref,
  RecognizedSong song,
) async {
  try {
    return await findRecognizedSong(song, ref.read(recognitionLibraryProvider));
  } on Object {
    return null;
  }
}

Future<void> _playSong(
  WidgetRef ref,
  RecognizedSong song,
  RecognitionLibraryMatch match,
) async {
  final context = ref.context;
  try {
    await ref
        .read(playbackProvider.notifier)
        .playLocalPath(
          path: match.path,
          title: match.title,
          artist: match.artist,
          album: match.album,
          coverUrl: match.coverUrl.isNotEmpty
              ? match.coverUrl
              : song.coverUrl ?? '',
        );
  } catch (error) {
    if (context.mounted) showCannotOpenFileSnackBar(context, error);
  }
}

Future<void> _openSongPage(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } on Object {
    // Reported below; the result stays on screen.
  }
  if (context.mounted) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.announcementUnableToOpenLink),
    );
  }
}

/// The Mornye style on a computer, which sets this page as a calm centered
/// state in small type instead of a phone page.
bool _quiet(BuildContext context) => context.isMornye && isDesktopPlatform;

/// The width of the centered column on a computer.
const double _desktopColumn = 520;

/// 13 pt body text and 11 or 12 pt gray secondary text on a computer.
TextStyle? _desktopBody(BuildContext context, {bool secondary = false}) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyMedium?.copyWith(
    fontSize: secondary ? 12 : 13,
    height: secondary ? 16 / 12 : 18 / 13,
    color: secondary
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.onSurface,
  );
}

/// A recognized song in the history on a computer: a 48 pt row with a 34 pt
/// cover, the title over the artist and a hairline, as Up Next sets them.
class _DesktopHistoryRow extends StatelessWidget {
  const _DesktopHistoryRow({
    required this.song,
    required this.last,
    required this.onTap,
  });

  final RecognizedSong song;
  final bool last;

  /// Null while the page is busy listening.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Opacity(
      opacity: onTap == null ? 0.5 : 1,
      child: ShelfTileInk(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        child: SizedBox(
          height: 48,
          child: Stack(
            children: [
              if (!last)
                PositionedDirectional(
                  start: 46,
                  end: 0,
                  bottom: 0,
                  height: 1,
                  child: ColoredBox(
                    color: albumCompactSeparatorSide(scheme).color,
                  ),
                ),
              Row(
                children: [
                  _Cover(url: song.coverUrl, size: 34, thumb: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _desktopBody(
                            context,
                          )?.copyWith(height: 16 / 13),
                        ),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _desktopBody(
                            context,
                            secondary: true,
                          )?.copyWith(fontSize: 11, height: 14 / 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The large round microphone control, with the listening progress around
/// it and a halo that follows the microphone level. A computer draws it
/// smaller, with no ripple.
class _MicrophoneButton extends StatelessWidget {
  const _MicrophoneButton({
    this.onPressed,
    this.listening = false,
    this.progress,
    this.level = 0,
  });

  final VoidCallback? onPressed;
  final bool listening;

  /// Determinate progress while listening; null while searching.
  final double? progress;
  final double level;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final quiet = _quiet(context);
    final size = quiet ? 96.0 : 152.0;
    final ringSize = quiet ? 124.0 : 200.0;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final fill = mornye || listening ? scheme.primary : scheme.primaryContainer;
    final glyph = mornye || listening
        ? scheme.onPrimary
        : scheme.onPrimaryContainer;
    final button = Material(
      color: fill,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        splashFactory: quiet ? NoSplash.splashFactory : null,
        hoverColor: quiet ? Colors.transparent : null,
        // A press dims the disc instead of spreading ink.
        highlightColor: quiet ? Colors.black.withValues(alpha: 0.15) : null,
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: AppIcon.adaptive(
              Icons.mic,
              size: quiet ? 40 : 64,
              color: glyph,
            ),
          ),
        ),
      ),
    );
    return SizedBox.square(
      dimension: ringSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (listening)
            // The halo grows with the level; reduced motion keeps it still.
            AnimatedScale(
              scale: animate ? 1 + 0.3 * level : 1,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary.withValues(alpha: 0.16),
                ),
              ),
            ),
          if (listening)
            SizedBox.square(
              dimension: ringSize,
              // Searching spins unless motion is reduced.
              child: AppProgressIndicator.circular(
                value: progress ?? (animate ? null : 1),
                strokeWidth: quiet ? 3 : null,
                trackColor: quiet
                    ? scheme.onSurface.withValues(alpha: 0.1)
                    : scheme.secondaryContainer,
              ),
            ),
          Semantics(
            button: onPressed != null,
            label: onPressed == null
                ? null
                : context.l10n.recognizeStartListening,
            excludeSemantics: true,
            child: button,
          ),
        ],
      ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline({
    required this.title,
    this.message,
    this.stage,
    this.messageShown = true,
  });

  final String title;
  final String? message;

  /// A new stage steps the words up into place.
  final Object? stage;

  /// False keeps the message's room empty, so nothing under it moves.
  final bool messageShown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final quiet = _quiet(context);
    Widget swap(Widget child) => stage == null
        ? child
        : StepSwap(value: stage, alignment: Alignment.center, child: child);
    final message = this.message;
    final messageText = message == null
        ? null
        : Text(
            message,
            textAlign: TextAlign.center,
            style: quiet
                ? _desktopBody(
                    context,
                  )?.copyWith(color: theme.colorScheme.onSurfaceVariant)
                : theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        swap(
          Text(
            title,
            textAlign: TextAlign.center,
            // A computer titles the state as a 15 pt section heading.
            style: quiet
                ? theme.textTheme.titleMedium?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  )
                : theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
          ),
        ),
        if (messageText != null) ...[
          SizedBox(height: quiet ? 4 : tokens.gapSm),
          swap(
            messageShown
                ? messageText
                : Visibility(
                    visible: false,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: messageText,
                  ),
          ),
        ],
      ],
    );
  }
}

class _IdleStage extends StatelessWidget {
  const _IdleStage({required this.onListen});

  final VoidCallback onListen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final quiet = _quiet(context);
    return Column(
      children: [
        SizedBox(height: tokens.gapXl),
        _MicrophoneButton(onPressed: onListen),
        SizedBox(height: quiet ? 20 : tokens.gapXl),
        _Headline(
          title: context.l10n.recognizeIdleTitle,
          message: context.l10n.recognizeIdleMessage,
        ),
        SizedBox(height: quiet ? 16 : tokens.gapLg),
        Text(
          context.l10n.recognizeServiceNote,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: quiet ? 11 : null,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Keeps the last reading while the listening controls fade away.
class _ListeningMicrophone extends ConsumerStatefulWidget {
  const _ListeningMicrophone();

  @override
  ConsumerState<_ListeningMicrophone> createState() =>
      _ListeningMicrophoneState();
}

class _ListeningMicrophoneState extends ConsumerState<_ListeningMicrophone> {
  MusicRecognitionState? _last;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(musicRecognitionProvider);
    if (state.isBusy) _last = state;
    final reading = _last ?? state;
    return RepaintBoundary(
      child: _MicrophoneButton(
        listening: true,
        progress: reading.phase == RecognitionPhase.processing
            ? null
            : reading.progress,
        level: reading.level,
      ),
    );
  }
}

class _ListeningStage extends StatelessWidget {
  const _ListeningStage({required this.searching, required this.onCancel});

  final bool searching;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final quiet = _quiet(context);
    // A phone steps from listening to searching; the Cancel button stays.
    final phone = materialPhoneLayout(context);
    return Column(
      children: [
        SizedBox(height: tokens.gapXl),
        const _ListeningMicrophone(),
        SizedBox(height: quiet ? 20 : tokens.gapXl),
        Semantics(
          liveRegion: true,
          child: _Headline(
            title: searching
                ? context.l10n.recognizeSearching
                : context.l10n.recognizeListening,
            message: searching && !phone
                ? null
                : context.l10n.recognizeListeningMessage,
            messageShown: !searching,
            stage: phone ? searching : null,
          ),
        ),
        SizedBox(height: quiet ? 20 : tokens.gapXl),
        if (quiet)
          HeaderFilledButton(
            tonal: true,
            icon: CupertinoIcons.xmark,
            label: context.l10n.dialogCancel,
            onPressed: onCancel,
          )
        else
          AppActionButton(
            outlined: true,
            onPressed: onCancel,
            icon: const Icon(Icons.close),
            label: Text(context.l10n.dialogCancel),
          ),
      ],
    );
  }
}

class _MessageStage extends StatelessWidget {
  const _MessageStage({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionIcon,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final IconData actionIcon;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: _quiet(context)
        ? _buildDesktop(context)
        : EmptyState(
            icon: icon,
            title: title,
            message: message,
            action: AppActionButton(
              onPressed: onAction,
              icon: Icon(actionIcon),
              label: Text(actionLabel),
            ),
          ),
  );

  /// A small gray glyph over a 15 pt title, the message in 13 pt gray and
  /// one capsule.
  Widget _buildDesktop(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          AppIcon.adaptive(icon, size: 28, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          _Headline(title: title, message: message),
          const SizedBox(height: 20),
          HeaderFilledButton(
            icon: actionIcon,
            label: actionLabel,
            onPressed: onAction,
          ),
        ],
      ),
    );
  }
}

class _ResultStage extends ConsumerStatefulWidget {
  const _ResultStage({required this.song, required this.onListenAgain});

  final RecognizedSong song;
  final VoidCallback onListenAgain;

  @override
  ConsumerState<_ResultStage> createState() => _ResultStageState();
}

class _ResultStageState extends ConsumerState<_ResultStage> {
  late Future<RecognitionLibraryMatch?> _match;

  /// Brings the main button in once it is known what it does.
  Widget _primary(
    Widget Function(RecognitionLibraryMatch? match, bool resolved) button,
  ) => FutureBuilder<RecognitionLibraryMatch?>(
    future: _match,
    builder: (context, snapshot) {
      final resolved = snapshot.connectionState == ConnectionState.done;
      return AnimatedOpacity(
        opacity: resolved ? 1 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        alwaysIncludeSemantics: true,
        child: button(snapshot.data, resolved),
      );
    },
  );

  @override
  void initState() {
    super.initState();
    _match = _find();
  }

  @override
  void didUpdateWidget(_ResultStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.historyKey != widget.song.historyKey) _match = _find();
  }

  Future<RecognitionLibraryMatch?> _find() => _findSong(ref, widget.song);

  Future<void> _play(RecognitionLibraryMatch match) =>
      _playSong(ref, widget.song, match);

  Future<void> _openInShazam(String url) => _openSongPage(context, url);

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final l10n = context.l10n;
    // Without the built-in player the song opens in another app.
    final playLabel = ref.watch(playerUiEnabledProvider)
        ? l10n.recognizePlay
        : l10n.trackMetadataPlay;
    final webUrl =
        song.webUrl ??
        (song.key.isEmpty ? null : 'https://www.shazam.com/track/${song.key}');
    final details = [
      if (song.album case final album?) (l10n.trackAlbum, album),
      if (song.release case final release?) (l10n.trackReleaseDate, release),
      if (song.genre case final genre?) (l10n.trackGenre, genre),
      if (song.label case final label?) (l10n.trackLabel, label),
      if (song.isrc case final isrc?) (l10n.editMetadataFieldIsrc, isrc),
    ];
    if (_quiet(context)) {
      return _buildDesktop(context, playLabel, webUrl, details);
    }

    final primary = _primary(
      (match, resolved) => AppActionButton(
        onPressed: !resolved
            ? null
            : match != null
            ? () => _play(match)
            : () => Navigator.of(context).pop(song.searchQuery),
        icon: Icon(match != null ? Icons.play_arrow : Icons.search),
        label: Text(match != null ? playLabel : l10n.recognizeSearch),
      ),
    );
    final actions = [
      primary,
      if (webUrl != null)
        AppActionButton(
          tonal: true,
          // Mornye fills every non-outlined button with the accent.
          outlined: context.isMornye,
          onPressed: () => _openInShazam(webUrl),
          icon: const Icon(Icons.open_in_new),
          label: Text(l10n.recognizeOpenInShazam),
        ),
      AppActionButton(
        outlined: true,
        glass: false,
        onPressed: widget.onListenAgain,
        icon: const Icon(Icons.mic),
        label: Text(l10n.recognizeListenAgain),
      ),
    ];

    return Column(
      children: [
        SizedBox(height: tokens.gapLg),
        _Cover(url: song.coverUrl, size: 200),
        SizedBox(height: tokens.gapLg),
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              Text(
                song.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: tokens.gapXs),
              Text(
                song.artist,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: tokens.gapXl),
        // Apple stacks full-width actions; Material keeps a centered row
        // that wraps.
        if (context.isMornye)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: tokens.gapSm,
              children: actions,
            ),
          )
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: tokens.gapSm,
            runSpacing: tokens.gapSm,
            children: actions,
          ),
        if (details.isNotEmpty) ...[
          SizedBox(height: tokens.gapXl),
          SettingsGroup(
            margin: EdgeInsets.zero,
            children: [
              for (final (index, (label, value)) in details.indexed)
                SettingsItem(
                  title: label,
                  subtitle: value,
                  showDivider: index < details.length - 1,
                ),
            ],
          ),
        ],
      ],
    );
  }

  /// The song as a computer sets it: the cover, a 17 pt title over the
  /// artist, a row of small capsules and the details as hairline rows.
  Widget _buildDesktop(
    BuildContext context,
    String playLabel,
    String? webUrl,
    List<(String, String)> details,
  ) {
    final song = widget.song;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final primary = _primary(
      (match, resolved) => HeaderFilledButton(
        onPressed: !resolved
            ? null
            : match != null
            ? () => _play(match)
            : () => Navigator.of(context).pop(song.searchQuery),
        icon: match != null ? CupertinoIcons.play_fill : CupertinoIcons.search,
        label: match != null ? playLabel : l10n.recognizeSearch,
      ),
    );
    return Column(
      children: [
        const SizedBox(height: 16),
        _Cover(url: song.coverUrl, size: 168),
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          child: Column(
            children: [
              Text(
                song.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 17,
                  height: 22 / 17,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              Text(
                song.artist,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _desktopBody(
                  context,
                )?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        // One line, as an album page's actions: the inverse capsule, then
        // round buttons.
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Flexible(child: primary),
            if (webUrl != null)
              HeaderCircleButton(
                tonal: true,
                icon: CupertinoIcons.arrow_up_right_square,
                tooltip: l10n.recognizeOpenInShazam,
                onPressed: () => _openInShazam(webUrl),
              ),
            HeaderCircleButton(
              tonal: true,
              icon: CupertinoIcons.mic,
              tooltip: l10n.recognizeListenAgain,
              onPressed: widget.onListenAgain,
            ),
          ],
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: 28),
          for (final (index, (label, value)) in details.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                border: index < details.length - 1
                    ? Border(bottom: albumCompactSeparatorSide(scheme))
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      label,
                      style: _desktopBody(context, secondary: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(value, style: _desktopBody(context))),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.url, required this.size, this.thumb = false});

  final String? url;
  final double size;
  final bool thumb;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final radius = BorderRadius.circular(
      thumb ? tokens.radiusThumb : tokens.radiusCover,
    );
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: radius,
      ),
      child: AppIcon.adaptive(
        Icons.music_note,
        size: size * 0.4,
        color: scheme.onSurfaceVariant,
      ),
    );
    final url = this.url;
    if (url == null) return placeholder;
    return CachedCoverImage(
      imageUrl: url,
      width: size,
      height: size,
      borderRadius: radius,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}
