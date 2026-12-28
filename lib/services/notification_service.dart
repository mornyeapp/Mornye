import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/outside_look.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/services/notification_link.dart';
import 'package:mornye/services/outside/notice.dart';
import 'package:mornye/services/outside/notice_details.dart';
import 'package:mornye/services/outside/notice_pictures.dart';
import 'package:mornye/services/outside/outside_bridge.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/player_widget_service.dart';
import 'package:mornye/services/verification_notification.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/user_facing_error.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal()
    : _notifications = FlutterLocalNotificationsPlugin();

  @visibleForTesting
  NotificationService.forTesting(FlutterLocalNotificationsPlugin notifications)
    : _notifications = notifications;

  final FlutterLocalNotificationsPlugin _notifications;
  bool _isInitialized = false;
  Future<void>? _initialization;
  final verificationNotifications = VerificationNotificationRouter();
  NotificationLink? _pendingLink;
  void Function(NotificationLink link)? _onOpen;
  bool _notificationPermissionRequested = false;
  AppLocalizations? _l10n;

  /// Call this from the widget tree (e.g. didChangeDependencies) whenever the
  /// app locale changes so that notification strings stay in sync.
  void updateStrings(AppLocalizations l10n) {
    if (_l10n == l10n) return;
    _l10n = l10n;
    // Apple's systems learn the words on the buttons ahead of the notices.
    if (_isInitialized && _apple) unawaited(_register());
  }

  /// How notices and Live Activities look, from Settings.
  OutsideLook get look => _look;
  OutsideLook _look = const OutsideLook();
  WidgetDress? _dress;
  void updateLook(OutsideLook look, {WidgetDress dress = materialWidgets}) {
    if (_dress == dress && _look == look) return;
    _dress = dress;
    _look = look;
    PlayerWidgetService.instance.dress(look.cut, dress);
    unawaited(OutsideBridge.setLook(look, dress));
  }

  static bool get _apple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  String _buttonTitle(NoticeButton button) => switch (button) {
    NoticeButton.play => _l10n?.tooltipPlay ?? 'Play',
    NoticeButton.open => _l10n?.desktopMenuOpen ?? 'Open',
    NoticeButton.retry => _l10n?.podcastTryAgain ?? 'Try again',
    NoticeButton.download => _l10n?.dialogDownload ?? 'Download',
    NoticeButton.install => _l10n?.updateInstall ?? 'Install',
    NoticeButton.skip => _l10n?.noticeVersionSkip ?? 'Skip this one',
    NoticeButton.later => _l10n?.updateLater ?? 'Later',
  };

  Map<NoticeButton, String> _buttons(List<NoticeButton> buttons) => {
    for (final button in buttons) button: _buttonTitle(button),
  };

  /// Shows [notice] in the look all of the app's notices share.
  Future<void> post(Notice notice) async {
    if (!_isInitialized) await initialize();
    if (await OutsideBridge.show(notice)) return;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final (:badge, :poster) = android
        ? (badge: null, poster: null)
        : await NoticePictures.draw(notice, _look);
    await _showSafely(
      id: notice.id,
      title: notice.title,
      body: notice.text,
      payload: notice.link.isEmpty ? null : notice.link,
      details: android
          ? _details(channel: notice.channel, playSound: notice.sound)
          : noticeDetails(notice, badge: badge, poster: poster),
    );
  }

  String get embeddingMetadataLabel =>
      _l10n?.notifEmbeddingMetadata ?? 'Embedding metadata...';

  String get libraryScanInterruptedMessage =>
      _l10n?.notifLibraryScanInterruptedBody ??
      'The previous library scan was interrupted. Scan the folder again to continue. Your indexed songs are still available.';

  static const String libraryScanWorkKind = 'library_scan';
  static const String updateDownloadWorkKind = 'app_update';
  int _linkTransferSequence = 0;
  int _networkEditSequence = 0;

  // Kinds whose progress is displayed by the system task itself.
  final Set<String> _serviceNotificationKinds = {};

  // Whether a Live Activity shows the running downloads on iOS.
  bool _iosShowsDownloads = false;
  String? _iosDownloadCover;

  /// What the app's own Live Activity calls its buttons and states.
  @visibleForTesting
  Map<String, String> get activityLabels => {
    'pause': _l10n?.actionPause ?? 'Pause',
    'resume': _l10n?.actionResume ?? 'Resume',
    'cancel': _l10n?.dialogCancel ?? 'Cancel',
    'paused': _l10n?.homeDownloadsPaused ?? 'Downloads paused',
    'waiting': _l10n?.liveActivityWaiting ?? 'Open Mornye to go on',
    // The system puts the numbers in as it counts.
    'of': _l10n?.liveActivityOf(r'%1$@', r'%2$@') ?? r'%1$@ of %2$@',
  };

  /// What the app's own Live Activity shows of a run of downloads, in place
  /// of the one text the system's has room for.
  @visibleForTesting
  static Map<String, Object?> downloadActivity({
    required String headline,
    required ({int done, int total, int percent}) run,
    String detail = '',
    String status = '',
    List<RunSong>? songs,
  }) => {
    'headline': headline,
    'detail': detail,
    'short': run.total > 1 ? '${run.done}/${run.total}' : '${run.percent}%',
    'status': status,
    'done': run.done,
    'total': run.total,
    // Left out while they stay as they were.
    if (songs != null) 'songs': [for (final song in songs) song.toNative()],
  };

  /// As many songs of a run as a Live Activity has room for.
  static const iosRunSongs = 12;

  Map<String, Object?> get _activityStart => {
    'labels': activityLabels,
    'shape': _look.cut.name,
    'coverColors': _look.coverColors,
    'count': _look.count.name,
  };

  /// "2.4 MB/s • 0:42 left", as far as it is known.
  @visibleForTesting
  String downloadPaceLabel(double speedMBps, Duration? left) => [
    if (speedMBps > 0) '${speedMBps.toStringAsFixed(1)} MB/s',
    if (left != null)
      _l10n?.spokenTimeLeft(formatClock(left.inSeconds)) ??
          '${formatClock(left.inSeconds)} left',
  ].join(' • ');

  /// iOS only: keeps a run of [count] downloads going in the background.
  Future<void> beginIosDownloadWork({
    required int count,
    required String trackName,
    List<RunSong>? songs,
  }) async {
    _iosDownloadCover = null;
    _iosShowsDownloads = await PlatformBridge.beginBackgroundDownloadTask(
      title: count > 1
          ? downloadingCountLabel(count)
          : _downloadingTrackLabel(trackName),
      activity: {
        ...downloadActivity(
          headline: count > 1 ? downloadingCountLabel(count) : trackName,
          run: (done: 0, total: count, percent: 0),
          songs: songs,
        ),
        ..._activityStart,
      },
    );
  }

  /// [pausedSongs] wait for a Resume outside the app, or for the app itself.
  Future<void> endIosDownloadWork({bool success = true, int pausedSongs = 0}) {
    _iosShowsDownloads = false;
    _iosDownloadCover = null;
    return PlatformBridge.endBackgroundDownloadTask(
      success: success,
      pausedSongs: pausedSongs,
    );
  }

  /// Gives the Live Activity the cover at [url], where it can show one.
  Future<void> _showIosDownloadCover(String url) async {
    if (!_iosShowsDownloads || url == _iosDownloadCover) return;
    _iosDownloadCover = url;
    try {
      if (!await PlatformBridge.setBackgroundDownloadCover() || url.isEmpty) {
        return;
      }
      final artwork = await PlayerWidgetService.readArtwork(Uri.tryParse(url));
      if (artwork == null || url != _iosDownloadCover) return;
      await PlatformBridge.setBackgroundDownloadCover(artwork.png);
    } catch (e) {
      debugPrint('Download activity cover unavailable: $e');
    }
  }

  Future<bool> _showInIosDownloadWork({
    required String title,
    required String text,
    required int progress,
    required Map<String, Object?> activity,
  }) async {
    if (!_iosShowsDownloads) return false;
    try {
      return _iosShowsDownloads =
          await PlatformBridge.updateBackgroundDownloadTask(
            title: title,
            text: text,
            progress: progress,
            activity: activity,
          );
    } catch (e) {
      debugPrint('Download activity could not update: $e');
      return false;
    }
  }

  /// Keeps user-started work running when the screen turns off (Android
  /// foreground service, iOS background task). Pair with [endBackgroundWork].
  Future<void> beginBackgroundWork(
    String kind, {
    required String title,
    VoidCallback? onCancel,
  }) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final started = await PlatformBridge.startBackgroundWork(
        kind,
        title: title,
        onCancel: onCancel,
        activity: Platform.isIOS ? _activityStart : const {},
      );
      if (started && (Platform.isAndroid || onCancel != null)) {
        _serviceNotificationKinds.add(kind);
      }
    } catch (e) {
      debugPrint('Background work $kind could not start: $e');
    }
  }

  Future<void> endBackgroundWork(String kind, {bool success = true}) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    _serviceNotificationKinds.remove(kind);
    try {
      await PlatformBridge.stopBackgroundWork(kind, success: success);
    } catch (e) {
      debugPrint('Background work $kind could not stop: $e');
    }
  }

  Future<void> beginLibraryScanWork() => beginBackgroundWork(
    libraryScanWorkKind,
    title: _l10n?.notifScanningLibrary ?? 'Scanning local library',
  );

  /// Each upload owns its lease, so finishing one cannot stop another.
  Future<Future<void> Function()> acquireLinkTransferWork(
    String desktopName,
  ) async {
    final kind = 'link_transfer_${_linkTransferSequence++}';
    await beginBackgroundWork(
      kind,
      title:
          _l10n?.linkHandoffSending(desktopName) ??
          'Sending this song to $desktopName...',
    );
    var released = false;
    return () async {
      if (released) return;
      released = true;
      await endBackgroundWork(kind);
    };
  }

  /// Keeps one save to network storage running with the screen off. Each
  /// save owns its lease, so finishing one cannot stop another.
  Future<Future<void> Function()> acquireNetworkEditWork() async {
    final kind = 'network_edit_${_networkEditSequence++}';
    await beginBackgroundWork(
      kind,
      title: _l10n?.networkEditSaving ?? 'Saving to network storage',
    );
    var released = false;
    return () async {
      if (released) return;
      released = true;
      await endBackgroundWork(kind);
    };
  }

  Future<void> beginUpdateDownloadWork({required String version}) =>
      beginBackgroundWork(
        updateDownloadWorkKind,
        title:
            _l10n?.notifDownloadingUpdate(version) ??
            'Downloading ${AppInfo.appName} v$version',
      );

  /// Moves the progress of work already running in the background.
  Future<void> showWorkProgress(
    String kind, {
    required String title,
    required String body,
    required int progress,
    WorkStep? step,
  }) => _showInBackgroundWork(
    kind,
    title: title,
    body: body,
    progress: progress,
    step: step,
  );

  Future<bool> _showInBackgroundWork(
    String kind, {
    required String title,
    required String body,
    required int progress,
    String? detail,
    WorkStep? step,
  }) async {
    if (!_serviceNotificationKinds.contains(kind)) return false;
    try {
      return await PlatformBridge.updateBackgroundWork(
        kind,
        title: title,
        text: body,
        detail: detail,
        progress: progress,
        step: step,
      );
    } catch (e) {
      debugPrint('Background work $kind notification failed: $e');
      return false;
    }
  }

  static const int downloadProgressId = 1;
  static const int updateDownloadId = 2;
  static const int libraryScanId = 3;
  static const int verificationRequiredId = 4;
  static const String batchChannelId = 'library_actions';
  static const String channelId = 'download_progress';
  static const String channelName = 'Download Progress';
  static const String channelDescription = 'Shows download progress for tracks';
  static const String alertChannelId = 'download_alerts_v1';
  static const String alertChannelName = 'Download Alerts';
  static const String alertChannelDescription =
      'Important download status and actions that need attention';
  static const String libraryChannelId = 'library_scan';
  static const String libraryChannelName = 'Library Scan';
  static const String libraryChannelDescription =
      'Shows local library scan progress';
  static const int newEpisodesId = 5;
  static const String newEpisodesChannelId = 'new_episodes';
  static const String newEpisodesChannelName = 'New Episodes';
  static const String newEpisodesChannelDescription =
      'Tells when a followed show has a new episode';

  /// Windows toast identity. Keep both values stable: Windows ties the
  /// notification settings and activation callback to them.
  static const String windowsAppUserModelId = 'com.zarz.mornye';
  static const String windowsNotificationGuid =
      '1a458cb1-f396-4430-8ee3-23d66b56e12f';

  /// Desktop windows already show live progress, and desktop notification
  /// servers pop a new banner for each update, so only results are posted.
  bool get _showsProgressNotifications => !isDesktopPlatform;
  bool? _macOSPermissionGranted;

  static final _downloadsLink = const NotificationLink(
    NotificationPage.downloads,
  ).encode();

  /// Opens the page of a tapped notification; one tapped before this is set
  /// waits for it.
  set onOpen(void Function(NotificationLink link)? open) {
    _onOpen = open;
    final link = _pendingLink;
    if (open == null || link == null) return;
    _pendingLink = null;
    open(link);
  }

  /// Takes a tapped notice's [payload], and the [button] when it was one.
  void receiveTap(String? payload, [String? button]) {
    verificationNotifications.receive(payload);
    var link = NotificationLink.parse(payload);
    if (link == null) return;
    // Windows puts the button into the payload and repeats that here.
    if (NoticeButton.values.any((known) => known.name == button)) {
      link = link.pressed(button!);
    }
    if (link.button == NoticeButton.later.name) return;
    final open = _onOpen;
    open == null ? _pendingLink = link : open(link);
  }

  Future<void> initialize() {
    if (_isInitialized) return Future.value();
    return _initialization ??= _initialize().whenComplete(() {
      _initialization = null;
    });
  }

  Future<void> _register() async {
    // Use the notification mark without the adaptive launcher's padding.
    const androidSettings = AndroidInitializationSettings(
      '@drawable/ic_notification_mornye',
    );
    final appleSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: noticeCategories(_buttonTitle),
    );
    const linuxSettings = LinuxInitializationSettings(
      defaultActionName: 'Open',
    );
    const windowsSettings = WindowsInitializationSettings(
      appName: AppInfo.appName,
      appUserModelId: windowsAppUserModelId,
      guid: windowsNotificationGuid,
    );

    final initSettings = InitializationSettings(
      android: androidSettings,
      iOS: appleSettings,
      macOS: appleSettings,
      linux: linuxSettings,
      windows: windowsSettings,
    );

    await _notifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (response) =>
          receiveTap(response.payload, response.actionId),
    );
  }

  Future<void> _initialize() async {
    await _register();
    // Linux delivers launch responses through initialize's callback and does
    // not implement the separate launch-details query.
    if (defaultTargetPlatform != TargetPlatform.linux) {
      final launch = await _notifications.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final response = launch?.notificationResponse;
        receiveTap(response?.payload, response?.actionId);
      }
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final androidImpl = _notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          channelId,
          channelName,
          description: channelDescription,
          importance: Importance.low,
          showBadge: false,
          playSound: false,
          enableVibration: false,
        ),
      );
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          alertChannelId,
          alertChannelName,
          description: alertChannelDescription,
          importance: Importance.defaultImportance,
          playSound: true,
          enableVibration: true,
        ),
      );
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          libraryChannelId,
          libraryChannelName,
          description: libraryChannelDescription,
          importance: Importance.low,
          showBadge: false,
          playSound: false,
          enableVibration: false,
        ),
      );
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          newEpisodesChannelId,
          newEpisodesChannelName,
          description: newEpisodesChannelDescription,
          importance: Importance.defaultImportance,
          playSound: false,
          enableVibration: false,
        ),
      );
    }

    _isInitialized = true;
  }

  Future<bool> _ensureNotificationPermission() async {
    if (isDesktopPlatform && Platform.isMacOS) {
      return _macOSPermissionGranted ??=
          await _notifications
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    }
    if (!Platform.isIOS) return true;

    final status = await Permission.notification.status;
    if (status.isGranted || status.isProvisional) return true;

    if (_notificationPermissionRequested ||
        status.isPermanentlyDenied ||
        status.isRestricted) {
      return false;
    }

    _notificationPermissionRequested = true;
    final requested = await Permission.notification.request();
    return requested.isGranted || requested.isProvisional;
  }

  Future<void> _showSafely({
    required int id,
    required String title,
    required String body,
    required NotificationDetails details,
    String? payload,
  }) async {
    if (!await _ensureNotificationPermission()) return;

    try {
      await _notifications.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } on PlatformException catch (e) {
      final isNotificationsNotAllowed =
          Platform.isIOS &&
          (e.code == 'Error 1' ||
              (e.message?.contains('UNErrorDomain error 1') ?? false) ||
              e.toString().contains('UNErrorDomain error 1'));

      if (isNotificationsNotAllowed) {
        debugPrint(
          'iOS notifications not allowed; skipping local notification',
        );
        return;
      }
      rethrow;
    }
  }

  /// Builds [NotificationDetails]. A non-null [progress] switches to the
  /// low-importance ongoing progress style; a negative value is indeterminate.
  /// Otherwise builds a dismissible alert.
  NotificationDetails _details({
    NoticeChannel channel = NoticeChannel.downloads,
    int? progress,
    bool playSound = false,
  }) {
    final inProgress = progress != null;
    assert(!inProgress || !playSound);
    final (name, description) = switch (channel) {
      NoticeChannel.downloads => (channelName, channelDescription),
      NoticeChannel.alerts => (alertChannelName, alertChannelDescription),
      NoticeChannel.libraryScan => (
        libraryChannelName,
        libraryChannelDescription,
      ),
      NoticeChannel.libraryActions => (
        'Library actions',
        'Progress and results for groups of songs',
      ),
      NoticeChannel.newEpisodes => (
        newEpisodesChannelName,
        newEpisodesChannelDescription,
      ),
      NoticeChannel.versions => (
        'New versions',
        'Tells when a new version of the app is out',
      ),
    };

    return NotificationDetails(
      android: AndroidNotificationDetails(
        channel.id,
        name,
        channelDescription: description,
        importance: inProgress ? Importance.low : Importance.defaultImportance,
        priority: inProgress ? Priority.low : Priority.defaultPriority,
        showProgress: inProgress,
        maxProgress: inProgress ? 100 : 0,
        progress: progress?.clamp(0, 100) ?? 0,
        indeterminate: (progress ?? 0) < 0,
        ongoing: inProgress,
        autoCancel: !inProgress,
        playSound: playSound,
        enableVibration: !inProgress,
        onlyAlertOnce: inProgress,
        icon: '@drawable/ic_notification_mornye',
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: !inProgress,
        presentSound: playSound,
      ),
      macOS: DarwinNotificationDetails(
        presentAlert: !inProgress,
        presentSound: playSound,
      ),
    );
  }

  /// The active foreground service owns the progress bar. If Android
  /// declines it, replace a local notification with the same run's result.
  /// [detail] is [body] for a Live Activity, which shows [progress] apart.
  Future<void> showBatchProgress({
    required String kind,
    required int id,
    required String title,
    required String body,
    required int progress,
    String? detail,
    WorkStep? step,
  }) async {
    if (!_showsProgressNotifications) return;
    if (await _showInBackgroundWork(
      kind,
      title: title,
      body: body,
      detail: detail,
      progress: progress,
      step: step,
    )) {
      return;
    }
    // Darwin would post a new banner for each song.
    if (Platform.isIOS) return;
    if (!_isInitialized) await initialize();
    await _showSafely(
      id: id,
      title: title,
      body: body,
      details: _details(
        channel: NoticeChannel.libraryActions,
        progress: progress,
      ),
    );
  }

  /// [covers] are the songs it was about, the last one first.
  Future<void> showBatchResult({
    required int id,
    required String title,
    required String body,
    List<String> covers = const [],
  }) async {
    try {
      await post(
        Notice(
          id: id,
          channel: NoticeChannel.libraryActions,
          title: title,
          text: body,
          covers: covers,
          mark: NoticeMark.done,
        ),
      );
    } catch (_) {
      // Never leave an ongoing fallback notification stuck at the last song.
      if (Platform.isAndroid) await _notifications.cancel(id: id);
      rethrow;
    }
  }

  String downloadingCountLabel(int count) =>
      _l10n?.queueDownloadingCount(count) ?? 'Downloading ($count)';

  String _downloadingTrackLabel(String trackName) =>
      _l10n?.notifDownloadingTrack(trackName) ?? 'Downloading $trackName';

  /// With several [downloads] at once, [trackName] is already the whole title
  /// ([downloadingCountLabel]) and [firstTrack] names one of them. [run]
  /// counts every queued download together.
  Future<void> showDownloadProgress({
    required String trackName,
    required String artistName,
    required int progress,
    required int total,
    required ({int done, int total, int percent}) run,
    int downloads = 1,
    String firstTrack = '',
    double speedMBps = 0,
    Duration? timeLeft,
    String coverUrl = '',
    List<RunSong>? songs,
  }) async {
    if (!_showsProgressNotifications) return;
    final percentage = total > 0 ? (progress * 100 ~/ total) : 0;
    final title = downloads > 1 ? trackName : _downloadingTrackLabel(trackName);
    if (await _showInIosDownloadWork(
      title: title,
      text: [
        if (artistName.isNotEmpty) artistName,
        '${run.percent}%',
      ].join(' • '),
      progress: run.percent,
      activity: downloadActivity(
        headline: trackName,
        detail: downloads > 1 ? firstTrack : artistName,
        run: run,
        status: downloadPaceLabel(speedMBps, timeLeft),
        songs: songs,
      ),
    )) {
      unawaited(_showIosDownloadCover(coverUrl));
      return;
    }
    if (!_isInitialized) await initialize();

    await _showSafely(
      id: downloadProgressId,
      title: title,
      body: [if (artistName.isNotEmpty) artistName, '$percentage%'].join(' • '),
      payload: _downloadsLink,
      details: _details(progress: percentage),
    );
  }

  Future<void> showDownloadFinalizing({
    required String trackName,
    required String artistName,
    required ({int done, int total, int percent}) run,
    List<RunSong>? songs,
  }) async {
    if (!_showsProgressNotifications) return;
    final title =
        _l10n?.notifFinalizingTrack(trackName) ?? 'Finalizing $trackName';
    final body = '$artistName • $embeddingMetadataLabel';
    if (await _showInIosDownloadWork(
      title: title,
      text: body,
      progress: run.percent,
      activity: downloadActivity(
        headline: trackName,
        detail: embeddingMetadataLabel,
        run: run,
        songs: songs,
      ),
    )) {
      return;
    }
    if (!_isInitialized) await initialize();

    await _showSafely(
      id: downloadProgressId,
      title: title,
      body: body,
      payload: _downloadsLink,
      details: _details(progress: 100),
    );
  }

  /// A song of a run is told by the run's progress and its result.
  Future<void> showDownloadComplete({
    required String trackName,
    required String artistName,
    int? completedCount,
    int? totalCount,
    bool alreadyInLibrary = false,
    String cover = '',
  }) async {
    unawaited(HapticFeedback.mediumImpact());
    if (!_look.downloads || (totalCount ?? 1) > 1) return;

    String title;
    if (alreadyInLibrary) {
      title = completedCount != null && totalCount != null
          ? (_l10n?.notifAlreadyInLibraryCount(completedCount, totalCount) ??
                'Already in Library ($completedCount/$totalCount)')
          : (_l10n?.notifAlreadyInLibrary ?? 'Already in Library');
    } else {
      title = completedCount != null && totalCount != null
          ? (_l10n?.notifDownloadCompleteCount(completedCount, totalCount) ??
                'Download Complete ($completedCount/$totalCount)')
          : (_l10n?.notifDownloadComplete ?? 'Download Complete');
    }

    await post(
      Notice(
        id: downloadProgressId,
        channel: NoticeChannel.downloads,
        title: title,
        text: '$trackName - $artistName',
        link: _downloadsLink,
        covers: [if (cover.isNotEmpty) cover],
        mark: NoticeMark.done,
        badge: true,
      ),
    );
  }

  /// [done] came in and [lost] did not, where the queue still knows them.
  Future<void> showQueueComplete({
    required int completedCount,
    required int failedCount,
    List<RunSong> done = const [],
    List<RunSong> lost = const [],
  }) async {
    if (completedCount <= 0 && failedCount <= 0) return;
    unawaited(
      failedCount > 0
          ? HapticFeedback.heavyImpact()
          : HapticFeedback.mediumImpact(),
    );
    // Android keeps the songs for its widget, whether or not it tells.
    if (done.length + lost.length >= completedCount + failedCount) {
      if (!_isInitialized) await initialize();
      if (await OutsideBridge.showDownloadsDone(done: done, lost: lost)) return;
    }
    if (!_look.downloads) return;

    final title = failedCount > 0
        ? (_l10n?.notifDownloadsFinished(completedCount, failedCount) ??
              'Downloads Finished ($completedCount done, $failedCount failed)')
        : (_l10n?.notifAllDownloadsComplete ?? 'All Downloads Complete');
    final body = failedCount > 0
        ? (_l10n?.notifDownloadsFinishedBody(completedCount, failedCount) ??
              '$completedCount downloaded, $failedCount failed')
        : (_l10n?.notifTracksDownloadedSuccess(completedCount) ??
              '$completedCount songs downloaded successfully');

    final covers = {
      for (final song in done)
        if (song.cover.isNotEmpty) song.cover,
    };
    await post(
      Notice(
        id: downloadProgressId,
        channel: NoticeChannel.alerts,
        title: title,
        text: body,
        lines: [
          for (final song in done.take(5)) '${song.title} - ${song.artist}',
        ],
        link: NotificationLink(
          NotificationPage.downloads,
          count: completedCount,
        ).encode(),
        covers: covers.toList(),
        picture: true,
        mark: NoticeMark.done,
        buttons: _buttons([
          if (failedCount > 0) NoticeButton.retry,
          if (completedCount > 0) NoticeButton.play,
          if (failedCount == 0) NoticeButton.open,
        ]),
        sound: true,
        badge: true,
      ),
    );
  }

  Future<void> showVerificationRequired({
    required String extensionId,
    String? extensionName,
    required String itemId,
  }) async {
    unawaited(HapticFeedback.mediumImpact());

    final title =
        _l10n?.notifVerificationRequiredTitle ?? 'Verification required';
    final name = extensionName?.trim() ?? '';
    final body = name.isEmpty
        ? _l10n?.notifVerificationRequiredBody ??
              'Open the app to complete verification and resume downloads'
        : _l10n?.notifVerificationRequiredBodyNamed(name) ??
              'Open the app to complete the $name verification and resume '
                  'downloads';

    await post(
      Notice(
        id: verificationRequiredId,
        channel: NoticeChannel.alerts,
        title: title,
        text: body,
        link: VerificationNotification(
          extensionId: extensionId,
          itemId: itemId,
          tapId: 'dart:${DateTime.now().microsecondsSinceEpoch}',
        ).encode(),
        mark: NoticeMark.pause,
        sound: true,
        badge: true,
      ),
    );
  }

  Future<void> cancelVerificationRequired() async {
    await _notifications.cancel(id: verificationRequiredId);
  }

  Future<void> showQueueCanceled({required int canceledCount}) async {
    if (canceledCount <= 0) return;
    unawaited(HapticFeedback.lightImpact());
    unawaited(OutsideBridge.clearDownloads());
    if (!_look.downloads) return;

    final title = _l10n?.notifDownloadsCanceledTitle ?? 'Downloads canceled';
    final body =
        _l10n?.notifDownloadsCanceledBody(canceledCount) ??
        '$canceledCount downloads canceled by user';

    await post(
      Notice(
        id: downloadProgressId,
        channel: NoticeChannel.downloads,
        title: title,
        text: body,
        link: _downloadsLink,
        mark: NoticeMark.pause,
        badge: true,
      ),
    );
  }

  Future<void> cancelDownloadNotification() async {
    await _notifications.cancel(id: downloadProgressId);
  }

  Future<void> showLibraryScanProgress({
    required double progress,
    required int scannedFiles,
    required int totalFiles,
    String? currentFile,
  }) async {
    if (!_showsProgressNotifications) return;
    if (!_isInitialized) await initialize();

    // Network scans read tags while discovering folders, so their total is
    // unknown. Zero percent would falsely imply that no files were processed.
    // Use the same indeterminate value for the foreground service and plugin.
    final hasTotal = totalFiles > 0;
    final percentage = hasTotal ? progress.clamp(0.0, 100.0).round() : -1;
    final progressBody = hasTotal
        ? (_l10n?.notifLibraryScanProgressWithTotal(
                scannedFiles,
                totalFiles,
                percentage,
              ) ??
              '$scannedFiles/$totalFiles files • $percentage%')
        : (_l10n?.notifLibraryScanProgressNoTotal(scannedFiles) ??
              '$scannedFiles files scanned');
    final body = (currentFile != null && currentFile.isNotEmpty)
        ? '$progressBody\n$currentFile'
        : progressBody;
    final title = _l10n?.notifScanningLibrary ?? 'Scanning local library';
    if (await _showInBackgroundWork(
      libraryScanWorkKind,
      title: title,
      body: body,
      progress: percentage,
    )) {
      return;
    }

    await _showSafely(
      id: libraryScanId,
      title: title,
      body: body,
      details: _details(
        channel: NoticeChannel.libraryScan,
        progress: percentage,
      ),
    );
  }

  Future<void> _showLibraryNotice({
    required String title,
    required String text,
    int newSongs = 0,
    List<String> covers = const [],
  }) => post(
    Notice(
      id: libraryScanId,
      channel: NoticeChannel.libraryScan,
      title: title,
      text: text,
      link: newSongs > 0
          ? NotificationLink(NotificationPage.library, count: newSongs).encode()
          : '',
      covers: covers,
      mark: NoticeMark.folder,
      buttons: _buttons([
        if (newSongs > 0) ...[NoticeButton.play, NoticeButton.open],
      ]),
    ),
  );

  /// [newSongs] is how many more songs the Library has than before, and
  /// [covers] are those of the newest.
  Future<void> showLibraryScanComplete({
    required int totalTracks,
    int excludedDownloadedCount = 0,
    int errorCount = 0,
    int newSongs = 0,
    List<String> covers = const [],
  }) async {
    if (!_look.library) return;

    final extras = <String>[];
    if (excludedDownloadedCount > 0) {
      extras.add(
        _l10n?.notifLibraryScanExcluded(excludedDownloadedCount) ??
            '$excludedDownloadedCount excluded',
      );
    }
    if (errorCount > 0) {
      extras.add(
        _l10n?.notifLibraryScanErrors(errorCount) ??
            '$errorCount ${errorCount == 1 ? 'error' : 'errors'}',
      );
    }
    final suffix = extras.isEmpty ? '' : ' (${extras.join(', ')})';

    await _showLibraryNotice(
      title: newSongs > 0
          ? _l10n?.noticeMoreSongs(newSongs) ??
                '$newSongs more songs in your Library'
          : _l10n?.notifLibraryScanComplete ?? 'Library scan complete',
      text:
          '${_l10n?.notifLibraryScanCompleteBody(totalTracks) ?? '$totalTracks songs indexed'}$suffix',
      newSongs: newSongs,
      covers: covers,
    );
  }

  /// Told even when results are not: the songs on screen are out of date.
  Future<void> showLibraryScanFailed(String message) => _showLibraryNotice(
    title: _l10n?.notifLibraryScanFailed ?? 'Library scan failed',
    text: _l10n?.errorMessage(message) ?? userFacingErrorMessage(message),
  );

  Future<void> showLibraryScanCancelled() async {
    if (!_look.library) return;
    await _showLibraryNotice(
      title: _l10n?.notifLibraryScanCancelled ?? 'Library scan cancelled',
      text: _l10n?.notifLibraryScanStopped ?? 'Scan stopped before completion.',
    );
  }

  Future<void> showLibraryScanPaused({required int scannedFiles}) async {
    if (!_look.library) return;
    await _showLibraryNotice(
      title: _l10n?.notifLibraryScanPaused ?? 'Library scan paused',
      text:
          _l10n?.notifLibraryScanPausedBody(scannedFiles) ??
          '$scannedFiles files scanned. Resume in Local Library settings to '
              'continue from here.',
    );
  }

  /// Clears a paused-scan notice once the foreground service shows progress.
  Future<void> cancelLibraryScanNotification() async {
    await _notifications.cancel(id: libraryScanId);
  }

  Future<void> showUpdateDownloadProgress({
    required String version,
    required int received,
    required int total,
  }) async {
    if (!_showsProgressNotifications) return;
    if (!_isInitialized) await initialize();

    final percentage = total > 0 ? (received * 100 ~/ total) : 0;
    final receivedMB = formatMegabytes(received);
    final totalMB = formatMegabytes(total);
    final title =
        _l10n?.notifDownloadingUpdate(version) ??
        'Downloading ${AppInfo.appName} v$version';
    final body =
        _l10n?.notifUpdateProgress(receivedMB, totalMB, percentage) ??
        '$receivedMB / $totalMB MB • $percentage%';
    if (await _showInBackgroundWork(
      updateDownloadWorkKind,
      title: title,
      body: body,
      progress: total > 0 ? percentage : -1,
    )) {
      return;
    }

    await _showSafely(
      id: updateDownloadId,
      title: title,
      body: body,
      details: _details(progress: percentage),
    );
  }

  Future<void> showUpdateDownloadComplete({required String version}) => post(
    Notice(
      id: updateDownloadId,
      channel: NoticeChannel.alerts,
      title: _l10n?.notifUpdateReady ?? 'Update Ready',
      text:
          _l10n?.notifUpdateReadyBody(version) ??
          '${AppInfo.appName} v$version downloaded. Tap to install.',
      link: NotificationLink(
        NotificationPage.update,
        version: version,
      ).encode(),
      version: version,
      buttons: _buttons([NoticeButton.install, NoticeButton.later]),
      sound: true,
      badge: true,
    ),
  );

  Future<void> showUpdateDownloadFailed({required String version}) => post(
    Notice(
      id: updateDownloadId,
      channel: NoticeChannel.alerts,
      title: _l10n?.notifUpdateFailed ?? 'Update Failed',
      text:
          _l10n?.notifUpdateFailedBody ??
          'Could not download update. Try again later.',
      link: NotificationLink(
        NotificationPage.update,
        version: version,
      ).encode(),
      version: version,
      buttons: _buttons([NoticeButton.retry]),
      sound: true,
    ),
  );

  /// Tells that [version] is out, with the first of its [changes].
  Future<void> showNewVersion({
    required String version,
    List<String> changes = const [],
  }) => post(
    Notice(
      id: updateDownloadId,
      channel: NoticeChannel.versions,
      title: newVersionTitle(version),
      text: changes.firstOrNull ?? newVersionText,
      lines: changes,
      link: NotificationLink(
        NotificationPage.update,
        version: version,
      ).encode(),
      version: version,
      buttons: _buttons([NoticeButton.download, NoticeButton.skip]),
      badge: true,
    ),
  );

  String newVersionTitle(String version) =>
      _l10n?.noticeVersionOut(version) ?? '${AppInfo.appName} $version is here';

  String get newVersionText =>
      _l10n?.noticeVersionText ?? 'Open it to see what has changed';

  /// What Android needs to tell of a new version by itself.
  Map<String, String> versionCheckTexts() => {
    'title': newVersionTitle('{version}'),
    'text': newVersionText,
    'download': _buttonTitle(NoticeButton.download),
    'skip': _buttonTitle(NoticeButton.skip),
  };

  Future<void> cancelUpdateNotification() async {
    await _notifications.cancel(id: updateDownloadId);
  }

  /// Tells that followed shows have new [episodes]. One episode names its
  /// show and title; several collapse into one notice with their count.
  /// [feedUrl] is the show they belong to and [episode] the id, when it is
  /// only one; [covers] are the shows' own.
  Future<void> showNewEpisodes(
    List<({String showTitle, String episodeTitle})> episodes, {
    String? feedUrl,
    String? episode,
    List<String> covers = const [],
  }) async {
    if (episodes.isEmpty) return;
    final content = newEpisodesContent(
      episodes,
      countLabel: (count) =>
          _l10n?.notifNewEpisodes(count) ?? '$count new episodes',
    );

    await post(
      Notice(
        id: newEpisodesId,
        channel: NoticeChannel.newEpisodes,
        title: content.title,
        text: content.body,
        header: episode == null ? '' : _l10n?.noticeNewEpisode ?? '',
        lines: [
          if (episodes.length > 1)
            for (final found in episodes.take(5))
              '${found.showTitle}: ${found.episodeTitle}',
        ],
        link: NotificationLink(
          NotificationPage.episodes,
          feedUrl: feedUrl,
          episode: episode,
        ).encode(),
        covers: covers,
        squareCovers: true,
        buttons: _buttons([
          if (episode != null) ...[NoticeButton.play, NoticeButton.download],
        ]),
        badge: true,
      ),
    );
  }

  @visibleForTesting
  static ({String title, String body}) newEpisodesContent(
    List<({String showTitle, String episodeTitle})> episodes, {
    required String Function(int count) countLabel,
  }) {
    if (episodes.length == 1) {
      final only = episodes.single;
      return (title: only.showTitle, body: only.episodeTitle);
    }
    final shows = <String>[];
    for (final episode in episodes) {
      if (!shows.contains(episode.showTitle)) shows.add(episode.showTitle);
    }
    if (shows.length == 1) {
      return (title: shows.single, body: countLabel(episodes.length));
    }
    return (title: countLabel(episodes.length), body: shows.join(', '));
  }
}
