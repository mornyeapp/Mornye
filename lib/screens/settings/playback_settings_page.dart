import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/output_tuning.dart';
import 'package:mornye/models/playback_output.dart';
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
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/providers/usb_output_provider.dart';
import 'package:mornye/services/alsa_output_devices.dart';
import 'package:mornye/services/audio_route_info.dart';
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
import 'package:mornye/services/usb_output.dart';
import 'package:mornye/services/windows_media_playback_deck.dart'
    show windowsDolbySupport;
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart'
    show openPlayerLooks;
import 'package:mornye/screens/settings/song_mixer_settings_page.dart';
import 'package:mornye/screens/settings/windows_dolby_setting_item.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/exclusive_output_labels.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/usb_output_status_label.dart';
import 'package:mornye/widgets/account_logo.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/player_volume_control.dart'
    hide usbVolumeProvider;
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/settings_percent_slider.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';
import 'package:mornye/widgets/discord_presence_settings.dart';
import 'package:mornye/widgets/dither_type_choice.dart';
import 'package:mornye/widgets/lastfm_settings.dart';
import 'package:mornye/widgets/lyrics_accessibility.dart';
import 'package:mornye/widgets/scrobble_settings.dart';
import 'package:mornye/widgets/automix_settings.dart';
import 'package:mornye/widgets/autoplay_randomness_slider.dart';
import 'package:mornye/widgets/music_haptics_settings.dart';
import 'package:mornye/widgets/output_volume_question.dart';
import 'package:mornye/widgets/playback_gain_sheet.dart';
import 'package:mornye/widgets/playback_normalization_settings.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';

part 'playback_output_rows.dart';

/// Shows the Android audio output section on any host, for tests.
@visibleForTesting
bool? debugAndroidAudioSettingsOverride;

/// Whether the device has Android's own audio output rows.
bool get _androidAudio =>
    debugAndroidAudioSettingsOverride ?? Platform.isAndroid;

/// A part of the playback settings that Material shows by itself, the player
/// screen under Appearance and the accounts under App and storage.
enum PlaybackSettingsSection {
  sound,
  upNext,
  controls,
  output,
  playerScreen,
  accounts,
}

/// The part holding the row a Settings search result names by [label].
PlaybackSettingsSection playbackSectionFor(
  AppLocalizations l10n,
  String label,
) {
  const output = PlaybackSettingsSection.output;
  const upNext = PlaybackSettingsSection.upNext;
  const playerScreen = PlaybackSettingsSection.playerScreen;
  const controls = PlaybackSettingsSection.controls;
  const accounts = PlaybackSettingsSection.accounts;
  return <String, PlaybackSettingsSection>{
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
        l10n.queuePlaysFirst: upNext,
        l10n.queueNoDuplicates: upNext,
        l10n.queueLock: upNext,
        l10n.playerLookDesign: playerScreen,
        l10n.playerCoverStyle: playerScreen,
        l10n.playerCoverSize: playerScreen,
        l10n.playerCoverFade: playerScreen,
        l10n.playerCoverWhole: playerScreen,
        l10n.playerMovingBackground: playerScreen,
        l10n.songMixerTitle: playerScreen,
        l10n.landscapeLyricsArtwork: playerScreen,
        l10n.autoHideLyricsControls: playerScreen,
        l10n.compactPlayer: playerScreen,
        l10n.motionArtwork: playerScreen,
        l10n.motionArtworkFullScreen: playerScreen,
        l10n.trackArtworkFolder: playerScreen,
        l10n.playbackAutomation: controls,
        l10n.playbackOnHeadphonesConnected: controls,
        l10n.playbackPauseOnMute: controls,
        l10n.playbackPauseOnSleep: controls,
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
        l10n.usbSoftwareVolume: output,
        l10n.dapExclusive: output,
        l10n.outputUsbDac: output,
        l10n.outputUsbDirect: output,
        l10n.outputHiResPlayer: output,
        l10n.outputExclusive: output,
        exclusiveOutputLabels(l10n).title: output,
        l10n.windowsDolbyEngine: output,
        l10n.listeningStats: controls,
        l10n.sectionPlayer: controls,
        l10n.libraryExternalPlayer: controls,
        l10n.libraryBuiltInPreviewPlayer: controls,
        'Discord': accounts,
        'Last.fm': accounts,
        'Libre.fm': accounts,
        'ListenBrainz': accounts,
      }[label] ??
      PlaybackSettingsSection.sound;
}

/// The output rows a device has: Android's own, spatial audio on iOS, or a
/// computer's output device.
bool get playbackHasOutput =>
    _androidAudio ||
    spatialAudioPlatform == SpatialAudioPlatform.ios ||
    isDesktopPlatform;

class PlaybackSettingsPage extends ConsumerStatefulWidget {
  const PlaybackSettingsPage({super.key, this.section});

  /// The part Material shows; null shows the sound. Mornye and a TV keep
  /// every part on one page.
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
  /// choice does something on this PC. Kept, so the next visit opens with it.
  static bool _dolbyLoudnessSupported = false;

  Future<void> _readDolbyLoudnessSupport() async {
    final support = await windowsDolbySupport();
    if (!mounted || support?.loudness != true) return;
    setState(() => _dolbyLoudnessSupported = true);
  }

  /// The part a Settings search result lives in, which this page then shows
  /// in place of the sound.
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
  bool get accessibleNavigation =>
      LyricsAccessibility.accessibleNavigationOf(context);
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

  /// Whether songs leave unchanged now, so what shapes the sound rests.
  bool _unchanged = false;

  void _tune(OutputTuning tuning) =>
      ref.read(settingsProvider.notifier).setOutputTuning(tuning);

  /// A row's description and its notes: a line each in Material, where the
  /// description is the short one, and paragraphs in Mornye.
  String _notes(String phone, String other, [List<String> notes = const []]) =>
      [_phone ? phone : other, ...notes].join(_phone ? '\n' : '\n\n');

  @override
  Widget build(BuildContext context) {
    _settings = ref.watch(settingsProvider);
    _unchanged = ref.watch(songsUnchangedProvider);
    if (materialRefreshedLayout(context)) return _buildPart(context);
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
          _gainRow(),
          _normalizationRow(),
          if (settings.playbackNormalization) ...[
            _normalizationModeRow(),
            _normalizationAutomaticRow(),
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
      _autoMixSection(),
      SliverToBoxAdapter(
        child: SettingsSectionHeader(title: context.l10n.autoplayFromLibrary),
      ),
      SliverToBoxAdapter(child: _autoplayGroup()),
      ...settingsSectionSlivers(
        title: context.l10n.sectionPlaybackQueue,
        children: [_playsFirstRow(), _noDuplicatesRow(), _lockQueueRow()],
      ),
      ...settingsSectionSlivers(
        title: context.l10n.settingsSpokenSection,
        children: [_skipBackRow(), _skipForwardRow(), _resumeRewindRow()],
      ),
      ...settingsSectionSlivers(
        title: context.l10n.playbackAutomation,
        children: [
          // Mute and headphone routes come from mobile system audio.
          if (isDesktopPlatform)
            _pauseOnSleepRow()
          else ...[
            _pauseOnMuteRow(),
            _headphoneResumeRow(),
          ],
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
            SettingsCustomRow(child: _coverSizeRow()),
            SettingsCustomRow(child: _coverFadeRow()),
            _coverWholeRow(),
          ],
          _movingBackgroundRow(),
          if (ref.watch(songPartsSupportedProvider)) _songMixerRow(),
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
                const _UsbSoftwareVolumeRow(),
                _usbDsdRow(),
                _usbMaxRateRow(),
                _usbDitherRow(),
                _usbFixedVolumeRow(),
                _usbVolumeRow(),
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

  /// Material's page: one part of the settings.
  Widget _buildPart(BuildContext context) {
    final section =
        widget.section ?? _searchSection ?? PlaybackSettingsSection.sound;
    return SettingsPageFrame(
      title: _sectionTitle(section),
      slivers: settings.usesBuiltInPlayer
          ? _sectionSlivers(section)
          // Everything else shapes the built-in player.
          : [..._playerChoiceSlivers(), _externalPlayerNote()],
    );
  }

  String _sectionTitle(PlaybackSettingsSection section) {
    final l10n = context.l10n;
    return switch (section) {
      PlaybackSettingsSection.sound => l10n.playbackSound,
      PlaybackSettingsSection.upNext => l10n.nowPlayingUpNext,
      PlaybackSettingsSection.controls => l10n.playbackControlsComputer,
      PlaybackSettingsSection.output => l10n.sectionAudioOutput,
      PlaybackSettingsSection.playerScreen => l10n.playbackPlayerScreen,
      PlaybackSettingsSection.accounts => l10n.playbackAccounts,
    };
  }

  List<Widget> _sectionSlivers(PlaybackSettingsSection section) =>
      switch (section) {
        PlaybackSettingsSection.sound => _soundSlivers(),
        PlaybackSettingsSection.upNext => [
          ..._songChangeSlivers(),
          ..._upNextSlivers(),
        ],
        PlaybackSettingsSection.controls => [
          ..._controlSlivers(),
          ..._playerChoiceSlivers(),
        ],
        PlaybackSettingsSection.output => _outputSlivers(),
        PlaybackSettingsSection.playerScreen => _playerScreenSlivers(),
        PlaybackSettingsSection.accounts => _accountRunSlivers(),
      };

  List<Widget> _playerChoiceSlivers() => settingsSectionSlivers(
    title: context.l10n.sectionPlayer,
    connected: true,
    children: [_externalPlayerRow(), _builtInPlayerRow()],
  );

  /// The accounts as one connected group; a search for a service lands on
  /// its card.
  List<Widget> _accountRunSlivers() {
    final runtime = ref.read(musicPlayerRuntimeProvider);
    final accounts = <(String, Widget Function(AccountRun run))>[
      if (Platform.isAndroid || Platform.isIOS || isDesktopPlatform)
        ('Discord', (run) => DiscordPresenceSettings(run: run, brief: true)),
      ('Last.fm', (run) => LastfmSettings(service: runtime.lastfm, run: run)),
      (
        'Libre.fm',
        (run) => LastfmSettings(
          service: runtime.librefm,
          serviceName: 'Libre.fm',
          logo: AccountLogo.librefm,
          run: run,
        ),
      ),
      (
        'ListenBrainz',
        (run) => ListenBrainzSettings(service: runtime.listenBrainz, run: run),
      ),
    ];
    return [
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

  Widget _heading(String title) =>
      SliverToBoxAdapter(child: SettingsSectionHeader(title: title));

  /// The equalizer and the speed, then leveling and the volume bar.
  List<Widget> _soundSlivers() => [
    SliverToBoxAdapter(
      child: SettingsGroup(
        connected: true,
        children: [_equalizerRow(), _tempoRow()],
      ),
    ),
    _heading(context.l10n.playbackLoudness),
    SliverToBoxAdapter(
      child: SettingsRevealGroup(
        children: [
          _gainRow(),
          _normalizationRow(),
          SettingsReveal(
            visible: settings.playbackNormalization,
            child: _normalizationModeRow(),
          ),
          SettingsReveal(
            visible: settings.playbackNormalization,
            child: _normalizationAutomaticRow(),
          ),
          SettingsReveal(
            visible: settings.playbackNormalization,
            child: _normalizationBoostRow(),
          ),
        ],
      ),
    ),
    _heading(context.l10n.playbackVolumeBar),
    SliverToBoxAdapter(
      child: SettingsRevealGroup(
        children: [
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

  List<Widget> _songChangeSlivers() => [
    _heading(context.l10n.playbackSongChanges),
    SliverToBoxAdapter(
      child: SettingsRevealGroup(children: [_gaplessRow(), _autoMixRow()]),
    ),
    _autoMixSection(),
  ];

  Widget _autoMixSection() => SliverToBoxAdapter(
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
  );

  // The last values, shown while their rows fold away.
  String? _lastSuggestions;
  SongAnalysisProgress? _lastAnalysis;

  List<Widget> _upNextSlivers() => [
    _heading(context.l10n.queueAutoplay),
    SliverToBoxAdapter(
      child: ListenableBuilder(
        listenable: _analysisListenable,
        builder: (context, _) {
          final suggestions = _suggestions();
          _lastSuggestions = suggestions ?? _lastSuggestions;
          return SettingsRevealGroup(
            children: [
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
    ...settingsSectionSlivers(
      title: context.l10n.sectionPlaybackQueue,
      connected: true,
      children: [_playsFirstRow(), _noDuplicatesRow(), _lockQueueRow()],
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
      ...settingsSectionSlivers(
        title: context.l10n.playerLookPlayers,
        connected: true,
        children: [_playerDesignRow()],
      ),
      // A computer's Now Playing keeps one cover and lyrics layout, and a
      // player people put together has a cover of its own.
      if (!isDesktopPlatform &&
          ref.watch(playerLooksProvider).look.isClassic) ...[
        _heading(context.l10n.playerCoverStyle),
        SliverToBoxAdapter(
          child: SettingsRevealGroup(
            children: [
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
      ],
      if (!isDesktopPlatform || ref.watch(songPartsSupportedProvider))
        ...settingsSectionSlivers(
          title: context.l10n.sectionLyrics,
          connected: true,
          children: [
            if (ref.watch(songPartsSupportedProvider)) _songMixerRow(),
            if (!isDesktopPlatform) ...[
              _landscapeLyricsRow(),
              _autoHideLyricsRow(),
              _compactPlayerRow(),
            ],
          ],
        ),
      _heading(context.l10n.motionArtwork),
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
    ...settingsSectionSlivers(
      title: context.l10n.playbackAutomation,
      connected: true,
      children: [
        // Mute and headphone routes come from mobile system audio.
        if (isDesktopPlatform)
          _pauseOnSleepRow()
        else ...[
          _headphoneResumeRow(),
          _pauseOnMuteRow(),
        ],
        _shuffleWhenEmptyRow(),
        if (recentsOption) _stopWhenClearedRow(),
      ],
    ),
    ...settingsSectionSlivers(
      title: context.l10n.settingsSpokenSection,
      connected: true,
      children: [_skipBackRow(), _skipForwardRow(), _resumeRewindRow()],
    ),
    if (!isDesktopPlatform) ...[
      _heading(context.l10n.playbackVibration),
      SliverToBoxAdapter(
        child: SettingsRevealGroup(
          children: [
            _hapticsRow(),
            SettingsReveal(
              visible: settings.musicHaptics,
              child: _hapticsDetailRow(),
            ),
          ],
        ),
      ),
    ],
    ...settingsSectionSlivers(
      title: context.l10n.listeningStats,
      connected: true,
      children: [_listeningStatsRow()],
    ),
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

  Widget _gainRow() => SettingsItem(
    icon: Icons.trending_up,
    title: context.l10n.playbackGainTitle,
    subtitle: settings.playbackGain == 0
        ? context.l10n.playbackGainDescription
        : playbackGainLabel(context.l10n, settings.playbackGain),
    onTap: () => showPlaybackGainSheet(context),
  );

  Widget _normalizationRow() => SettingsSwitchItem(
    icon: Icons.graphic_eq,
    title: context.l10n.libraryPlaybackNormalization,
    subtitle: _notes(
      context.l10n.playbackNormalizationHint,
      context.l10n.libraryPlaybackNormalizationSubtitle,
      [if (_unchanged) context.l10n.playbackOffWhileBitPerfect],
    ),
    value: settings.playbackNormalization,
    enabled: !_unchanged,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPlaybackNormalization(value),
  );

  Widget _normalizationModeRow() =>
      PlaybackNormalizationSettings(enabled: !_unchanged);

  Widget _normalizationAutomaticRow() => SettingsSwitchItem(
    icon: Icons.hdr_auto_outlined,
    title: context.l10n.playbackNormalizationAutomatic,
    subtitle: _notes(
      context.l10n.playbackNormalizationAutomaticHint,
      context.l10n.playbackNormalizationAutomaticDescription,
      [if (_unchanged) context.l10n.playbackOffWhileBitPerfect],
    ),
    value: settings.playbackNormalizationAutomatic,
    enabled: !_unchanged,
    onChanged: (value) => ref
        .read(settingsProvider.notifier)
        .setPlaybackNormalizationAutomatic(value),
  );

  Widget _normalizationBoostRow() => SettingsSwitchItem(
    icon: Icons.trending_up,
    title: context.l10n.playbackNormalizationBoost,
    subtitle: _notes(
      context.l10n.playbackNormalizationBoostHint,
      context.l10n.playbackNormalizationBoostSubtitle,
      [
        if (_unchanged)
          context.l10n.playbackOffWhileBitPerfect
        else if (settings.playbackNormalizationAutomatic)
          context.l10n.playbackNormalizationBoostAutomatic,
      ],
    ),
    value: settings.playbackNormalizationBoost,
    enabled: !_unchanged && !settings.playbackNormalizationAutomatic,
    onChanged: (value) => ref
        .read(settingsProvider.notifier)
        .setPlaybackNormalizationBoost(value),
  );

  // One future for the page: a new one in every build greyed the row out for
  // a frame each time a setting changed.
  late final Future<void> _volumeRestored = FinePlayerVolume.instance.restore();

  Widget _preciseVolumeRow() => FutureBuilder<void>(
    future: _volumeRestored,
    builder: (context, snapshot) => ValueListenableBuilder<int?>(
      valueListenable: FinePlayerVolume.instance,
      builder: (context, percent, _) => _preciseVolumeSwitch(snapshot, percent),
    ),
  );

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

  Widget _gaplessRow() => SettingsSwitchItem(
    icon: Icons.linear_scale,
    title: context.l10n.gaplessPlayback,
    subtitle: _notes(
      context.l10n.gaplessPlaybackHint,
      context.l10n.gaplessPlaybackDescription,
      [
        if (_unchanged)
          context.l10n.playbackOffWhileBitPerfect
        else if (autoMixActive && settings.autoMixAlbumsStraight)
          context.l10n.gaplessPlaybackAutoMixAlbums
        else if (autoMixActive)
          context.l10n.skipSilenceAutoMix,
      ],
    ),
    value: settings.gaplessPlayback && gaplessApplies,
    enabled: settings.playerMode == 'internal' && gaplessApplies && !_unchanged,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setGaplessPlayback(value),
  );

  Widget _autoMixRow() => SettingsSwitchItem(
    icon: Icons.compare_arrows,
    title: 'AutoMix',
    subtitle:
        _notes(context.l10n.autoMixHint, context.l10n.autoMixDescription, [
          if (_unchanged)
            context.l10n.playbackOffWhileBitPerfect
          else if (isDesktopPlatform && settings.exclusiveOutput)
            context.l10n.playbackOffWhileExclusiveOutput,
        ]),
    value: autoMixActive,
    enabled: !_unchanged && !(isDesktopPlatform && settings.exclusiveOutput),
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
      return SettingsMovingGroup(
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

  Widget _playsFirstRow() => SettingsSwitchItem(
    icon: Icons.queue_music,
    title: context.l10n.queuePlaysFirst,
    subtitle: _phone
        ? context.l10n.queuePlaysFirstHint
        : context.l10n.queuePlaysFirstDescription,
    value: settings.queuePlaysFirst,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setQueuePlaysFirst(value),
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
      [if (_unchanged) context.l10n.playbackOffWhileBitPerfect],
    ),
    value: settings.pauseOnMute,
    enabled: settings.playerMode == 'internal' && !_unchanged,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPauseOnMute(value),
  );

  Widget _pauseOnSleepRow() => SettingsSwitchItem(
    icon: Icons.bedtime_outlined,
    title: context.l10n.playbackPauseOnSleep,
    subtitle: context.l10n.playbackPauseOnSleepDescription,
    value: settings.pauseOnSleep,
    enabled: settings.playerMode == 'internal',
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setPauseOnSleep(value),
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

  Widget _stopWhenClearedRow() => SettingsSwitchItem(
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

  Widget _songMixerRow() => SettingsItem(
    key: const ValueKey('song-mixer-page'),
    icon: Icons.mic,
    title: context.l10n.songMixerTitle,
    subtitle: context.l10n.songMixerSettingHint,
    onTap: () => pushPage<void>(context, (_) => const SongMixerSettingsPage()),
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
        logo: AccountLogo.librefm,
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
  Widget _dolbyLoudnessChoice() => _WindowsDolbyLoudnessChoice(
    loudness: settings.windowsDolbyLoudness,
    normalized: settings.playbackNormalization,
    enabled: true,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setWindowsDolbyLoudness(value),
  );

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
            _dolbyLoudnessChoice(),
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
      subtitle: [
        context.l10n.usbBitPerfectDescription,
        if (settings.usbBitPerfect) usbOutputStatusLabel(context.l10n, status),
      ].join('\n\n'),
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
    subtitle: context.l10n.usbDirectDescription,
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

  String _usbVolumeTitle(UsbVolumeState? volume) => volume?.software == true
      ? context.l10n.nowPlayingVolume
      : context.l10n.usbHardwareVolume;

  String _usbVolumeDescription(UsbVolumeState? volume) {
    if (volume == null) return context.l10n.usbBitPerfectPending;
    if (!volume.available) {
      return volume.blocked == false
          ? context.l10n.audioInfoFixedVolume
          : context.l10n.usbVolumeUnavailable;
    }
    return [
      volume.software
          ? volume.dbLabel(volume.currentDb)
          : '${volume.currentDb} dB',
      if (volume.stepDb case final step?)
        context.l10n.usbVolumeResolution(step.toString()),
    ].join(' · ');
  }

  Widget _usbVolumeRow({bool material = false}) => Consumer(
    builder: (context, ref, _) {
      final live = ref.watch(usbVolumeProvider);
      final profile = ref.watch(usbVolumeProfileProvider);
      final volume =
          live ?? (profile.isLoading ? null : profile.value?.savedLevel);
      final slider = volume == null || !volume.available
          ? null
          : PlayerVolumeControl(
              foreground: colorScheme.onSurface,
              dac: (
                level: volume,
                write: (fraction) async {
                  if (live == null) {
                    await ref
                        .read(usbVolumeProfileProvider.notifier)
                        .setSavedLevel(volume.deviceId!, fraction);
                  } else if (usbHardwareVolume.value?.token == live.token &&
                      usbHardwareVolume.value?.software == live.software) {
                    await setUsbHardwareVolume(fraction);
                  }
                },
              ),
            );
      if (material) {
        return SettingsItem(
          icon: Icons.speaker_group_outlined,
          title: _usbVolumeTitle(volume),
          subtitle: _usbVolumeDescription(volume),
          footer: slider,
          showChevron: false,
        );
      }
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _usbVolumeTitle(volume),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(_usbVolumeDescription(volume)),
            ?slider,
          ],
        ),
      );
    },
  );

  Widget _dapExclusiveRow() => SettingsSwitchItem(
    icon: Icons.headphones_outlined,
    title: context.l10n.dapExclusive,
    titleTrailing: const BetaBadge(),
    subtitle: context.l10n.dapExclusiveDescription,
    value: settings.dapExclusive,
    onChanged: (value) =>
        ref.read(settingsProvider.notifier).setDapExclusive(value),
    showDivider: false,
  );

  void _openListeningStats() => Navigator.of(
    context,
  ).push(slidePageRoute<void>(page: const ListeningStatisticsScreen()));

  Widget _playerDesignRow() {
    final name = context.l10n.lookName(ref.watch(playerLooksProvider).look);
    return SettingsItem(
      icon: Icons.palette_outlined,
      title: context.l10n.playerLookDesign,
      subtitle: isAndroidTv ? name : context.l10n.playerLookHoldHint(name),
      onTap: () => openPlayerLooks(context),
      showDivider: false,
    );
  }

  Widget _listeningStatsRow() => SettingsItem(
    icon: Icons.insights_outlined,
    title: context.l10n.listeningStats,
    subtitle: context.l10n.listeningStatsDescription,
    onTap: _openListeningStats,
    showDivider: false,
  );
}

/// Direct USB can be configured before the first song, even for a DAC
/// whose hardware volume appears to work but has no audible effect.
class _UsbSoftwareVolumeRow extends ConsumerStatefulWidget {
  const _UsbSoftwareVolumeRow();

  @override
  ConsumerState<_UsbSoftwareVolumeRow> createState() =>
      _UsbSoftwareVolumeRowState();
}

class _UsbSoftwareVolumeRowState extends ConsumerState<_UsbSoftwareVolumeRow> {
  bool _busy = false;

  Future<void> _change(UsbVolumeProfile profile, bool? enabled) async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() => _busy = true);
    String? message;
    try {
      if (enabled == null) {
        final granted = await UsbVolumeProfile.read(
          requestFor: profile.deviceId,
        );
        if (granted?.access != true) message = l10n.usbSoftwareVolumeAccess;
      } else {
        if (!enabled &&
            !await showAppConfirmDialog(
              context,
              title: l10n.usbVolumeWarningTitle,
              message: l10n.usbSoftwareVolumeOff,
              confirmLabel: l10n.usbVolumeAccept,
              cancelIsDefault: true,
              filled: false,
            )) {
          return;
        }
        if (!mounted) return;
        final reason = await profile.select(enabled);
        message = switch (reason) {
          null => null,
          'pause_required' => l10n.usbSoftwareVolumeOff,
          'software_volume_dsd' => l10n.usbSoftwareVolumeDsd,
          _ => l10n.usbSoftwareVolumeFailed,
        };
      }
    } on Exception {
      message = l10n.usbSoftwareVolumeFailed;
    } finally {
      if (mounted) {
        ref.invalidate(usbVolumeProfileProvider);
        setState(() => _busy = false);
      }
    }
    if (mounted && message != null) {
      showAppSnackBar(context, content: Text(message));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final result = ref.watch(usbVolumeProfileProvider);
    final profile = result.value;
    if (profile != null && !profile.access) {
      return SettingsItem(
        icon: Icons.volume_down_outlined,
        title: l10n.usbSoftwareVolume,
        subtitle: l10n.usbSoftwareVolumeAccess,
        onTap: _busy ? null : () => _change(profile, null),
      );
    }
    return SettingsSwitchItem(
      icon: Icons.volume_down_outlined,
      title: l10n.usbSoftwareVolume,
      subtitle: result.hasError
          ? l10n.usbSoftwareVolumeFailed
          : profile == null && !result.isLoading
          ? l10n.usbBitPerfectNoDevice
          : l10n.usbSoftwareVolumeHint,
      value: profile?.software ?? false,
      onChanged: _busy || profile == null || result.isLoading
          ? null
          : (enabled) => _change(profile, enabled),
    );
  }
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
    return SettingsCustomRow(
      child: Padding(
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
  /// The devices of the last visit, until this one has read them again.
  static List<AlsaOutputDevice>? _last;
  final _devices = listAlsaOutputDevices().then((devices) => _last = devices);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<List<AlsaOutputDevice>>(
      future: _devices,
      initialData: _last,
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

  /// The state of the last visit, so its line stands from the first frame.
  static final _last = <SpatialAudioPlatform, SpatialAudioState>{};
  late SpatialAudioState? _state = _last[widget.platform];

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
      _last[widget.platform] = state;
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
