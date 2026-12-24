import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart'
    show
        AppSettings,
        headphoneResumeModes,
        loudVolumeLevels,
        maxPlayerCoverSize,
        minPlayerCoverSize,
        skipIntervalChoices;
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/alsa_output_devices.dart';
import 'package:mornye/services/autoplay_ranker.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/playback_output_volume.dart';
import 'package:mornye/services/music_player_service.dart'
    show resetAutoplayLearning;
import 'package:mornye/services/song_analysis.dart';
import 'package:mornye/services/spatial_audio.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:mornye/services/windows_media_playback_deck.dart'
    show windowsDolbySupport;
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/screens/settings/windows_dolby_setting_item.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/exclusive_output_labels.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/usb_output_status_label.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_percent_slider.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_playback.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/discord_presence_settings.dart';
import 'package:mornye/widgets/dither_type_choice.dart';
import 'package:mornye/widgets/lastfm_settings.dart';
import 'package:mornye/widgets/scrobble_settings.dart';
import 'package:mornye/widgets/automix_settings.dart';
import 'package:mornye/widgets/autoplay_randomness_slider.dart';
import 'package:mornye/widgets/music_haptics_settings.dart';
import 'package:mornye/widgets/playback_normalization_settings.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';

/// Shows the Android audio output section on any host, for tests.
@visibleForTesting
bool? debugAndroidAudioSettingsOverride;

/// Whether the device has Android's own audio output rows.
bool get _androidAudio =>
    debugAndroidAudioSettingsOverride ?? Platform.isAndroid;

/// A part of the Playback page that Material shows as a page of its own.
/// Android splits [sound] into [volume] and [output]; elsewhere too few
/// output rows exist for a part of their own.
enum PlaybackSettingsSection {
  sound,
  volume,
  output,
  upNext,
  playerScreen,
  controls,
}

/// The phone part holding the row a Settings search result names by
/// [label], or null for a row on the Playback list itself.
PlaybackSettingsSection? playbackSectionFor(
  AppLocalizations l10n,
  String label,
) {
  final volume = _androidAudio
      ? PlaybackSettingsSection.volume
      : PlaybackSettingsSection.sound;
  final output = _androidAudio
      ? PlaybackSettingsSection.output
      : PlaybackSettingsSection.sound;
  const upNext = PlaybackSettingsSection.upNext;
  const playerScreen = PlaybackSettingsSection.playerScreen;
  const controls = PlaybackSettingsSection.controls;
  return <String, PlaybackSettingsSection>{
    l10n.nowPlayingVolume: volume,
    l10n.libraryPlaybackNormalization: volume,
    l10n.playbackNormalizationBoost: volume,
    l10n.playbackNormalizationPreamp: volume,
    l10n.confirmLoudVolume: volume,
    l10n.confirmLoudVolumeLevel: volume,
    l10n.precisePlayerVolume: volume,
    l10n.playbackSongChanges: upNext,
    l10n.gaplessPlayback: upNext,
    'AutoMix': upNext,
    l10n.autoMixSettingsTitle: upNext,
    l10n.skipSilence: output,
    l10n.queueAutoplay: upNext,
    l10n.autoplayFromLibrary: upNext,
    l10n.autoplayRandomness: upNext,
    l10n.autoplayPersonalization: upNext,
    l10n.autoplayResetLearning: upNext,
    l10n.suggestionOutcomesTitle: upNext,
    l10n.songAnalysis: upNext,
    l10n.sectionPlaybackQueue: upNext,
    l10n.queueNoDuplicates: upNext,
    l10n.queueLock: upNext,
    l10n.playerCoverStyle: playerScreen,
    l10n.playerCoverSize: playerScreen,
    l10n.playerCoverFade: playerScreen,
    l10n.playerCoverWhole: playerScreen,
    l10n.playerMovingBackground: playerScreen,
    l10n.landscapeLyricsArtwork: playerScreen,
    l10n.autoHideLyricsControls: playerScreen,
    l10n.compactPlayer: playerScreen,
    l10n.motionArtwork: playerScreen,
    l10n.motionArtworkFullScreen: playerScreen,
    l10n.trackArtworkFolder: playerScreen,
    l10n.playbackAutomation: controls,
    l10n.playbackOnHeadphonesConnected: controls,
    l10n.playbackPauseOnMute: controls,
    l10n.playbackShuffleWhenEmpty: controls,
    l10n.playbackStopWhenCleared: controls,
    l10n.settingsSpokenSection: controls,
    l10n.settingsSkipBack: controls,
    l10n.settingsSkipForward: controls,
    l10n.settingsResumeRewind: controls,
    l10n.musicHaptics: controls,
    l10n.sectionAudioOutput: output,
    l10n.newPlaybackEngine: output,
    l10n.spatialAudio: output,
    l10n.usbBitPerfect: output,
    l10n.usbDirect: output,
    l10n.dapExclusive: output,
    // A computer's output rows live in Sound.
    exclusiveOutputLabels(l10n).title: output,
    l10n.windowsDolbyEngine: output,
  }[label];
}

class PlaybackSettingsPage extends ConsumerStatefulWidget {
  const PlaybackSettingsPage({super.key, this.section});

  /// The part a phone shows; null shows the list of parts. Other layouts
  /// keep every part on one page.
  final PlaybackSettingsSection? section;

  @override
  ConsumerState<PlaybackSettingsPage> createState() =>
      _PlaybackSettingsPageState();
}

class _PlaybackSettingsPageState extends ConsumerState<PlaybackSettingsPage>
    with WidgetsBindingObserver {
  void _refreshOutputStatus() {
    ref.read(musicPlayerRuntimeProvider).handler?.refreshOutputStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshOutputStatus();
  }

  late final SongAnalysis _songAnalysis = ref
      .read(musicPlayerRuntimeProvider)
      .songAnalysis;
  late final ValueListenable<AutoplayRankEvaluation?> _rankEvaluation = ref
      .read(musicPlayerRuntimeProvider)
      .ranker
      .evaluation;
  late final ValueListenable<SuggestionOutcomeSummary?> _suggestionOutcomes =
      ref.read(musicPlayerRuntimeProvider).suggestionOutcomes.summary;

  Future<bool> _confirmAudioVolume(String message) => showAppConfirmDialog(
    context,
    title: context.l10n.usbVolumeWarningTitle,
    message: message,
    confirmLabel: context.l10n.usbVolumeAccept,
    filled: false,
  );

  String _usbRateLabel(int rate) => rate <= 0
      ? context.l10n.usbMaxSampleRateAuto
      : '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz';

  Future<void> _showUsbMaxSampleRate(int current) async {
    const rates = [0, 48000, 96000, 192000];
    final rate = await showAppBottomSheet<int>(
      context: context,
      title: context.l10n.usbMaxSampleRate,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroup(
          children: [
            for (final rate in rates)
              SettingsItem(
                title: _usbRateLabel(rate),
                selected: rate == current,
                trailing: SettingsChoiceMark(selected: rate == current),
                showDivider: rate != rates.last,
                onTap: () => Navigator.pop(sheetContext, rate),
              ),
          ],
        ),
      ),
    );
    if (rate != null && mounted) {
      ref.read(settingsProvider.notifier).setUsbMaxSampleRate(rate);
    }
  }

  /// Picks how far a skip button of spoken items jumps.
  Future<void> _showSkipInterval({
    required String title,
    required int current,
    required void Function(int seconds) onChosen,
  }) async {
    final seconds = await showAppBottomSheet<int>(
      context: context,
      title: title,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroup(
          children: [
            for (final choice in skipIntervalChoices)
              SettingsItem(
                title: sheetContext.l10n.spokenSeconds(choice),
                selected: choice == current,
                trailing: SettingsChoiceMark(selected: choice == current),
                showDivider: choice != skipIntervalChoices.last,
                onTap: () => Navigator.pop(sheetContext, choice),
              ),
          ],
        ),
      ),
    );
    if (seconds != null && mounted) onChosen(seconds);
  }

  /// Learning cannot be restored once cleared, so a stray tap must not wipe it.
  Future<void> _confirmResetLearning() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.autoplayResetLearningConfirmTitle,
      message: context.l10n.autoplayResetLearningConfirmMessage,
      confirmLabel: context.l10n.autoplayResetLearningConfirm,
      destructive: true,
      filled: false,
    );
    if (!confirmed) return;
    await resetAutoplayLearning();
    // The order of Home's recommended songs came from what was learned.
    await forgetHomeRecommendationOrder();
    if (mounted) ref.invalidate(homeRecommendationsProvider);
  }

  /// Analysis cannot be restored without analyzing every song again.
  Future<void> _confirmClearAnalysis() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: context.l10n.songAnalysisClearConfirmTitle,
      message: context.l10n.songAnalysisClearConfirmMessage,
      confirmLabel: context.l10n.songAnalysisClearConfirm,
      destructive: true,
      filled: false,
    );
    if (confirmed) await _songAnalysis.clear();
  }

  late final Listenable _analysisListenable = Listenable.merge([
    _songAnalysis.progress,
    _rankEvaluation,
    _suggestionOutcomes,
  ]);

  @override
  void initState() {
    super.initState();
    TrackArtworkFolder.instance.addListener(_artworkChanged);
    unawaited(TrackArtworkFolder.instance.initialize());
    WidgetsBinding.instance.addObserver(this);
    _refreshOutputStatus();
    unawaited(_songAnalysis.refreshProgress());
    if (defaultTargetPlatform == TargetPlatform.windows) {
      unawaited(_readDolbyLoudnessSupport());
    }
  }

  /// Windows: Mornye sets the Dolby loudness of at least one format, so the
  /// choice does something on this PC.
  bool _dolbyLoudnessSupported = false;

  Future<void> _readDolbyLoudnessSupport() async {
    final support = await windowsDolbySupport();
    if (!mounted || support?.loudness != true) return;
    setState(() => _dolbyLoudnessSupported = true);
  }

  /// The part a Settings search result lives in on a phone, which this page
  /// then shows in place of the list.
  PlaybackSettingsSection? _searchSection;
  bool _searchResolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_searchResolved) return;
    _searchResolved = true;
    final target = settingsSearchTargetOf(context);
    if (widget.section == null && target != null) {
      _searchSection = playbackSectionFor(context.l10n, target);
    }
  }

  @override
  void dispose() {
    TrackArtworkFolder.instance.removeListener(_artworkChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _artworkChanged() => setState(() {});

  Future<void> _pickTrackArtwork() async {
    try {
      final ArtworkDirectory folder;
      if (Platform.isAndroid) {
        final result = await PlatformBridge.pickSafTree();
        final uri = result?['tree_uri'] as String?;
        if (uri == null || uri.isEmpty) return;
        folder = (
          path: uri,
          name: result?['display_name'] as String? ?? uri,
          bookmark: '',
        );
      } else if (Platform.isIOS) {
        final picked = await PlatformBridge.pickIosDirectory();
        if (picked == null) return;
        folder = (
          path: picked.path,
          name: picked.path
              .split('/')
              .lastWhere((part) => part.isNotEmpty, orElse: () => picked.path),
          bookmark: picked.bookmark,
        );
      } else {
        final path = await pickDesktopDirectoryPath();
        if (path == null) return;
        folder = (path: path, name: path, bookmark: '');
      }
      await TrackArtworkFolder.instance.select(folder);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          content: Text(
            context.l10n.snackbarFolderPickerFailed(
              context.friendlyError(error),
            ),
          ),
        );
      }
    }
  }

  /// How far ranking has learned the listener, and whether that ranks their
  /// latest songs better than the standard ranking.
  String? _learningSummary() {
    final evaluation = _rankEvaluation.value;
    if (evaluation == null) return null;
    final starting = evaluation.starting, learned = evaluation.learned;
    if (evaluation.tested == 0) {
      return context.l10n.autoplayLearningProgress(
        evaluation.outcomes,
        autoplayRankerMinimum,
      );
    }
    if (starting == null || learned == null) {
      return context.l10n.autoplayLearningWaiting;
    }
    final learnedPercent = (learned * 100).round();
    final startingPercent = (starting * 100).round();
    return evaluation.learnedWins
        ? context.l10n.autoplayLearningTuned(learnedPercent, startingPercent)
        : context.l10n.autoplayLearningStandard(
            learnedPercent,
            startingPercent,
          );
  }

  /// How the mixes and recommendations go, one line each; null until
  /// either has [suggestionShareMinimum] outcomes.
  String? _suggestionSummary() {
    final summary = _suggestionOutcomes.value;
    if (summary == null) return null;
    int? percent(OutcomeShare outcomes) =>
        outcomes.total >= suggestionShareMinimum
        ? (outcomes.share! * 100).round()
        : null;
    final lines = [
      if (percent(summary.mixes) case final mixes?)
        context.l10n.suggestionOutcomesMixes(mixes),
      if (percent(summary.recommendations) case final recommendations?)
        context.l10n.suggestionOutcomesRecommendations(recommendations),
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  /// The settings of the current build. Rows read it, and so do their
  /// callbacks, which run outside build.
  late AppSettings _settings;
  AppSettings get settings => _settings;
  bool get accessibleNavigation => MediaQuery.accessibleNavigationOf(context);
  bool get autoMixActive =>
      settings.autoMix && !(isDesktopPlatform && settings.exclusiveOutput);
  // With AutoMix on, gapless joins only an album's songs played straight.
  bool get gaplessApplies => !autoMixActive || settings.autoMixAlbumsStraight;
  // Linux opens a chosen ALSA device; the other desktops use the default.
  bool get linuxDevice =>
      settings.exclusiveOutput && defaultTargetPlatform == TargetPlatform.linux;
  bool get macSpatialAudio =>
      spatialAudioPlatform == SpatialAudioPlatform.macos;
  ColorScheme get colorScheme => Theme.of(context).colorScheme;
  String get coverStyle =>
      settings.playerCoverStyleFor(mornye: context.isMornye);
  // The charging rule applies to Android's background sweep only.
  bool get chargingOption => settings.songAnalysis && Platform.isAndroid;
  bool get androidAudio => _androidAudio;
  // Only Android keeps playing after the app leaves its recent apps.
  bool get recentsOption => defaultTargetPlatform == TargetPlatform.android;
  bool get _phone => materialRefreshedLayout(context);

  /// A row's description and its notes: a line each in Material, where the
  /// description is the short one, and paragraphs in Mornye.
  String _notes(String phone, String other, [List<String> notes = const []]) =>
      [_phone ? phone : other, ...notes].join(_phone ? '\n' : '\n\n');

  @override
  Widget build(BuildContext context) {
    _settings = ref.watch(settingsProvider);
    // Material splits the page into a short list of smaller pages.
    if (materialRefreshedLayout(context)) return _buildPhone(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.libraryPlayback),
          ..._allSlivers(),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// Every part in one list, as in Mornye and on a TV.
  List<Widget> _allSlivers() => [
    ...settingsSectionSlivers(
      title: context.l10n.sectionPlayer,
      children: [_externalPlayerRow(), _builtInPlayerRow()],
    ),
    // Everything below shapes the built-in player.
    if (!settings.usesBuiltInPlayer) _externalPlayerNote(),
    if (settings.usesBuiltInPlayer) ...[
      ...settingsSectionSlivers(
        title: context.l10n.sectionVolumeAndTransitions,
        children: [
          _equalizerRow(),
          _tempoRow(),
          _normalizationRow(),
          if (settings.playbackNormalization) ...[
            _normalizationModeRow(),
            _normalizationBoostRow(),
          ],
          if (fineVolumeAvailable) _preciseVolumeRow(),
          _confirmLoudRow(),
          if (settings.confirmLoudVolume) _loudLevelRow(),
          if (!isDesktopPlatform) ...[
            _hapticsRow(),
            if (settings.musicHaptics) _hapticsDetailRow(),
          ],
          _gaplessRow(),
          _autoMixRow(),
        ],
      ),
      if (autoMixActive) ...[
        SliverToBoxAdapter(
          child: SettingsSectionHeader(
            title: context.l10n.autoMixSettingsTitle,
          ),
        ),
        const SliverToBoxAdapter(child: AutoMixSettings()),
      ],
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.autoplayFromLibrary),
      ),
      SliverToBoxAdapter(child: _autoplayGroup()),
      ...settingsSectionSlivers(
        title: context.l10n.sectionPlaybackQueue,
        children: [_noDuplicatesRow(), _lockQueueRow()],
      ),
      ...settingsSectionSlivers(
        title: context.l10n.settingsSpokenSection,
        children: [_skipBackRow(), _skipForwardRow(), _resumeRewindRow()],
      ),
      ...settingsSectionSlivers(
        title: context.l10n.playbackAutomation,
        children: [
          // Mute and headphone routes come from mobile system audio.
          if (!isDesktopPlatform) ...[_pauseOnMuteRow(), _headphoneResumeRow()],
          _shuffleWhenEmptyRow(),
          if (recentsOption) _stopWhenClearedRow(),
        ],
      ),
      ...settingsSectionSlivers(
        title: context.l10n.playerCoverStyle,
        children: [
          // A computer's Now Playing keeps one cover and lyrics layout.
          if (!isDesktopPlatform) ...[
            ..._coverStyleRows(),
            _coverSizeRow(),
            _coverFadeRow(),
            _coverWholeRow(),
          ],
          _movingBackgroundRow(),
          if (!isDesktopPlatform) ...[
            _landscapeLyricsRow(),
            _autoHideLyricsRow(),
            _compactPlayerRow(),
          ],
        ],
      ),
      ...settingsSectionSlivers(
        title: context.l10n.motionArtwork,
        children: [
          _artworkFolderRow(),
          if (TrackArtworkFolder.instance.enabled) ...[
            _artworkRefreshRow(),
            _artworkDisconnectRow(),
          ],
          _motionArtworkRow(),
          // The desktop player sits in a side panel, where artwork
          // has no screen to fill.
          if (context.isMornye && !isDesktopPlatform) ...[
            _fullScreenMotionRow(),
            _motionHideStatusBarRow(),
          ],
        ],
      ),
      ..._accountSlivers(),
      ..._otherOutputSlivers(),
      if (androidAudio)
        ...settingsSectionSlivers(
          title: context.l10n.sectionAudioOutput,
          connected: true,
          children: [
            _newEngineRow(),
            // Phones and tablets only; media3 does the skipping.
            if (!isAndroidTv) _skipSilenceRow(),
            // TV output is HDMI or a soundbar, outside the spatializer.
            if (!isAndroidTv)
              const _SpatialAudioItem(platform: SpatialAudioPlatform.android),
            _usbBitPerfectRow(),
            if (settings.usbBitPerfect) ...[
              _usbDirectRow(),
              if (settings.usbDirect) ...[
                _usbDsdRow(),
                _usbMaxRateRow(),
                _usbDitherRow(),
                _usbFixedVolumeRow(),
                _usbHardwareVolumeRow(),
              ],
              _dapExclusiveRow(),
            ],
          ],
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ...settingsSectionSlivers(
        title: context.l10n.listeningStats,
        children: [_listeningStatsRow()],
      ),
    ],
  ];

  /// Material's page: the list of parts, or one part with its own title.
  Widget _buildPhone(BuildContext context) {
    final section = widget.section ?? _searchSection;
    final slivers = section == null
        ? _landingSlivers()
        : [
            if (settings.usesBuiltInPlayer)
              ..._sectionSlivers(section)
            else
              _externalPlayerNote(),
          ];
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: section == null
                ? context.l10n.libraryPlayback
                : _sectionTitle(section),
          ),
          ...slivers,
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// The parts Material lists, in the order shown.
  List<List<PlaybackSettingsSection>> get _sectionRuns => [
    // Android's output rows fill a part; elsewhere they join the volume ones.
    if (androidAudio)
      const [PlaybackSettingsSection.volume, PlaybackSettingsSection.output]
    else
      const [PlaybackSettingsSection.sound],
    const [
      PlaybackSettingsSection.upNext,
      PlaybackSettingsSection.controls,
      PlaybackSettingsSection.playerScreen,
    ],
  ];

  /// The output rows a device has: Android's own, spatial audio on iOS, or a
  /// computer's output device.
  bool get _hasOutput =>
      androidAudio ||
      spatialAudioPlatform == SpatialAudioPlatform.ios ||
      isDesktopPlatform;

  IconData _sectionIcon(PlaybackSettingsSection section) => switch (section) {
    PlaybackSettingsSection.sound ||
    PlaybackSettingsSection.volume => Icons.volume_up_outlined,
    PlaybackSettingsSection.output => Icons.speaker_outlined,
    PlaybackSettingsSection.upNext => Icons.queue_music_rounded,
    PlaybackSettingsSection.playerScreen => Icons.album_outlined,
    PlaybackSettingsSection.controls =>
      isDesktopPlatform ? Icons.skip_next_outlined : Icons.headphones_outlined,
  };

  String _sectionTitle(PlaybackSettingsSection section) {
    final l10n = context.l10n;
    return switch (section) {
      PlaybackSettingsSection.sound => l10n.playbackSound,
      PlaybackSettingsSection.volume => l10n.nowPlayingVolume,
      PlaybackSettingsSection.output => l10n.sectionAudioOutput,
      PlaybackSettingsSection.upNext => l10n.nowPlayingUpNext,
      PlaybackSettingsSection.playerScreen => l10n.playbackPlayerScreen,
      // A computer has no headphone or vibration rows.
      PlaybackSettingsSection.controls =>
        isDesktopPlatform
            ? l10n.playbackControlsComputer
            : l10n.playbackControls,
    };
  }

  String _sectionHint(PlaybackSettingsSection section) {
    final l10n = context.l10n;
    return switch (section) {
      PlaybackSettingsSection.sound =>
        _hasOutput ? l10n.playbackSoundHint : l10n.playbackVolumeHint,
      PlaybackSettingsSection.volume => l10n.playbackVolumeHint,
      PlaybackSettingsSection.output => l10n.playbackAudioOutputHint,
      PlaybackSettingsSection.upNext => l10n.playbackUpNextHint,
      PlaybackSettingsSection.playerScreen =>
        isDesktopPlatform
            ? l10n.playbackPlayerScreenComputerHint
            : l10n.playbackPlayerScreenHint,
      PlaybackSettingsSection.controls =>
        isDesktopPlatform
            ? l10n.playbackControlsComputerHint
            : l10n.playbackControlsHint,
    };
  }

  void _openSection(PlaybackSettingsSection section) => pushPage<void>(
    context,
    (_) => MornyeSettingsTheme(child: PlaybackSettingsPage(section: section)),
  );

  List<Widget> _landingSlivers() {
    final l10n = context.l10n;
    SettingsCategoryRow part(PlaybackSettingsSection section) =>
        SettingsCategoryRow(
          icon: _sectionIcon(section),
          title: _sectionTitle(section),
          description: _sectionHint(section),
          onTap: () => _openSection(section),
        );
    return [
      if (settings.usesBuiltInPlayer) ...[
        SliverToBoxAdapter(
          child: SettingsGroup(
            connected: true,
            children: [
              SettingsCategoryRow(
                icon: Icons.equalizer,
                title: l10n.equalizerTitle,
                titleTrailing: const BetaBadge(),
                description: l10n.equalizerHint,
                onTap: () =>
                    pushPage<void>(context, (_) => const EqualizerScreen()),
              ),
              SettingsCategoryRow(
                icon: Icons.speed_outlined,
                title: l10n.playbackTempoTitle,
                description:
                    playbackTempoSettingsSummary(l10n, settings) ??
                    l10n.playbackTempoDescription,
                onTap: () => showPlaybackTempoSheet(context),
              ),
              for (final section in _sectionRuns.first) part(section),
            ],
          ),
        ),
        for (final run in _sectionRuns.skip(1))
          SliverToBoxAdapter(
            child: SettingsGroup(
              connected: true,
              children: [for (final section in run) part(section)],
            ),
          ),
        SliverToBoxAdapter(
          child: SettingsGroup(
            connected: true,
            children: [
              SettingsCategoryRow(
                icon: Icons.insights_outlined,
                title: l10n.listeningStats,
                description: l10n.listeningStatsHint,
                onTap: _openListeningStats,
              ),
            ],
          ),
        ),
        ..._landingAccountSlivers(),
      ],
      ...settingsSectionSlivers(
        title: l10n.sectionPlayer,
        children: [_externalPlayerRow(), _builtInPlayerRow()],
      ),
      if (!settings.usesBuiltInPlayer) _externalPlayerNote(),
    ];
  }

  /// The accounts as one labelled group of the landing, too few rows for a
  /// page; a search for a service lands on its card.
  List<Widget> _landingAccountSlivers() {
    final runtime = ref.read(musicPlayerRuntimeProvider);
    // The accounts read as one connected group, like the page's others.
    final accounts = <(String, Widget Function(AccountRun run))>[
      if (Platform.isAndroid || Platform.isIOS || isDesktopPlatform)
        ('Discord', (run) => DiscordPresenceSettings(run: run, brief: true)),
      ('Last.fm', (run) => LastfmSettings(service: runtime.lastfm, run: run)),
      (
        'Libre.fm',
        (run) => LastfmSettings(
          service: runtime.librefm,
          serviceName: 'Libre.fm',
          run: run,
        ),
      ),
      (
        'ListenBrainz',
        (run) => ListenBrainzSettings(service: runtime.listenBrainz, run: run),
      ),
    ];
    return [
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.playbackAccounts),
      ),
      for (final (index, (label, account)) in accounts.indexed)
        SliverToBoxAdapter(
          child: SettingsSearchTarget(
            label: label,
            child: account((
              first: index == 0,
              last: index == accounts.length - 1,
            )),
          ),
        ),
    ];
  }

  List<Widget> _sectionSlivers(PlaybackSettingsSection section) =>
      switch (section) {
        PlaybackSettingsSection.sound => [
          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: context.l10n.nowPlayingVolume),
          ),
          ..._volumeSlivers(),
          if (isDesktopPlatform)
            ..._otherOutputSlivers()
          else if (_hasOutput) ...[
            SliverToBoxAdapter(
              child: SettingsSectionHeader(
                title: context.l10n.sectionAudioOutput,
              ),
            ),
            ..._outputSlivers(),
          ],
        ],
        PlaybackSettingsSection.volume => _volumeSlivers(titled: true),
        PlaybackSettingsSection.output => _outputSlivers(titled: true),
        PlaybackSettingsSection.upNext => [
          ..._songChangeSlivers(),
          ..._upNextSlivers(),
        ],
        PlaybackSettingsSection.playerScreen => _playerScreenSlivers(),
        PlaybackSettingsSection.controls => _controlSlivers(),
      };

  Widget _heading(String title) =>
      SliverToBoxAdapter(child: SettingsSectionHeader(title: title));

  /// The leveling and volume bar groups, each under its own heading when
  /// [titled], as the Volume part shows them.
  List<Widget> _volumeSlivers({bool titled = false}) => [
    if (titled) _heading(context.l10n.playbackLoudness),
    SliverToBoxAdapter(
      child: SettingsRevealGroup(
        children: [
          SettingsPreviewRow(
            height: NormalizationPreview.height,
            child: NormalizationPreview(
              on: settings.playbackNormalization && !settings.usbBitPerfect,
              album: settings.playbackNormalizationMode == 'album',
              boost: settings.playbackNormalizationBoost,
              preamp: settings.playbackNormalizationPreamp,
            ),
          ),
          _normalizationRow(),
          SettingsReveal(
            visible: settings.playbackNormalization,
            child: _normalizationModeRow(),
          ),
          SettingsReveal(
            visible: settings.playbackNormalization,
            child: _normalizationBoostRow(),
          ),
        ],
      ),
    ),
    if (titled) _heading(context.l10n.playbackVolumeBar),
    SliverToBoxAdapter(
      child: SettingsRevealGroup(
        children: [
          SettingsPreviewRow(
            height: LoudVolumePreview.height,
            child: LoudVolumePreview(
              on: settings.confirmLoudVolume,
              level: settings.loudVolumeLevel,
            ),
          ),
          _confirmLoudRow(),
          SettingsReveal(
            visible: settings.confirmLoudVolume,
            child: _loudLevelRow(),
          ),
          // Android always has it; the audio override lets tests reach it.
          if (fineVolumeAvailable || androidAudio) _preciseVolumeRow(),
        ],
      ),
    ),
  ];

  // Bit-perfect output turns both AutoMix and gapless off.
  TransitionPreviewMode get _transitionMode => settings.usbBitPerfect
      ? TransitionPreviewMode.pause
      : autoMixActive
      ? TransitionPreviewMode.blend
      : settings.gaplessPlayback && gaplessApplies
      ? TransitionPreviewMode.gapless
      : TransitionPreviewMode.pause;

  List<Widget> _songChangeSlivers() => [
    SliverToBoxAdapter(
      child: SettingsSectionHeader(title: context.l10n.playbackSongChanges),
    ),
    SliverToBoxAdapter(
      child: SettingsRevealGroup(
        children: [
          SettingsPreviewRow(
            height: SongChangePreview.height,
            child: SongChangePreview(
              mode: _transitionMode,
              blendLength: blendLengthOf(settings.autoMixDuration),
            ),
          ),
          _gaplessRow(),
          _autoMixRow(),
        ],
      ),
    ),
    SliverToBoxAdapter(
      child: SettingsReveal(
        visible: autoMixActive,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSectionHeader(title: context.l10n.autoMixSettingsTitle),
            const AutoMixSettings(),
          ],
        ),
      ),
    ),
  ];

  // The last values, shown while their rows fold away.
  String? _lastSuggestions;
  SongAnalysisProgress? _lastAnalysis;

  List<Widget> _upNextSlivers() => [
    SliverToBoxAdapter(
      child: SettingsSectionHeader(title: context.l10n.queueAutoplay),
    ),
    SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: _analysisListenable,
        builder: (context, _) {
          final suggestions = _suggestions();
          _lastSuggestions = suggestions ?? _lastSuggestions;
          return SettingsRevealGroup(
            children: [
              SettingsPreviewRow(
                height: AutoplayPreview.height,
                child: AutoplayPreview(
                  on: settings.autoplay && settings.playerMode == 'internal',
                  randomness: settings.autoplayRandomness,
                ),
              ),
              _autoplayRow(),
              SettingsReveal(
                visible: settings.autoplay,
                label: context.l10n.autoplayRandomness,
                child: const AutoplayRandomnessSlider(),
              ),
              _personalizationRow(),
              SettingsReveal(
                visible: settings.autoplayPersonalization,
                child: _resetLearningRow(),
              ),
              SettingsReveal(
                visible: suggestions != null,
                child: _suggestionsRow(_lastSuggestions ?? ''),
              ),
            ],
          );
        },
      ),
    ),
    ...settingsFigureSectionSlivers(
      title: context.l10n.sectionPlaybackQueue,
      children: [
        SettingsPreviewRow(
          height: QueuePreview.height,
          child: QueuePreview(
            noDuplicates: settings.queueNoDuplicates,
            locked: settings.queueLocked,
          ),
        ),
        _noDuplicatesRow(),
        _lockQueueRow(),
      ],
    ),
    // Last: rarely changed, and clearing it cannot be undone.
    _heading(context.l10n.songAnalysis),
    SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: _analysisListenable,
        builder: (context, _) {
          final analysis = _analysisProgress();
          _lastAnalysis = analysis ?? _lastAnalysis;
          return SettingsRevealGroup(
            children: [
              _songAnalysisRow(showDivider: true),
              if (Platform.isAndroid)
                SettingsReveal(
                  visible: chargingOption,
                  child: _analysisChargingRow(showDivider: true),
                ),
              SettingsReveal(
                visible: analysis != null,
                child: _clearAnalysisRow(
                  _lastAnalysis ??
                      const SongAnalysisProgress(analyzed: 0, total: 0),
                ),
              ),
            ],
          );
        },
      ),
    ),
  ];

  List<Widget> _playerScreenSlivers() {
    final card = coverStyle == 'default';
    return [
      // A computer's Now Playing keeps one cover and lyrics layout.
      if (!isDesktopPlatform) ...[
        SliverToBoxAdapter(
          child: SettingsSectionHeader(title: context.l10n.playerCoverStyle),
        ),
        SliverToBoxAdapter(
          child: SettingsRevealGroup(
            children: [
              SettingsPreviewRow(
                height: 112,
                child: PlayerCoverPreview(
                  fullScreen: !card,
                  size: settings.playerCoverSize,
                  fade: settings.playerCoverFade,
                  whole: settings.playerCoverWhole,
                ),
              ),
              ..._coverStyleRows(),
              SettingsReveal(
                visible: card,
                label: context.l10n.playerCoverSize,
                child: _coverSizeRow(),
              ),
              SettingsReveal(
                visible: !card,
                label: context.l10n.playerCoverFade,
                child: _coverFadeRow(),
              ),
              SettingsReveal(visible: !card, child: _coverWholeRow()),
            ],
          ),
        ),
        ...settingsFigureSectionSlivers(
          title: context.l10n.sectionLyrics,
          children: [
            SettingsPreviewRow(
              height: LyricsViewPreview.height,
              child: LyricsViewPreview(
                compact: settings.compactPlayer,
                autoHide: settings.shouldAutoHideLyricsControls(
                  accessibleNavigation: accessibleNavigation,
                ),
                artBeside: settings.landscapeLyricsArtwork,
              ),
            ),
            _landscapeLyricsRow(),
            _autoHideLyricsRow(),
            _compactPlayerRow(),
          ],
        ),
      ],
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.motionArtwork),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [_motionArtworkRow(), _movingBackgroundRow()],
        ),
      ),
      // Last: covers from the listener's own files, which few set up.
      _heading(context.l10n.playbackOwnArtwork),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _artworkFolderRow(),
            SettingsReveal(
              visible: TrackArtworkFolder.instance.enabled,
              child: _artworkRefreshRow(),
            ),
            SettingsReveal(
              visible: TrackArtworkFolder.instance.enabled,
              child: _artworkDisconnectRow(),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _controlSlivers() => [
    ...settingsFigureSectionSlivers(
      title: context.l10n.playbackAutomation,
      children: [
        // Mute and headphone routes come from mobile system audio.
        if (!isDesktopPlatform) ...[
          SettingsPreviewRow(
            height: HeadphonesPreview.height,
            child: HeadphonesPreview(
              mode: settings.playerMode == 'internal'
                  ? settings.headphoneResume
                  : 'off',
            ),
          ),
          _headphoneResumeRow(),
          _pauseOnMuteRow(),
        ],
        _shuffleWhenEmptyRow(),
        if (recentsOption) _stopWhenClearedRow(),
      ],
    ),
    ...settingsFigureSectionSlivers(
      title: context.l10n.settingsSpokenSection,
      children: [
        SettingsPreviewRow(
          height: SkipButtonsPreview.height,
          child: SkipButtonsPreview(
            back: settings.skipBackSeconds,
            forward: settings.skipForwardSeconds,
            rewind: settings.resumeRewind,
          ),
        ),
        _skipBackRow(),
        _skipForwardRow(),
        _resumeRewindRow(),
      ],
    ),
    if (!isDesktopPlatform) ...[
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.playbackVibration),
      ),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: HapticsPreview.height,
              child: HapticsPreview(
                on: settings.musicHaptics && settings.playerMode == 'internal',
                sensitivity: settings.musicHapticsSensitivity,
                strength: settings.musicHapticsStrength,
              ),
            ),
            _hapticsRow(),
            SettingsReveal(
              visible: settings.musicHaptics,
              child: _hapticsDetailRow(),
            ),
          ],
        ),
      ),
    ],
  ];

  OutputPath get _outputPath => !settings.usbBitPerfect
      ? OutputPath.mixed
      : settings.usbDirect || settings.dapExclusive
      ? OutputPath.direct
      : OutputPath.untouched;

  Widget _spatialGroup(SpatialAudioPlatform platform) => SettingsGroup(
    connected: true,
    children: [
      SettingsPreviewRow(
        height: SpatialAudioPreview.height,
        child: SpatialAudioPreview(on: settings.spatialAudio),
      ),
      _SpatialAudioItem(platform: platform, showDivider: false),
    ],
  );

  /// The output groups, each under its own heading when [titled], as
  /// Android's Audio output part shows them.
  List<Widget> _outputSlivers({bool titled = false}) => [
    if (androidAudio) ...[
      if (!isAndroidTv) ...[
        if (titled) _heading(context.l10n.spatialAudio),
        SliverToBoxAdapter(child: _spatialGroup(SpatialAudioPlatform.android)),
      ],
      if (titled) _heading(context.l10n.playbackEngine),
      // Skipping silence needs the new engine, so the two stay together.
      SliverToBoxAdapter(
        child: SettingsGroup(
          children: [
            if (!isAndroidTv)
              SettingsPreviewRow(
                height: SkipSilencePreview.height,
                child: SkipSilencePreview(
                  skipping: settings.skipSilence && settings.media3Engine,
                ),
              ),
            _newEngineRow(),
            if (!isAndroidTv) _skipSilenceRow(),
          ],
        ),
      ),
      // Named for who needs it, so others can pass it by.
      if (titled) _heading(context.l10n.playbackUsbDacs),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            SettingsPreviewRow(
              height: OutputPathPreview.height,
              child: OutputPathPreview(
                path: _outputPath,
                usb: settings.usbBitPerfect && !settings.dapExclusive,
              ),
            ),
            _usbBitPerfectRow(),
            SettingsReveal(
              visible: settings.usbBitPerfect,
              child: _usbDirectRow(),
            ),
            for (final row in [
              _usbDsdRow(),
              _usbMaxRateRow(),
              _usbDitherRow(),
              _usbFixedVolumeRow(),
              _usbHardwareVolumeItem(),
            ])
              SettingsReveal(
                visible: settings.usbBitPerfect && settings.usbDirect,
                child: row,
              ),
            SettingsReveal(
              visible: settings.usbBitPerfect,
              child: _dapExclusiveRow(),
            ),
          ],
        ),
      ),
    ] else if (spatialAudioPlatform == SpatialAudioPlatform.ios)
      SliverToBoxAdapter(child: _spatialGroup(SpatialAudioPlatform.ios)),
  ];

  Widget _externalPlayerRow() => SettingsItem(
    icon: Icons.open_in_new,
    title: context.l10n.libraryExternalPlayer,
    subtitle: context.l10n.libraryExternalPlayerSubtitle,
    selected: settings.playerMode == 'external',
    trailing: SettingsChoiceMark(selected: settings.playerMode == 'external'),
    onTap: () => ref.read(settingsProvider.notifier).setPlayerMode('external'),
  );

  Widget _builtInPlayerRow() => SettingsItem(
    icon: Icons.play_circle_outline,
    title: context.l10n.libraryBuiltInPreviewPlayer,
    subtitle: context.l10n.libraryBuiltInPreviewPlayerSubtitle,
    selected: settings.playerMode == 'internal',
    trailing: SettingsChoiceMark(selected: settings.playerMode == 'internal'),
    onTap: () => ref.read(settingsProvider.notifier).setPlayerMode('internal'),
    showDivider: false,
  );

  Widget _externalPlayerNote() => SliverToBoxAdapter(
    child: SettingsInfoCard(
      icon: Icons.info_outline,
      message: context.l10n.playbackExternalHidden,
    ),
  );

  Widget _equalizerRow() => SettingsItem(
    icon: Icons.equalizer,
    title: context.l10n.equalizerTitle,
    titleTrailing: const BetaBadge(),
    subtitle: context.l10n.equalizerDescription,
    onTap: () => pushPage<void>(context, (_) => const EqualizerScreen()),
  );

  Widget _tempoRow() => SettingsItem(
    icon: Icons.speed_outlined,
    title: context.l10n.playbackTempoTitle,
    subtitle:
        playbackTempoSettingsSummary(context.l10n, settings) ??
        context.l10n.playbackTempoDescription,
    onTap: () => showPlaybackTempoSheet(context),
  );

  Widget _normalizationRow() => SettingsSwitchItem(
    icon: Icons.graphic_eq,
    title: context.l10n.libraryPlaybackNormalization,
    subtitle: _notes(
      context.l10n.playbackNormalizationHint,
      context.l10n.libraryPlaybackNormalizationSubtitle,
      [if (settings.usbBitPerfect) context.l10n.playbackOffWhileBitPerfect],
    ),
    value: settings.playbackNormalization,
    enabled: !settings.usbBitPerfect,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPlaybackNormalization(value),
  );

  Widget _normalizationModeRow() =>
      PlaybackNormalizationSettings(enabled: !settings.usbBitPerfect);

  Widget _normalizationBoostRow() => SettingsSwitchItem(
    icon: Icons.trending_up,
    title: context.l10n.playbackNormalizationBoost,
    subtitle: _notes(
      context.l10n.playbackNormalizationBoostHint,
      context.l10n.playbackNormalizationBoostSubtitle,
      [if (settings.usbBitPerfect) context.l10n.playbackOffWhileBitPerfect],
    ),
    value: settings.playbackNormalizationBoost,
    enabled: !settings.usbBitPerfect,
    onChanged: (value) => ref
        .read(settingsProvider.notifier)
        .setPlaybackNormalizationBoost(value),
  );

  Widget _preciseVolumeRow() => FutureBuilder<void>(
    future: FinePlayerVolume.instance.restore(),
    builder: (context, snapshot) => ValueListenableBuilder<int?>(
      valueListenable: FinePlayerVolume.instance,
      builder: (context, percent, _) => _withPreview(
        SettingsPreviewRow(
          height: FineVolumePreview.height,
          child: FineVolumePreview(fine: percent != null),
        ),
        _preciseVolumeSwitch(snapshot, percent),
      ),
    ),
  );

  /// [row] under its own [preview] on a phone, as one row of its group.
  Widget _withPreview(Widget preview, Widget row) => _phone
      ? Column(mainAxisSize: MainAxisSize.min, children: [preview, row])
      : row;

  Widget _preciseVolumeSwitch(AsyncSnapshot<void> snapshot, int? percent) =>
      SettingsSwitchItem(
        icon: Icons.tune_rounded,
        title: context.l10n.precisePlayerVolume,
        subtitle: _phone
            ? context.l10n.precisePlayerVolumeShortHint
            : context.l10n.precisePlayerVolumeHint,
        enabled: snapshot.connectionState == ConnectionState.done,
        value: percent != null,
        onChanged: (enabled) async {
          if (!enabled &&
              (percent ?? 100) < 100 &&
              !await showAppConfirmDialog(
                context,
                title: context.l10n.confirmLoudVolumeTitle,
                message: context.l10n.precisePlayerVolumeReset,
                confirmLabel: context.l10n.confirmLoudVolumeContinue,
                cancelIsDefault: true,
              )) {
            return;
          }
          await FinePlayerVolume.instance.setPercent(enabled ? 100 : null);
        },
      );

  Widget _confirmLoudRow() => SettingsSwitchItem(
    icon: Icons.volume_up_outlined,
    title: context.l10n.confirmLoudVolume,
    subtitle: _notes(
      context.l10n.confirmLoudVolumeHint,
      context.l10n.confirmLoudVolumeDescription,
    ),
    value: settings.confirmLoudVolume,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setConfirmLoudVolume(value),
  );

  Widget _loudLevelRow() => _LoudVolumeLevelChoice(
    level: settings.loudVolumeLevel,
    onChanged: ref.read(settingsProvider.notifier).setLoudVolumeLevel,
  );

  Widget _hapticsRow() => SettingsSwitchItem(
    icon: Icons.vibration,
    title: context.l10n.musicHaptics,
    subtitle: context.l10n.musicHapticsDescription,
    value: settings.musicHaptics,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setMusicHaptics(value),
  );

  Widget _hapticsDetailRow() =>
      MusicHapticsSettings(enabled: settings.playerMode == 'internal');

  Widget _gaplessRow() =>
      SettingsSwitchItem(
        icon: Icons.linear_scale,
        title: context.l10n.gaplessPlayback,
        subtitle: _notes(
          context.l10n.gaplessPlaybackHint,
          context.l10n.gaplessPlaybackDescription,
          [
            if (settings.usbBitPerfect)
              context.l10n.playbackOffWhileBitPerfect
            else if (autoMixActive && settings.autoMixAlbumsStraight)
              context.l10n.gaplessPlaybackAutoMixAlbums
            else if (autoMixActive)
              context.l10n.skipSilenceAutoMix,
          ],
        ),
        value: settings.gaplessPlayback && gaplessApplies,
        enabled:
            settings.playerMode == 'internal' &&
            gaplessApplies &&
            !settings.usbBitPerfect,
        onChanged: (value) =>
            ref.read(settingsProvider.notifier).setGaplessPlayback(value),
      );

  Widget _autoMixRow() => SettingsSwitchItem(
    icon: Icons.compare_arrows,
    title: 'AutoMix',
    subtitle:
        _notes(context.l10n.autoMixHint, context.l10n.autoMixDescription, [
          if (settings.usbBitPerfect)
            context.l10n.playbackOffWhileBitPerfect
          else if (isDesktopPlatform && settings.exclusiveOutput)
            context.l10n.playbackOffWhileExclusiveOutput,
        ]),
    value: autoMixActive,
    enabled:
        !settings.usbBitPerfect &&
        !(isDesktopPlatform && settings.exclusiveOutput),
    onChanged: (value) => ref.read(settingsProvider.notifier).setAutoMix(value),
    showDivider: false,
  );

  /// The analysis behind the Song analysis rows, or null before any.
  SongAnalysisProgress? _analysisProgress() {
    final progress = _songAnalysis.progress.value;
    return progress != null &&
            progress.total > 0 &&
            (settings.songAnalysis || progress.completed > 0)
        ? progress
        : null;
  }

  String? _suggestions() =>
      settings.autoplayPersonalization ? _suggestionSummary() : null;

  Widget _autoplayGroup() => ListenableBuilder(
    listenable: _analysisListenable,
    builder: (context, _) {
      final analysis = _analysisProgress();
      final suggestions = _suggestions();
      return SettingsGroup(
        children: [
          _autoplayRow(),
          const AutoplayRandomnessSlider(),
          _personalizationRow(),
          if (settings.autoplayPersonalization) _resetLearningRow(),
          if (suggestions != null) _suggestionsRow(suggestions),
          _songAnalysisRow(showDivider: chargingOption || analysis != null),
          if (chargingOption)
            _analysisChargingRow(showDivider: analysis != null),
          if (analysis != null) _clearAnalysisRow(analysis),
        ],
      );
    },
  );

  Widget _autoplayRow() => SettingsSwitchItem(
    icon: Icons.playlist_play_rounded,
    title: context.l10n.autoplayFromLibrary,
    subtitle: context.l10n.autoplayDescription,
    value: settings.autoplay,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setAutoplay(value),
  );

  Widget _personalizationRow() => SettingsSwitchItem(
    icon: Icons.auto_awesome_outlined,
    title: context.l10n.autoplayPersonalization,
    subtitle: _phone
        ? context.l10n.autoplayPersonalizationHint
        : context.l10n.autoplayPersonalizationDescription,
    value: settings.autoplayPersonalization,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setAutoplayPersonalization(value),
  );

  Widget _resetLearningRow() => SettingsItem(
    icon: Icons.restart_alt,
    title: context.l10n.autoplayResetLearning,
    subtitle: _learningSummary(),
    onTap: _confirmResetLearning,
  );

  Widget _suggestionsRow(String suggestions) => SettingsItem(
    icon: Icons.insights_outlined,
    title: context.l10n.suggestionOutcomesTitle,
    subtitle: suggestions,
  );

  Widget _songAnalysisRow({required bool showDivider}) => SettingsSwitchItem(
    icon: Icons.multitrack_audio,
    title: context.l10n.songAnalysis,
    subtitle: _phone
        ? context.l10n.songAnalysisHint
        : context.l10n.songAnalysisDescription,
    value: settings.songAnalysis,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setSongAnalysis(value),
    showDivider: showDivider,
  );

  Widget _analysisChargingRow({required bool showDivider}) =>
      SettingsSwitchItem(
        icon: Icons.battery_charging_full,
        title: context.l10n.songAnalysisOnlyWhileCharging,
        subtitle: _phone
            ? context.l10n.songAnalysisOnlyWhileChargingHint
            : context.l10n.songAnalysisOnlyWhileChargingDescription,
        value: settings.songAnalysisOnlyWhileCharging,
        enabled: settings.playerMode == 'internal',
        onChanged: (value) => ref
            .read(settingsProvider.notifier)
            .setSongAnalysisOnlyWhileCharging(value),
        showDivider: showDivider,
      );

  Widget _clearAnalysisRow(SongAnalysisProgress analysis) => SettingsItem(
    icon: Icons.delete_outline,
    title: context.l10n.songAnalysisClear,
    subtitle: analysis.skipped > 0
        ? context.l10n.songAnalysisProgressWithSkipped(
            analysis.analyzed,
            analysis.total,
            analysis.skipped,
          )
        : context.l10n.songAnalysisProgress(analysis.analyzed, analysis.total),
    footer: settings.songAnalysis && analysis.completed < analysis.total
        ? AppProgressIndicator.linear(
            value: analysis.completed / analysis.total,
            trackColor: colorScheme.surfaceContainerHighest,
            wavy: false,
          )
        : null,
    onTap: analysis.completed > 0 ? _confirmClearAnalysis : null,
    showDivider: false,
  );

  Widget _noDuplicatesRow() => SettingsSwitchItem(
    icon: Icons.playlist_remove,
    title: context.l10n.queueNoDuplicates,
    subtitle: _phone
        ? context.l10n.queueNoDuplicatesHint
        : context.l10n.queueNoDuplicatesDescription,
    value: settings.queueNoDuplicates,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setQueueNoDuplicates(value),
  );

  Widget _lockQueueRow() => SettingsSwitchItem(
    icon: Icons.lock_outline,
    title: context.l10n.queueLock,
    subtitle: _phone
        ? context.l10n.queueLockHint
        : context.l10n.queueLockDescription,
    value: settings.queueLocked,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setQueueLocked(value),
    showDivider: false,
  );

  Widget _skipBackRow() => SettingsItem(
    icon: Icons.replay,
    title: context.l10n.settingsSkipBack,
    subtitle: _notes(
      context.l10n.spokenSeconds(settings.skipBackSeconds),
      context.l10n.spokenSeconds(settings.skipBackSeconds),
      [context.l10n.settingsSkipBackSubtitle],
    ),
    onTap: () => _showSkipInterval(
      title: context.l10n.settingsSkipBack,
      current: settings.skipBackSeconds,
      onChosen: ref.read(settingsProvider.notifier).setSkipBackSeconds,
    ),
  );

  Widget _skipForwardRow() => SettingsItem(
    icon: Icons.forward_30,
    title: context.l10n.settingsSkipForward,
    subtitle: _notes(
      context.l10n.spokenSeconds(settings.skipForwardSeconds),
      context.l10n.spokenSeconds(settings.skipForwardSeconds),
      [context.l10n.settingsSkipForwardSubtitle],
    ),
    onTap: () => _showSkipInterval(
      title: context.l10n.settingsSkipForward,
      current: settings.skipForwardSeconds,
      onChosen: ref.read(settingsProvider.notifier).setSkipForwardSeconds,
    ),
  );

  Widget _resumeRewindRow() => SettingsSwitchItem(
    icon: Icons.history,
    title: context.l10n.settingsResumeRewind,
    subtitle: context.l10n.settingsResumeRewindSubtitle,
    value: settings.resumeRewind,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setResumeRewind(value),
    showDivider: false,
  );

  Widget _pauseOnMuteRow() => SettingsSwitchItem(
    icon: Icons.volume_off_outlined,
    title: context.l10n.playbackPauseOnMute,
    subtitle: _notes(
      context.l10n.playbackPauseOnMuteHint,
      context.l10n.playbackPauseOnMuteDescription,
      [if (settings.usbBitPerfect) context.l10n.playbackOffWhileBitPerfect],
    ),
    value: settings.pauseOnMute,
    enabled: settings.playerMode == 'internal' && !settings.usbBitPerfect,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPauseOnMute(value),
  );

  Widget _headphoneResumeRow() => _HeadphoneResumeChoice(
    mode: settings.headphoneResume,
    enabled: settings.playerMode == 'internal',
    onChanged: (mode) =>
        ref.read(settingsProvider.notifier).setHeadphoneResume(mode),
  );

  Widget _shuffleWhenEmptyRow() => SettingsSwitchItem(
    icon: Icons.shuffle,
    title: context.l10n.playbackShuffleWhenEmpty,
    subtitle: _phone
        ? context.l10n.playbackShuffleWhenEmptyHint
        : context.l10n.playbackShuffleWhenEmptyDescription,
    value: settings.shuffleLibraryWhenEmpty,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setShuffleLibraryWhenEmpty(value),
    showDivider: recentsOption,
  );

  Widget _stopWhenClearedRow() => _withPreview(
    SettingsPreviewRow(
      height: RecentsStopPreview.height,
      child: RecentsStopPreview(stops: settings.stopWhenClearedFromRecents),
    ),
    SettingsSwitchItem(
      icon: Icons.stop_circle_outlined,
      title: context.l10n.playbackStopWhenCleared,
      subtitle: _phone
          ? context.l10n.playbackStopWhenClearedHint
          : context.l10n.playbackStopWhenClearedDescription,
      value: settings.stopWhenClearedFromRecents,
      enabled: settings.playerMode == 'internal',
      onChanged: (value) => ref
          .read(settingsProvider.notifier)
          .setStopWhenClearedFromRecents(value),
      showDivider: false,
    ),
  );

  /// The card and full screen choices, in that order.
  List<Widget> _coverStyleRows() => [
    for (final (style, icon, title, subtitle) in [
      (
        'default',
        Icons.crop_square,
        context.l10n.playerCoverStyleCard,
        context.l10n.playerCoverStyleDefaultDescription,
      ),
      (
        'fullscreen',
        Icons.fullscreen,
        context.l10n.playerCoverStyleFullScreen,
        _phone
            ? context.l10n.playerCoverStyleFullScreenHint
            : context.l10n.playerCoverStyleFullScreenDescription,
      ),
    ])
      SettingsItem(
        icon: icon,
        title: title,
        subtitle: subtitle,
        selected: coverStyle == style,
        trailing: SettingsChoiceMark(selected: coverStyle == style),
        onTap: () =>
            ref.read(settingsProvider.notifier).setPlayerCoverStyle(style),
        showDivider: true,
      ),
  ];

  Widget _coverSizeRow() => SettingsPercentSlider(
    sliderKey: const ValueKey('player-cover-size-slider'),
    title: context.l10n.playerCoverSize,
    description: context.l10n.playerCoverSizeDescription,
    lowLabel: context.l10n.appearanceInterfaceSizeSmaller,
    highLabel: context.l10n.appearanceInterfaceSizeLarger,
    min: minPlayerCoverSize,
    max: maxPlayerCoverSize,
    divisions: 10,
    saved: settings.playerCoverSize,
    // A full screen cover has no card to size.
    enabled: coverStyle == 'default',
    onCommitted: ref.read(settingsProvider.notifier).setPlayerCoverSize,
  );

  Widget _coverFadeRow() => _CoverFadeChoice(
    fade: settings.playerCoverFade,
    // Motion artwork is full screen in Mornye with either style.
    enabled:
        coverStyle == 'fullscreen' ||
        (context.isMornye && settings.motionArtworkEnabled),
    onChanged: (fade) =>
        ref.read(settingsProvider.notifier).setPlayerCoverFade(fade),
  );

  Widget _coverWholeRow() => SettingsSwitchItem(
    icon: Icons.fit_screen_outlined,
    title: context.l10n.playerCoverWhole,
    subtitle: context.l10n.playerCoverWholeDescription,
    value: settings.playerCoverWhole,
    enabled: coverStyle == 'fullscreen',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPlayerCoverWhole(value),
  );

  Widget _movingBackgroundRow() => SettingsSwitchItem(
    icon: Icons.blur_on,
    title: context.l10n.playerMovingBackground,
    subtitle: _phone
        ? context.l10n.playerMovingBackgroundHint
        : context.l10n.playerMovingBackgroundDescription,
    value: settings.playerMovingBackground,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPlayerMovingBackground(value),
  );

  Widget _landscapeLyricsRow() => SettingsSwitchItem(
    icon: Icons.splitscreen_outlined,
    title: context.l10n.landscapeLyricsArtwork,
    subtitle: _notes(
      context.l10n.landscapeLyricsArtworkHint,
      context.l10n.landscapeLyricsArtworkDescription,
      [if (context.isMornye) context.l10n.playbackNotUsedByMornyeStyle],
    ),
    value: settings.landscapeLyricsArtwork,
    enabled: !context.isMornye,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setLandscapeLyricsArtwork(value),
  );

  Widget _autoHideLyricsRow() => SettingsSwitchItem(
    key: const ValueKey('auto-hide-lyrics-controls'),
    icon: Icons.fullscreen,
    title: context.l10n.autoHideLyricsControls,
    subtitle: accessibleNavigation
        ? context.l10n.autoHideLyricsControlsAccessibilityDescription
        : _phone
        ? context.l10n.autoHideLyricsControlsHint
        : context.l10n.autoHideLyricsControlsDescription,
    value: settings.shouldAutoHideLyricsControls(
      accessibleNavigation: accessibleNavigation,
    ),
    onChanged: ref.read(settingsProvider.notifier).setAutoHideLyricsControls,
  );

  Widget _compactPlayerRow() => SettingsSwitchItem(
    icon: Icons.short_text,
    title: context.l10n.compactPlayer,
    subtitle: _notes(
      context.l10n.compactPlayerHint,
      context.l10n.compactPlayerDescription,
      [if (context.isMornye) context.l10n.playbackNotUsedByMornyeStyle],
    ),
    value: settings.compactPlayer,
    enabled: !context.isMornye,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setCompactPlayer(value),
    showDivider: false,
  );

  Widget _artworkFolderRow() => SettingsItem(
    icon: Icons.folder_outlined,
    title: context.l10n.trackArtworkFolder,
    subtitle: [
      if (TrackArtworkFolder.instance.folder case final folder?) folder.name,
      context.l10n.trackArtworkFolderHint,
    ].join('\n'),
    onTap: _pickTrackArtwork,
  );

  Widget _artworkRefreshRow() => SettingsItem(
    icon: Icons.refresh,
    title: context.l10n.trackArtworkRefresh,
    onTap: TrackArtworkFolder.instance.refresh,
  );

  Widget _artworkDisconnectRow() => SettingsItem(
    icon: Icons.folder_off_outlined,
    title: context.l10n.trackArtworkDisconnect,
    onTap: () => TrackArtworkFolder.instance.select(null),
  );

  Widget _motionArtworkRow() => SettingsSwitchItem(
    icon: Icons.motion_photos_on_outlined,
    title: context.l10n.motionArtwork,
    subtitle: _phone
        ? context.l10n.motionArtworkHint
        : context.l10n.motionArtworkDescription,
    value: settings.motionArtworkEnabled,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setMotionArtworkEnabled(value),
    showDivider: context.isMornye && !isDesktopPlatform,
  );

  Widget _fullScreenMotionRow() => SettingsSwitchItem(
    icon: Icons.fullscreen,
    title: context.l10n.motionArtworkFullScreen,
    subtitle: context.l10n.motionArtworkFullScreenDescription,
    value: settings.fullScreenMotionArtwork,
    enabled: settings.motionArtworkEnabled,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setFullScreenMotionArtwork(value),
    showDivider: true,
  );

  Widget _motionHideStatusBarRow() => SettingsSwitchItem(
    icon: Icons.visibility_off_outlined,
    title: context.l10n.motionArtworkHideStatusBar,
    subtitle: context.l10n.motionArtworkHideStatusBarDescription,
    // Appearance's switch already hides it everywhere.
    value: settings.hideStatusBar || settings.hideStatusBarInFullScreenMotion,
    enabled:
        settings.motionArtworkEnabled &&
        settings.fullScreenMotionArtwork &&
        !settings.hideStatusBar,
    onChanged: (value) => ref
        .read(settingsProvider.notifier)
        .setHideStatusBarInFullScreenMotion(value),
    showDivider: false,
  );

  /// Discord, Last.fm, Libre.fm and ListenBrainz, each under its header.
  List<Widget> _accountSlivers() => [
    if (Platform.isAndroid || Platform.isIOS || isDesktopPlatform) ...[
      const SliverToBoxAdapter(child: SettingsSectionHeader(title: 'Discord')),
      const SliverToBoxAdapter(child: DiscordPresenceSettings()),
    ],
    const SliverToBoxAdapter(child: SettingsSectionHeader(title: 'Last.fm')),
    SliverToBoxAdapter(
      child: LastfmSettings(
        service: ref.read(musicPlayerRuntimeProvider).lastfm,
      ),
    ),
    const SliverToBoxAdapter(child: SettingsSectionHeader(title: 'Libre.fm')),
    SliverToBoxAdapter(
      child: LastfmSettings(
        service: ref.read(musicPlayerRuntimeProvider).librefm,
        serviceName: 'Libre.fm',
      ),
    ),
    const SliverToBoxAdapter(
      child: SettingsSectionHeader(title: 'ListenBrainz'),
    ),
    SliverToBoxAdapter(
      child: ListenBrainzSettings(
        service: ref.read(musicPlayerRuntimeProvider).listenBrainz,
      ),
    ),
  ];

  /// The desktop and iOS output sections; Android's is built from rows.
  List<Widget> _otherOutputSlivers() => [
    if (isDesktopPlatform)
      ...settingsSectionSlivers(
        title: context.l10n.sectionAudioOutput,
        children: [
          if (defaultTargetPlatform == TargetPlatform.windows)
            const WindowsDolbySettingItem(),
          if (defaultTargetPlatform == TargetPlatform.windows &&
              settings.windowsDolbyEngine &&
              _dolbyLoudnessSupported)
            _WindowsDolbyLoudnessChoice(
              loudness: settings.windowsDolbyLoudness,
              normalized: settings.playbackNormalization,
              enabled: true,
              onChanged: (value) => ref
                  .read(settingsProvider.notifier)
                  .setWindowsDolbyLoudness(value),
            ),
          ValueListenableBuilder<ExclusiveOutputStatus>(
            valueListenable: playbackExclusiveStatus,
            builder: (context, status, _) {
              final labels = exclusiveOutputLabels(context.l10n);
              return SettingsSwitchItem(
                icon: Icons.speaker_outlined,
                title: labels.title,
                subtitle: [
                  labels.description,
                  if (settings.exclusiveOutput)
                    switch (status) {
                      ExclusiveOutputStatus.pending =>
                        context.l10n.exclusiveOutputPending,
                      ExclusiveOutputStatus.active =>
                        context.l10n.exclusiveOutputActive,
                      ExclusiveOutputStatus.unavailable => labels.unavailable,
                    },
                ].join('\n\n'),
                value: settings.exclusiveOutput,
                onChanged: (value) => ref
                    .read(settingsProvider.notifier)
                    .setExclusiveOutput(value),
                showDivider: linuxDevice || macSpatialAudio,
              );
            },
          ),
          if (linuxDevice)
            _AlsaDeviceItem(device: settings.exclusiveOutputDevice),
          if (macSpatialAudio)
            const _SpatialAudioItem(
              platform: SpatialAudioPlatform.macos,
              showDivider: false,
            ),
        ],
      ),
    // iOS has no other audio output setting.
    if (spatialAudioPlatform == SpatialAudioPlatform.ios)
      ...settingsSectionSlivers(
        title: context.l10n.sectionAudioOutput,
        children: const [
          _SpatialAudioItem(
            platform: SpatialAudioPlatform.ios,
            showDivider: false,
          ),
        ],
      ),
  ];

  Widget _newEngineRow() => SettingsSwitchItem(
    icon: Icons.play_circle_outline,
    title: context.l10n.newPlaybackEngine,
    titleTrailing: const BetaBadge(),
    subtitle: _phone
        ? context.l10n.newPlaybackEngineHint
        : context.l10n.newPlaybackEngineDescription,
    value: settings.media3Engine,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setMedia3Engine(value),
  );

  Widget _skipSilenceRow() => SettingsSwitchItem(
    icon: Icons.fast_forward_outlined,
    title: context.l10n.skipSilence,
    subtitle: _notes(
      context.l10n.skipSilenceHint,
      context.l10n.skipSilenceDescription,
      [
        if (!settings.media3Engine)
          context.l10n.skipSilenceNeedsEngine
        else if (settings.autoMix)
          context.l10n.skipSilenceAutoMix,
      ],
    ),
    value: settings.skipSilence,
    enabled: settings.media3Engine,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setSkipSilence(value),
  );

  Widget _usbBitPerfectRow() => ValueListenableBuilder<UsbAudioStatus>(
    valueListenable: usbAudioStatus,
    builder: (context, status, _) => SettingsSwitchItem(
      icon: Icons.usb,
      title: context.l10n.usbBitPerfect,
      titleTrailing: const BetaBadge(),
      subtitle: _notes(
        context.l10n.usbBitPerfectHint,
        context.l10n.usbBitPerfectDescription,
        [
          if (settings.usbBitPerfect)
            usbOutputStatusLabel(context.l10n, status),
        ],
      ),
      value: settings.usbBitPerfect,
      onChanged: (value) async {
        if (value &&
            !await _confirmAudioVolume(context.l10n.usbVolumeWarning)) {
          return;
        }
        if (mounted) {
          ref.read(settingsProvider.notifier).setUsbBitPerfect(value);
        }
      },
      showDivider: settings.usbBitPerfect,
    ),
  );

  Widget _usbDirectRow() => SettingsSwitchItem(
    icon: Icons.usb,
    title: context.l10n.usbDirect,
    subtitle: _phone
        ? context.l10n.usbDirectHint
        : context.l10n.usbDirectDescription,
    value: settings.usbDirect,
    onChanged: (value) async {
      if (value && !await _confirmAudioVolume(context.l10n.usbVolumeWarning)) {
        return;
      }
      if (mounted) {
        ref.read(settingsProvider.notifier).setUsbDirect(value);
      }
    },
  );

  Widget _usbDsdRow() => SettingsSwitchItem(
    icon: Icons.graphic_eq,
    title: context.l10n.usbDsdOverPcm,
    subtitle: _phone
        ? context.l10n.usbDsdOverPcmHint
        : context.l10n.usbDsdOverPcmDescription,
    value: settings.usbDsdOverPcm,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setUsbDsdOverPcm(value),
  );

  Widget _usbMaxRateRow() => SettingsItem(
    icon: Icons.speed_outlined,
    title: context.l10n.usbMaxSampleRate,
    subtitle: _notes(
      _usbRateLabel(settings.usbMaxSampleRate),
      _usbRateLabel(settings.usbMaxSampleRate),
      [
        _phone
            ? context.l10n.usbMaxSampleRateHint
            : context.l10n.usbMaxSampleRateDescription,
      ],
    ),
    onTap: () => _showUsbMaxSampleRate(settings.usbMaxSampleRate),
  );

  Widget _usbDitherRow() => DitherTypeChoice(
    title: context.l10n.usbDitherType,
    plainDescription: _phone
        ? context.l10n.usbDitherPlainHint
        : context.l10n.usbDitherPlainDescription,
    highPassDescription: _phone
        ? context.l10n.usbDitherHighPassHint
        : context.l10n.usbDitherHighPassDescription,
    highPass: settings.usbDitherHighPass,
    showDivider: true,
    onChanged: ref.read(settingsProvider.notifier).setUsbDitherHighPass,
  );

  Widget _usbFixedVolumeRow() => SettingsSwitchItem(
    icon: Icons.volume_up_outlined,
    title: context.l10n.usbFixedVolume,
    subtitle: _phone
        ? context.l10n.usbFixedVolumeHint
        : context.l10n.usbFixedVolumeDescription,
    value: settings.usbAllowFixedVolume,
    onChanged: (value) async {
      if (value &&
          !await _confirmAudioVolume(context.l10n.usbFixedVolumeWarning)) {
        return;
      }
      if (mounted) {
        ref.read(settingsProvider.notifier).setUsbAllowFixedVolume(value);
      }
    },
  );

  /// The DAC's own volume as a row like the others, for a phone.
  Widget _usbHardwareVolumeItem() => ValueListenableBuilder<UsbVolumeState?>(
    valueListenable: usbHardwareVolume,
    builder: (context, volume, _) => SettingsItem(
      icon: Icons.speaker_group_outlined,
      title: context.l10n.usbHardwareVolume,
      subtitle: volume == null
          ? context.l10n.usbBitPerfectPending
          : volume.available
          ? [
              '${volume.currentDb} dB',
              if (volume.stepDb case final step?)
                context.l10n.usbVolumeResolution(step.toString()),
            ].join(' · ')
          : context.l10n.usbVolumeUnavailable,
      footer: volume?.available == true
          ? PlayerVolumeControl(foreground: colorScheme.onSurface)
          : null,
      showChevron: false,
    ),
  );

  Widget _usbHardwareVolumeRow() => ValueListenableBuilder<UsbVolumeState?>(
    valueListenable: usbHardwareVolume,
    builder: (context, volume, _) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.usbHardwareVolume,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            volume == null
                ? context.l10n.usbBitPerfectPending
                : volume.available
                ? [
                    '${volume.currentDb} dB',
                    if (volume.stepDb case final step?)
                      context.l10n.usbVolumeResolution(step.toString()),
                  ].join(' · ')
                : context.l10n.usbVolumeUnavailable,
          ),
          if (volume?.available == true)
            PlayerVolumeControl(foreground: colorScheme.onSurface),
        ],
      ),
    ),
  );

  Widget _dapExclusiveRow() => SettingsSwitchItem(
    icon: Icons.headphones_outlined,
    title: context.l10n.dapExclusive,
    titleTrailing: const BetaBadge(),
    subtitle: _phone
        ? context.l10n.dapExclusiveHint
        : context.l10n.dapExclusiveDescription,
    value: settings.dapExclusive,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setDapExclusive(value),
    showDivider: false,
  );

  void _openListeningStats() => Navigator.of(
    context,
  ).push(slidePageRoute<void>(page: const ListeningStatisticsScreen()));

  Widget _listeningStatsRow() => SettingsItem(
    icon: Icons.insights_outlined,
    title: context.l10n.listeningStats,
    subtitle: context.l10n.listeningStatsDescription,
    onTap: _openListeningStats,
    showDivider: false,
  );
}

/// The level, one of [loudVolumeLevels], above which the volume bar asks
/// first; shown under the Confirm loud volume switch.
class _LoudVolumeLevelChoice extends StatelessWidget {
  const _LoudVolumeLevelChoice({required this.level, required this.onChanged});

  final int level;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final title = context.l10n.confirmLoudVolumeLevel;
    if (MornyeSettingsForm.of(context)) {
      return SettingsFormChoiceRow(
        title: title,
        labels: [for (final level in loudVolumeLevels) '$level%'],
        selectedIndex: loudVolumeLevels.indexOf(level),
        onChanged: (index) => onChanged(loudVolumeLevels[index]),
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.tokens.rowPaddingH,
        vertical: context.tokens.rowPaddingVCompact,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 12),
          if (context.isMornye)
            MornyeSegmentedControl(
              labels: [for (final level in loudVolumeLevels) '$level%'],
              selectedIndex: loudVolumeLevels.indexOf(level),
              onChanged: (index) => onChanged(loudVolumeLevels[index]),
              samplesBackdrop: false,
            )
          else
            SettingsSegmentedChoice<int>(
              selected: level,
              onChanged: onChanged,
              semanticLabel: title,
              options: [
                for (final level in loudVolumeLevels)
                  SettingsSegmentOption(value: level, label: '$level%'),
              ],
            ),
        ],
      ),
    );
  }
}

/// When connecting headphones resumes playback: one of [headphoneResumeModes],
/// a three-way choice under its title and the current choice's description.
class _HeadphoneResumeChoice extends StatelessWidget {
  const _HeadphoneResumeChoice({
    required this.mode,
    required this.enabled,
    required this.onChanged,
  });

  final String mode;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final phone = materialRefreshedLayout(context);
    return SettingsSegmentedRow(
      icon: Icons.headphones_outlined,
      title: l10n.playbackOnHeadphonesConnected,
      description: switch (mode) {
        'after_disconnect' when phone =>
          l10n.playbackHeadphonesAfterDisconnectHint,
        'after_disconnect' => l10n.playbackResumeOnReconnectDescription,
        'always' when phone => l10n.playbackHeadphonesAlwaysHint,
        'always' => l10n.playbackOnHeadphonesConnectedDescription,
        _ => l10n.playbackHeadphonesOffDescription,
      },
      labels: {
        'off': l10n.playbackHeadphonesOff,
        'after_disconnect': l10n.playbackHeadphonesAfterDisconnect,
        'always': l10n.playbackHeadphonesAlways,
      },
      selected: mode,
      enabled: enabled,
      onChanged: onChanged,
    );
  }
}

/// Windows: how loud Dolby songs play, like most music or at Dolby's home
/// theater level.
class _WindowsDolbyLoudnessChoice extends StatelessWidget {
  const _WindowsDolbyLoudnessChoice({
    required this.loudness,
    required this.normalized,
    required this.enabled,
    required this.onChanged,
  });

  final String loudness;

  /// Volume normalization is on, which levels Dolby songs too.
  final bool normalized;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final homeTheater = loudness == 'homeTheater';
    var description = homeTheater
        ? l10n.windowsDolbyLoudnessHomeTheaterDescription
        : l10n.windowsDolbyLoudnessMatchDescription;
    if (normalized) {
      final note = homeTheater
          ? l10n.windowsDolbyLoudnessNormalizedHomeTheater
          : l10n.windowsDolbyLoudnessNormalized;
      description = '$description $note';
    }
    return SettingsSegmentedRow(
      icon: Icons.graphic_eq,
      title: l10n.windowsDolbyLoudness,
      description: description,
      labels: {
        'match': l10n.windowsDolbyLoudnessMatch,
        'homeTheater': l10n.windowsDolbyLoudnessHomeTheater,
      },
      selected: homeTheater ? 'homeTheater' : 'match',
      enabled: enabled,
      onChanged: onChanged,
    );
  }
}

/// How far up a full screen cover its fade reaches: short, medium or long.
class _CoverFadeChoice extends StatelessWidget {
  const _CoverFadeChoice({
    required this.fade,
    required this.enabled,
    required this.onChanged,
  });

  final String fade;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsSegmentedRow(
      icon: Icons.blur_linear,
      title: l10n.playerCoverFade,
      description: l10n.playerCoverFadeDescription,
      labels: {
        'short': l10n.playerCoverFadeShort,
        'medium': l10n.playerCoverFadeMedium,
        'long': l10n.playerCoverFadeLong,
      },
      selected: fade,
      enabled: enabled,
      onChanged: onChanged,
    );
  }
}

/// The ALSA device Linux exclusive output opens, chosen from the cards the
/// system lists.
class _AlsaDeviceItem extends ConsumerStatefulWidget {
  const _AlsaDeviceItem({required this.device});

  /// The saved mpv device name; empty for the first card.
  final String device;

  @override
  ConsumerState<_AlsaDeviceItem> createState() => _AlsaDeviceItemState();
}

class _AlsaDeviceItemState extends ConsumerState<_AlsaDeviceItem> {
  final _devices = listAlsaOutputDevices();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<List<AlsaOutputDevice>>(
      future: _devices,
      builder: (context, snapshot) {
        final devices = snapshot.data ?? const <AlsaOutputDevice>[];
        final chosen = devices
            .where((device) => device.id == widget.device)
            .firstOrNull;
        return SettingsItem(
          icon: Icons.speaker_group_outlined,
          title: l10n.exclusiveOutputDevice,
          subtitle: devices.isEmpty && snapshot.hasData
              ? l10n.exclusiveOutputNoDevices
              : chosen?.label ??
                    (widget.device.isEmpty
                        ? l10n.exclusiveOutputDeviceFirst
                        : widget.device),
          onTap: devices.isEmpty
              ? null
              : () => showAppChoiceSheet<String>(
                  context: context,
                  title: l10n.exclusiveOutputDevice,
                  selected: widget.device,
                  choices: [
                    AppChoice(
                      '',
                      Icons.speaker_outlined,
                      l10n.exclusiveOutputDeviceFirst,
                      subtitle: devices.first.label,
                    ),
                    for (final device in devices)
                      AppChoice(
                        device.id,
                        Icons.speaker_outlined,
                        device.label,
                        subtitle: device.id.replaceFirst('alsa/', ''),
                      ),
                  ],
                  onSelected: ref
                      .read(settingsProvider.notifier)
                      .setExclusiveOutputDevice,
                ),
          showDivider: false,
        );
      },
    );
  }
}

/// Spatial audio, with a line for what the system does with songs on the
/// current output. The app renders nothing; the platform spatializes.
class _SpatialAudioItem extends ConsumerStatefulWidget {
  const _SpatialAudioItem({required this.platform, this.showDivider = true});

  final SpatialAudioPlatform platform;
  final bool showDivider;

  @override
  ConsumerState<_SpatialAudioItem> createState() => _SpatialAudioItemState();
}

class _SpatialAudioItemState extends ConsumerState<_SpatialAudioItem>
    with WidgetsBindingObserver {
  StreamSubscription<SpatialAudioState>? _states;
  SpatialAudioState? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listen();
  }

  /// The native side reports the current state on listen, then each change.
  void _listen() {
    unawaited(_states?.cancel());
    _states = spatialAudioStates(widget.platform).listen((state) {
      if (mounted) setState(() => _state = state);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the system settings, where no listener may have fired.
    if (state == AppLifecycleState.resumed) _listen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_states?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    return ValueListenableBuilder<UsbAudioStatus>(
      valueListenable: usbAudioStatus,
      builder: (context, usb, _) {
        final status = spatialAudioStatus(
          enabled: settings.spatialAudio,
          platform: widget.platform,
          state: _state,
          usb: usb,
          exclusiveOutput: settings.exclusiveOutput,
        );
        final phone = materialRefreshedLayout(context);
        return SettingsSwitchItem(
          icon: Icons.spatial_audio_outlined,
          title: context.l10n.spatialAudio,
          subtitle: [
            phone
                ? context.l10n.spatialAudioHint
                : context.l10n.spatialAudioDescription,
            // MediaPlayer reads its attributes as each song loads.
            if (widget.platform == SpatialAudioPlatform.android &&
                !settings.media3Engine)
              context.l10n.spatialAudioNextSong,
            if (status != null) spatialAudioStatusLabel(context.l10n, status),
          ].join(phone ? '\n' : '\n\n'),
          value: settings.spatialAudio,
          onChanged: (value) =>
              ref.read(settingsProvider.notifier).setSpatialAudio(value),
          showDivider: widget.showDivider,
        );
      },
    );
  }
}
