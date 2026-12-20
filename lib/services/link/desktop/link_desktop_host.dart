import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/desktop/link_arriving_files.dart';
import 'package:mornye/services/link/desktop/link_catalog_exporter.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_ops.dart';
import 'package:mornye/services/link/desktop/link_library_executor.dart';
import 'package:mornye/services/link/desktop/link_library_jobs_host.dart';
import 'package:mornye/services/link/desktop/link_desktop_transfers.dart';
import 'package:mornye/services/link/desktop/link_downloads.dart';
import 'package:mornye/services/link/desktop/link_host_files.dart';
import 'package:mornye/services/link/desktop/link_phone_catalogs.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_phone_host_lifetime.dart';
import 'package:mornye/services/link/desktop/link_phone_library.dart';
import 'package:mornye/services/link/desktop/link_phone_sources.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/desktop/link_transfer_songs.dart';
import 'package:mornye/services/link/desktop/link_web_covers.dart';
import 'package:mornye/services/link/features/link_library_lookup.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_lyrics_translations.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/services/link/sync/link_app_settings_sync.dart';
import 'package:mornye/services/link/sync/link_profile_sync.dart';
import 'package:mornye/services/link/sync/link_sound_sync_handlers.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sync_handlers.dart';
import 'package:mornye/services/link/together/link_together_deck.dart';
import 'package:mornye/services/link/together/link_together_host.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/lyrics_translation_sharing.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('MornyeLink');

/// Whether the owner turned the server on (default off).
const linkDesktopEnabledKey = 'link_desktop_enabled';

/// The name phones see; defaults to the computer's host name.
const linkDesktopNameKey = 'link_desktop_name';

/// Whether new phones on the trusted network pair without asking (default
/// off).
const linkDesktopTrustNetworkKey = 'link_desktop_trust_network';

/// The subnets this computer was on when "Trust this network" was turned on.
const linkDesktopTrustedSubnetsKey = 'link_desktop_trusted_subnets';

/// Whether the owner shares this phone with other phones (default off).
/// Apart from the desktop's key, so a settings backup from a computer does
/// not turn it on.
const linkPhoneHostEnabledKey = 'link_phone_host_enabled';

/// The name other phones see; defaults to this phone's name.
const linkPhoneHostNameKey = 'link_phone_host_name';

/// This phone's name and platform as its host announces them. Tests
/// override it.
final linkPhoneHostIdentityProvider =
    Provider<({Future<String> Function() name, String platform})>((ref) {
      final environment = ref.watch(linkClientEnvironmentProvider);
      return (name: environment.deviceName, platform: environment.platform);
    });

/// The computer's host name without a `.local` or domain suffix.
String linkDefaultDeviceName() {
  try {
    final host = Platform.localHostname.trim();
    final dot = host.indexOf('.');
    final name = dot > 0 ? host.substring(0, dot) : host;
    if (name.isNotEmpty) return name;
  } on Object {
    // Some sandboxes hide the host name.
  }
  return 'Mornye';
}

String? _cleanName(String? name) {
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

/// What the catalog export depends on: finished downloads, scans and
/// whether scanned sources show in the Library. The host re-exports when it
/// changes. Tests override it.
final linkLibraryRevisionProvider =
    Provider<({int downloads, int library, bool includeLocal})>(
      (ref) => (
        downloads: ref.watch(
          downloadHistoryProvider.select((state) => state.loadedIndexVersion),
        ),
        library: ref.watch(
          localLibraryProvider.select((state) => state.loadedIndexVersion),
        ),
        includeLocal: ref.watch(
          settingsProvider.select((settings) => settings.localLibraryEnabled),
        ),
      ),
    );

enum LinkHostPhase { stopped, starting, running, failed }

const Object _keep = Object();

@immutable
class LinkDesktopHostState {
  const LinkDesktopHostState({
    this.loaded = false,
    this.enabled = false,
    this.name = '',
    this.trustNetwork = false,
    this.phase = LinkHostPhase.stopped,
    this.server,
    this.error,
    this.clients = const [],
    this.devices = const [],
    this.phoneStates = const {},
    this.phoneCatalogRevisions = const {},
    this.libraryJobs = const [],
    this.catalogSongs,
    this.followedPhone,
    this.togetherPhone,
    this.phoneFeatures = const {},
  });

  /// Whether the saved settings were read.
  final bool loaded;
  final bool enabled;
  final String name;

  /// "Trust this network": new phones on the network this computer was on
  /// when it was turned on pair without a PIN and without asking.
  final bool trustNetwork;
  final LinkHostPhase phase;

  /// The running server, or null.
  final LinkHostServer? server;

  /// Why the server failed to start.
  final String? error;

  /// Phones with an open WebSocket.
  final List<LinkClientInfo> clients;

  /// Paired phones and Subsonic apps.
  final List<LinkPairedDevice> devices;

  /// The latest `player.state` of each connected phone.
  final Map<String, LinkPlayerState> phoneStates;

  /// Catalog or cover updates that can complete after a phone's player state.
  final Map<String, int> phoneCatalogRevisions;

  /// File changes requested by phones, including finished and failed jobs.
  final List<LinkHostedLibraryJob> libraryJobs;

  /// Songs in the last catalog the server loaded.
  final int? catalogSongs;

  /// The connected phone whose player the desktop's player screens show and
  /// drive, as the phone shows the desktop after Play on desktop: one that
  /// started playing while the desktop did not, or the explicit target of
  /// Continue on phone. Null while the desktop shows its own player.
  final String? followedPhone;

  /// The connected phone this device plays together with, or null.
  final String? togetherPhone;

  /// What each connected phone announced on its connection
  /// ([LinkQueueControl.clientFeatures]); none for an older phone.
  final Map<String, List<String>> phoneFeatures;

  bool get running => phase == LinkHostPhase.running && server != null;

  /// Whether the connected phone [deviceId] edits its queue for this host
  /// and answers commands.
  bool phoneControlsQueue(String deviceId) =>
      phoneFeatures[deviceId]?.contains(LinkQueueControl.phoneFeature) ?? false;

  LinkDesktopHostState copyWith({
    bool? loaded,
    bool? enabled,
    String? name,
    bool? trustNetwork,
    LinkHostPhase? phase,
    Object? server = _keep,
    Object? error = _keep,
    List<LinkClientInfo>? clients,
    List<LinkPairedDevice>? devices,
    Map<String, LinkPlayerState>? phoneStates,
    Map<String, int>? phoneCatalogRevisions,
    List<LinkHostedLibraryJob>? libraryJobs,
    Object? catalogSongs = _keep,
    Object? followedPhone = _keep,
    Object? togetherPhone = _keep,
    Map<String, List<String>>? phoneFeatures,
  }) => LinkDesktopHostState(
    loaded: loaded ?? this.loaded,
    enabled: enabled ?? this.enabled,
    name: name ?? this.name,
    trustNetwork: trustNetwork ?? this.trustNetwork,
    phase: phase ?? this.phase,
    server: identical(server, _keep) ? this.server : server as LinkHostServer?,
    error: identical(error, _keep) ? this.error : error as String?,
    clients: clients ?? this.clients,
    devices: devices ?? this.devices,
    phoneStates: phoneStates ?? this.phoneStates,
    phoneCatalogRevisions: phoneCatalogRevisions ?? this.phoneCatalogRevisions,
    libraryJobs: libraryJobs ?? this.libraryJobs,
    catalogSongs: identical(catalogSongs, _keep)
        ? this.catalogSongs
        : catalogSongs as int?,
    followedPhone: identical(followedPhone, _keep)
        ? this.followedPhone
        : followedPhone as String?,
    togetherPhone: identical(togetherPhone, _keep)
        ? this.togetherPhone
        : togetherPhone as String?,
    phoneFeatures: phoneFeatures ?? this.phoneFeatures,
  );
}

/// Runs the Mornye Link server on desktop: keeps its settings, starts and
/// stops it, exports the catalog, answers forwarded requests through
/// [linkHostRouterProvider] and pushes the desktop player to phones.
///
/// On a phone the same host shares the phone with other phones while the
/// owner turned it on and the app is open or plays
/// ([LinkPhoneHostLifetime]). It leaves out what only a computer does
/// (downloads, opening links, file changes) and announces so.
class LinkDesktopHost extends Notifier<LinkDesktopHostState> {
  static const exportDelay = Duration(seconds: 10);
  static const deletionExportDelay = Duration(milliseconds: 300);
  static const stateDelay = Duration(milliseconds: 250);
  static const stateInterval = Duration(seconds: 15);
  static const downloadsDelay = Duration(seconds: 1);

  late LinkDesktopBackend _backend;
  final _pairingEvents = StreamController<LinkPairingEvent>.broadcast();
  final _pairRequests = StreamController<LinkPairRequestEvent>.broadcast();

  /// The subnets "Trust this network" remembered; empty when off.
  var _trustedSubnets = const <String>[];
  final _backendSubscriptions = <StreamSubscription<Object?>>[];
  final _appSubscriptions = <ProviderSubscription<Object?>>[];
  StreamSubscription<void>? _playerSubscription;
  void Function()? _unsubscribeSourceDeletion;
  LinkPlayerPort? _player;
  LinkDesktopOps? _ops;
  LinkLibraryJobsHost? _libraryJobs;
  LinkLyricsTranslations? _lyricsTranslations;
  LinkArrivingFiles? _arriving;
  LinkPhoneCatalogs? _phoneCatalogs;
  LinkPhoneSources? _phoneSources;
  LinkDesktopTransfers? _transfers;
  LinkWebCovers? _webCovers;
  StreamSubscription<void>? _webCoversAdded;
  DesktopLinkCatalogIndex? _index;

  /// Play together with one phone: while it runs, both players play and
  /// the "one player at a time" rules leave that phone alone.
  LinkTogetherHost? _together;

  /// Phone sources to scan again after the next export, which knows the
  /// songs transfers saved from them.
  final _rescanAfterExport = <String>{};
  LinkPlayerState? _lastSentState;
  Timer? _exportTimer;
  bool _urgentExportScheduled = false;
  Timer? _stateTimer;
  Timer? _heartbeat;
  Timer? _downloadsTimer;
  LinkDownloadUpdates? _downloadUpdates;
  Future<void> _transition = Future.value();
  bool _exporting = false;
  bool _exportAgain = false;
  bool _serverStarted = false;
  String _lastReceivedDir = '';

  /// Counts the servers started or adopted; a new one has no catalog yet.
  int _serverRun = 0;

  /// The digest of the catalog the server of [_serverRun] read last.
  ({int run, String digest})? _pushedCatalog;

  /// On a phone: whether the app is open or plays, while sharing is on.
  LinkPhoneHostLifetime? _lifetime;
  AppLifecycleListener? _lifecycle;
  ProviderSubscription<bool>? _playing;
  bool _phonePartsInstalled = false;

  /// Whether this host shares a phone rather than a computer.
  bool get _phone => !isDesktopPlatform;

  String get _enabledKey =>
      _phone ? linkPhoneHostEnabledKey : linkDesktopEnabledKey;

  String get _nameKey => _phone ? linkPhoneHostNameKey : linkDesktopNameKey;

  /// A phone host runs only while the app is open or plays.
  bool get _mayRun => !_phone || (_lifetime?.allowed ?? false);

  /// The phones told of that catalog: the server's push reaches only the
  /// phones connected then, so one that connects later is told itself.
  final _catalogTold = <String>{};

  @override
  LinkDesktopHostState build() {
    _backend = ref.watch(linkDesktopBackendProvider);
    ref.onDispose(_dispose);
    if (isDesktopPlatform) {
      _installPhoneSongs();
      _installWebCovers();
      Future.microtask(_restore);
    } else if (ref.read(linkClientSupportedProvider)) {
      Future.microtask(_restore);
    }
    return const LinkDesktopHostState();
  }

  /// What a phone host needs only once sharing starts, so a phone that
  /// never shares does not set up other phones' songs.
  void _installPhoneParts() {
    if (_phonePartsInstalled) return;
    _phonePartsInstalled = true;
    _installPhoneSongs();
    _installWebCovers();
  }

  /// Follows the app's lifecycle and playback while a phone shares.
  void _watchPhone() {
    if (_lifetime != null) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final lifetime = _lifetime = LinkPhoneHostLifetime(
      foreground:
          lifecycle != AppLifecycleState.paused &&
          lifecycle != AppLifecycleState.hidden &&
          lifecycle != AppLifecycleState.detached,
      playing: ref.read(playbackPlayingProvider),
      // iOS suspends a silent app within seconds and may take its listening
      // socket, so it stops at once instead of serving from a dead socket.
      grace: ref.read(linkPhoneHostIdentityProvider).platform == 'ios'
          ? Duration.zero
          : const Duration(seconds: 10),
      onChanged: (allowed, reason) {
        if (!ref.mounted || !state.enabled) return;
        if (allowed) {
          unawaited(_queue(_start));
        } else {
          unawaited(_queue(() => _stop(reason: reason)));
        }
      },
    );
    _lifecycle = AppLifecycleListener(
      onStateChange: (next) {
        // Inactive covers the iOS control centre and app switcher.
        if (next == AppLifecycleState.inactive) return;
        lifetime.foreground = next == AppLifecycleState.resumed;
      },
    );
    _playing = ref.listen(
      playbackPlayingProvider,
      (_, playing) => lifetime.playing = playing,
    );
  }

  void _unwatchPhone() {
    _lifetime?.dispose();
    _lifetime = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _playing?.close();
    _playing = null;
  }

  /// The name a new host takes: the computer's host name, or this phone's
  /// own name.
  Future<String> _defaultName() async {
    if (!_phone) return linkDefaultDeviceName();
    try {
      return _cleanName(await ref.read(linkPhoneHostIdentityProvider).name()) ??
          'Mornye';
    } on Object catch (error) {
      _log.w('Could not read this phone\'s name: $error');
      return 'Mornye';
    }
  }

  /// Android 17 asks before an app takes connections on the local network;
  /// the owner turning sharing on is the moment to ask.
  Future<void> _askLocalNetwork() async {
    try {
      await LocalNetworkAccess.instance.ensureGranted();
    } on Object catch (error) {
      _log.w('Link: local network access for sharing was refused: $error');
    }
  }

  /// Fetches the web covers of the songs that have no cover file once an
  /// export lists them; the next export names them.
  void _installWebCovers() {
    final covers = ref.read(linkWebCoversProvider);
    _webCovers = covers;
    _webCoversAdded = covers.added.listen((_) {
      if (ref.mounted) _scheduleExport();
    });
  }

  /// Keeps paired phones' songs and shows them in Library; they play while
  /// the phone is connected or once received.
  void _installPhoneSongs() {
    final library = ref.read(linkPhoneLibraryProvider);
    final catalogs = _phoneCatalogs = LinkPhoneCatalogs(
      root: ref.read(linkPhoneFolderProvider),
      paired: _isPairedPhone,
      onCommit: (deviceId) => unawaited(_onPhoneCommit(deviceId)),
      libraryCovers: library.coverPaths,
    );
    final phoneSources = _phoneSources = LinkPhoneSources(
      catalogs: catalogs,
      index: () => _index,
      receivedDir: () => ref.mounted ? _receivedDir() : '',
      connectedDevice: _connectedPhone,
      connectedDevices: () => [
        if (ref.mounted)
          for (final client in state.clients) client.deviceId,
      ],
      send: (message, deviceId) => _send(message, deviceId: deviceId),
      arriving: () => ref.mounted ? _arrivingFiles() : null,
    );
    NetworkStorageService.instance.virtualSources = phoneSources;
    _transfers = LinkDesktopTransfers(
      store: () => ref.read(linkTransfersProvider.notifier),
      send: (message, deviceId) => _send(message, deviceId: deviceId),
      fetch: phoneSources.receive,
      index: () => _index,
      downloads: () => ref.read(linkTransferDownloadsProvider),
      connected: (deviceId) =>
          ref.mounted &&
          state.clients.any((client) => client.deviceId == deviceId),
      deviceName: _deviceName,
      isPhone: _isPairedPhone,
      covers: (deviceId) => catalogs.coverPaths(linkPhoneSourceId(deviceId)),
      onSaved: _onTransferSaved,
      onOffer: (transfer) {
        if (ref.mounted) {
          ref.read(linkTransferOfferNoticeProvider.notifier).show(transfer);
        }
      },
    );
  }

  /// The connected phone whose songs are the Library source [sourceId].
  String? _connectedPhone(String sourceId) {
    if (!ref.mounted) return null;
    for (final client in state.clients) {
      if (linkPhoneSourceId(client.deviceId) == sourceId) {
        return client.deviceId;
      }
    }
    return null;
  }

  /// A transfer saved songs of the phone [deviceId]: once the catalog
  /// knows them, its Library source leaves them out.
  void _onTransferSaved(String deviceId) {
    if (!ref.mounted) return;
    _rescanAfterExport.add(linkPhoneSourceId(deviceId));
    _scheduleExport();
  }

  /// The received folder of the running server, or of the last one.
  String _receivedDir() {
    final dir = state.server?.receivedDir ?? '';
    if (dir.isNotEmpty) _lastReceivedDir = dir;
    return _lastReceivedDir;
  }

  LinkArrivingFiles _arrivingFiles() => _arriving ??= LinkArrivingFiles(
    register: ref.read(musicPlayerRuntimeProvider).streamWhileArriving,
  );

  /// `linkPaired` and `linkPairingEnded`, for the pairing dialog.
  Stream<LinkPairingEvent> pairingEvents() => _pairingEvents.stream;

  /// Phones asking to pair without a PIN, for the "Allow" dialog.
  Stream<LinkPairRequestEvent> pairRequests() => _pairRequests.stream;

  /// Allows or denies a phone's request; false when it expired or was
  /// answered already. Allowing pairs the phone.
  Future<bool> answerPairRequest(String requestId, {required bool allow}) =>
      _backend.answerPairRequest(requestId, allow: allow);

  Future<void> _restore() async {
    String? name;
    var enabled = false;
    var trustNetwork = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled = prefs.getBool(_enabledKey) ?? false;
      name = _cleanName(prefs.getString(_nameKey));
      if (!_phone) {
        final subnets = prefs.getStringList(linkDesktopTrustedSubnetsKey);
        // Without its remembered network the switch stays off.
        trustNetwork =
            subnets != null &&
            (prefs.getBool(linkDesktopTrustNetworkKey) ?? false);
        _trustedSubnets = trustNetwork ? subnets : const [];
      }
    } on Object catch (error) {
      _log.w('Could not read the Mornye Link settings: $error');
    }
    name ??= await _defaultName();
    if (!ref.mounted) return;
    state = state.copyWith(
      loaded: true,
      enabled: enabled,
      name: name,
      trustNetwork: trustNetwork,
    );
    if (enabled) {
      if (_phone) _watchPhone();
      await _queue(_start);
    } else if (!_phone) {
      // The paired devices are listed while the server is off as well. A
      // phone lists them only while it shares.
      await refreshDevices();
    }
  }

  Future<void> _persist(Future<void> Function(SharedPreferences) write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } on Object catch (error) {
      _log.w('Could not save the Mornye Link settings: $error');
    }
  }

  /// Runs start and stop one after another; a failed step does not block
  /// the next.
  Future<void> _queue(Future<void> Function() action) =>
      _transition = _transition.then((_) => action()).catchError((
        Object error,
        StackTrace stack,
      ) {
        _log.e('Mornye Link step failed', error, stack);
      });

  /// Turns the server on or off and remembers the choice.
  Future<void> setEnabled(bool enabled) async {
    state = state.copyWith(enabled: enabled, loaded: true);
    if (state.name.isEmpty) {
      final name = await _defaultName();
      if (!ref.mounted) return;
      state = state.copyWith(name: name);
    }
    await _persist((prefs) => prefs.setBool(_enabledKey, enabled));
    if (_phone) {
      if (enabled) {
        _watchPhone();
        await _askLocalNetwork();
      } else {
        _unwatchPhone();
      }
    }
    await _queue(enabled ? _start : () => _stop(reason: 'sharing was off'));
  }

  /// Renames the server; a running server restarts under the new name.
  Future<void> setName(String name) async {
    final cleaned = _cleanName(name) ?? await _defaultName();
    if (cleaned == state.name || !ref.mounted) return;
    state = state.copyWith(name: cleaned);
    await _persist((prefs) => prefs.setString(_nameKey, cleaned));
    if (!state.enabled) return;
    await _queue(() async {
      await _stop(reason: 'renamed');
      await _start();
    });
  }

  /// Turns "Trust this network" on or off and remembers the choice. Turning
  /// it on remembers the networks this computer is on now. A computer only:
  /// a phone host does not pair without a PIN.
  Future<void> setTrustNetwork(bool trust) async {
    if (_phone) return;
    state = state.copyWith(trustNetwork: trust);
    final List<String> subnets;
    try {
      subnets = await _backend.setTrustNetwork(trust);
    } on Object catch (error) {
      _log.w('Could not apply "Trust this network": $error');
      if (ref.mounted) state = state.copyWith(trustNetwork: !trust);
      return;
    }
    _trustedSubnets = subnets;
    await _persist((prefs) async {
      await prefs.setBool(linkDesktopTrustNetworkKey, trust);
      if (trust) {
        await prefs.setStringList(linkDesktopTrustedSubnetsKey, subnets);
      } else {
        await prefs.remove(linkDesktopTrustedSubnetsKey);
      }
    });
  }

  Future<void> _applyTrustNetwork() async {
    try {
      await _backend.setTrustNetwork(
        state.trustNetwork,
        subnets: _trustedSubnets,
      );
    } on Object catch (error) {
      _log.w('Could not apply "Trust this network": $error');
    }
  }

  /// Starts the server again after a failure.
  Future<void> retry() async {
    if (_phone) await _askLocalNetwork();
    await _queue(_start);
  }

  String _describe(Object error) => error is PlatformException
      ? (error.message?.isNotEmpty == true ? error.message! : error.code)
      : error.toString();

  Future<void> _start() async {
    if (!ref.mounted || !state.enabled || state.running || !_mayRun) return;
    if (_phone) _installPhoneParts();
    state = state.copyWith(phase: LinkHostPhase.starting, error: null);
    _listenBackend();
    _registerFeatures(ref.read(linkHostRouterProvider));
    try {
      // A phone's server never outlives the app, so there is none to adopt.
      var server = _phone ? null : await _runningServer();
      if (server != null && server.name != state.name) {
        await _backend.stop();
        server = null;
      }
      server ??= await _backend.start(
        name: state.name,
        platform: _phone
            ? ref.read(linkPhoneHostIdentityProvider).platform
            : Platform.operatingSystem,
        // Only a computer asks its owner to allow a phone.
        features: _phone
            ? const [LinkQueueControl.hostRemoveMany]
            : const [
                ...LinkHostFeatures.all,
                LinkHostFeatures.pairRequest,
                LinkQueueControl.hostRemoveMany,
              ],
      );
      if (!_phone) await _applyTrustNetwork();
      _serverStarted = true;
      _serverRun++;
      _log.i(
        _phone
            ? 'Link: host started on port ${server.port} '
                  '(${_lifetime?.reason ?? 'sharing is on'})'
            : 'Link: host started on port ${server.port}',
      );
      if (!ref.mounted) return;
      state = state.copyWith(phase: LinkHostPhase.running, server: server);
    } on Object catch (error, stack) {
      _log.e('Could not start Mornye Link', error, stack);
      _cancelBackend();
      if (ref.mounted) {
        state = state.copyWith(
          phase: LinkHostPhase.failed,
          server: null,
          error: _describe(error),
        );
      }
      return;
    }
    _listenApp();
    unawaited(refreshDevices());
    unawaited(exportCatalog());
  }

  /// A server still running from before (a hot restart keeps the backend),
  /// with its connected phones.
  Future<LinkHostServer?> _runningServer() async {
    try {
      final status = await _backend.status();
      if (status.server != null && ref.mounted) {
        state = state.copyWith(clients: status.clients);
      }
      return status.server;
    } on Object catch (error) {
      _log.d('No running Mornye Link server: $error');
      return null;
    }
  }

  /// Stops the server; [reason] goes to the log.
  Future<void> _stop({String reason = 'stopped'}) async {
    _cancelApp();
    _cancelBackend();
    _exportAgain = false;
    if (_serverStarted) {
      _serverStarted = false;
      try {
        await _backend.stop();
        _log.i('Link: host stopped ($reason)');
      } on Object catch (error) {
        _log.w('Could not stop Mornye Link: $error');
      }
    }
    // After the stop, so an export finishing meanwhile fetches nothing.
    _webCovers?.stop();
    // The server that borrowed them is gone.
    if (_phone && ref.mounted) {
      unawaited(ref.read(linkHostFilesProvider).closeAll());
    }
    _index = null;
    _lastSentState = null;
    _localPlaying = false;
    if (!ref.mounted) return;
    ref.read(linkCatalogIndexProvider.notifier).set(null);
    _phoneSources?.keepConnected(const {});
    _transfers?.keepConnected(const {});
    _together?.keepConnected(const {});
    state = state.copyWith(
      phase: LinkHostPhase.stopped,
      server: null,
      error: null,
      clients: const [],
      phoneStates: const {},
      phoneCatalogRevisions: const {},
      catalogSongs: null,
      followedPhone: null,
      phoneFeatures: const {},
    );
    _failCommands();
    unawaited(refreshDevices());
  }

  LinkDesktopOps _createOps() {
    final player = ref.read(linkDesktopPlayerProvider);
    _player = player;
    return LinkDesktopOps(
      player: player,
      downloads: ref.read(linkDesktopDownloadsProvider),
      downloadItems: () => ref.read(linkDownloadItemsProvider),
      openUrl: ref.read(linkOpenUrlProvider),
      index: () => _index,
      desktopName: () => state.name,
      deviceName: _deviceName,
      receivedDir: () => state.server?.receivedDir ?? '',
      phoneCovers: (fileIds) async =>
          await _phoneCatalogs?.coversFor(fileIds) ?? const {},
      // The catalog index has no network source songs; a phone's track of
      // one still plays from the Library.
      networkPlayable: LinkTrackResolver(
        lookup: LinkNetworkLookup(
          library: ref
              .read(musicPlayerRuntimeProvider)
              .dependencies
              .libraryDatabase,
          includeLibrary: () => ref.read(settingsProvider).localLibraryEnabled,
        ),
      ).resolve,
      arriving: _arrivingFiles(),
      autoplay: () => ref.read(settingsProvider).autoplay,
      autoMix: () => ref.read(settingsProvider).autoMix,
      setAutoplay: (enabled) =>
          ref.read(settingsProvider.notifier).setAutoplay(enabled),
      setAutoMix: (enabled) =>
          ref.read(settingsProvider.notifier).setAutoMix(enabled),
    );
  }

  /// Registers every feature's forwarded ops on [router]. Each start
  /// registers again, which replaces the earlier handlers.
  ///
  /// Integration point for the other Mornye Link units: add their
  /// registrars here, for example L4's
  /// `registerLinkSyncHandlers(router, ref);` for `collections`, `history`
  /// and the Subsonic playlist, star and scrobble ops.
  void _registerFeatures(LinkHostRouter router) {
    (_ops ??= _createOps()).register(router);
    if (_phone) {
      // A phone host neither downloads for other phones nor opens their
      // links, and runs no file changes; it announces so in `features`.
      router
        ..unregister(LinkOps.downloads)
        ..unregister(LinkOps.open);
      ref.read(linkHostFilesProvider).register(router);
    } else {
      _registerLibraryJobs(router);
    }
    _phoneCatalogs?.register(router);
    _transfers?.register(router);
    (_together ??= _createTogether()).register(router);
    registerLinkSyncHandlers(router, ref);
    ref.read(linkCollectionsChangedHookProvider.notifier).set(() {
      if (!ref.mounted || !state.running || state.clients.isEmpty) return;
      unawaited(_send({'type': LinkMessageTypes.collectionsChanged}));
    });
    registerLinkSoundSyncHandlers(
      router,
      ref,
      notifyPhones: () {
        if (!ref.mounted || !state.running || state.clients.isEmpty) return;
        unawaited(_send({'type': LinkSoundSyncMessages.preferencesChanged}));
      },
    );
    // A phone shares with phones that may be someone else's: their profile
    // and app settings never replace this phone's.
    if (_phone) return;
    void Function() changed(String scope) => () {
      if (!ref.mounted || !state.running || state.clients.isEmpty) return;
      unawaited(
        _send({
          'type': LinkSoundSyncMessages.preferencesChanged,
          'scope': scope,
        }),
      );
    };
    registerLinkProfileSyncHandlers(
      router,
      ref,
      notifyPhones: changed(LinkSyncScopes.profile),
    );
    registerLinkAppSettingsSyncHandlers(
      router,
      ref,
      notifyPhones: changed(LinkSyncScopes.app),
    );
  }

  void _registerLibraryJobs(LinkHostRouter router) {
    if (_libraryJobs == null) {
      final executor = LinkLibraryExecutor(
        container: ref.container,
        index: () => _index,
      );
      _libraryJobs = LinkLibraryJobsHost(
        isPaired: (deviceId) async => (await _backend.devices()).any(
          (device) => device.deviceId == deviceId && !device.isSubsonicApp,
        ),
        execute: executor.call,
        titleFor: (id) => _index?.songById(id)?.title ?? id,
        notify: (deviceId, job) {
          if (!ref.mounted) return;
          state = state.copyWith(libraryJobs: _libraryJobs!.jobs);
          unawaited(
            _send({
              'type': 'library.job',
              'job': job.toJson(),
            }, deviceId: deviceId),
          );
        },
        onChanged: () async {
          if (!ref.mounted) return;
          await ref.read(downloadHistoryProvider.notifier).reloadFromStorage();
          await ref.read(localLibraryProvider.notifier).reloadFromStorage();
          await exportCatalog();
        },
      );
    }
    _libraryJobs!.register(router);
  }

  LinkTogetherHost _createTogether() => LinkTogetherHost(
    deck: LinkRuntimeTogetherDeck(
      runtime: ref.read(musicPlayerRuntimeProvider),
      refFor: (item) =>
          linkTrackRef(LinkPlayerItem.fromMediaItem(item), index: _index),
    ),
    send: (message, deviceId) => _send(message, deviceId: deviceId),
    // Both play now: this computer shows its own player.
    onStarted: (_) {
      if (ref.mounted) stopFollowingPhone();
    },
    onChanged: () {
      if (ref.mounted) {
        state = state.copyWith(togetherPhone: _together?.deviceId);
      }
    },
  );

  /// Ends Play together from this computer's Devices choices: with
  /// [keepHere] this computer plays on, else the phone does.
  Future<bool> endTogether({required bool keepHere}) async =>
      await _together?.leave(keepHere: keepHere) ?? false;

  /// The name [deviceId] gave when it paired, else its id.
  String deviceName(String deviceId) => _deviceName(deviceId);

  String _deviceName(String deviceId) {
    for (final client in state.clients) {
      if (client.deviceId == deviceId && client.name.isNotEmpty) {
        return client.name;
      }
    }
    for (final device in state.devices) {
      if (device.deviceId == deviceId && device.name.isNotEmpty) {
        return device.name;
      }
    }
    return deviceId;
  }

  /// Whether [deviceId] is a paired phone (not a Subsonic app key); the
  /// paired devices are reloaded once for a phone that just paired.
  Future<bool> _isPairedPhone(String deviceId) async {
    bool known() =>
        state.clients.any((client) => client.deviceId == deviceId) ||
        state.devices.any(
          (device) =>
              device.deviceId == deviceId && device.platform != 'subsonic',
        );
    if (!ref.mounted) return false;
    if (known()) return true;
    await refreshDevices();
    return ref.mounted && known();
  }

  /// Reconciles stored phone songs on reconnect even when the catalog hash
  /// matches. A failed or interrupted scan can leave old Library rows behind.
  Future<void> _refreshPhoneLibrary(String deviceId) async {
    final catalogs = _phoneCatalogs;
    if (catalogs == null || !ref.mounted) return;
    final sourceId = linkPhoneSourceId(deviceId);
    try {
      if (await catalogs.version(sourceId) == null ||
          !ref.mounted ||
          _phoneCatalogs != catalogs ||
          _connectedPhone(sourceId) != deviceId) {
        return;
      }
      await ref.read(linkPhoneLibraryProvider).rescan(sourceId);
    } on Object catch (error) {
      _log.w('Could not refresh the phone songs in Library: $error');
    }
  }

  /// Shows a phone's committed songs: adds its Library source the first
  /// time, then rescans it.
  Future<void> _onPhoneCommit(String deviceId) async {
    final catalogs = _phoneCatalogs;
    if (catalogs == null || !ref.mounted) return;
    state = state.copyWith(
      phoneCatalogRevisions: {
        ...state.phoneCatalogRevisions,
        deviceId: (state.phoneCatalogRevisions[deviceId] ?? 0) + 1,
      },
    );
    final sourceId = linkPhoneSourceId(deviceId);
    final library = ref.read(linkPhoneLibraryProvider);
    try {
      if (!await catalogs.hasLibrarySource(sourceId)) {
        await library.add(sourceId, _deviceName(deviceId));
        await catalogs.markLibrarySource(sourceId);
      }
      if (!ref.mounted) return;
      await library.rescan(sourceId);
    } on Object catch (error) {
      _log.w('Could not show the phone songs in Library: $error');
    }
  }

  /// Removes the songs and Library source of phones no longer in
  /// [devices].
  Future<void> _prunePhones(List<LinkPairedDevice> devices) async {
    final catalogs = _phoneCatalogs;
    if (catalogs == null) return;
    final paired = {
      for (final device in devices) linkPhoneSourceId(device.deviceId),
    };
    for (final sourceId in await catalogs.sourceIds()) {
      if (paired.contains(sourceId) || !ref.mounted) continue;
      try {
        await ref.read(linkPhoneLibraryProvider).remove(sourceId);
        await catalogs.remove(sourceId);
      } on Object catch (error) {
        _log.w('Could not remove an unpaired phone\'s songs: $error');
      }
    }
  }

  void _listenBackend() {
    if (_backendSubscriptions.isNotEmpty) return;
    _backendSubscriptions.addAll([
      _backend.requests.listen((request) => unawaited(_onRequest(request))),
      _backend.messages.listen(_onMessage),
      _backend.clients.listen(_onClients),
      _backend.pairing.listen(_onPairing),
      _backend.pairRequests.listen(_onPairRequest),
    ]);
  }

  void _cancelBackend() {
    for (final subscription in _backendSubscriptions) {
      unawaited(subscription.cancel());
    }
    _backendSubscriptions.clear();
  }

  void _listenApp() {
    _unsubscribeSourceDeletion = SourceDeletionEvents.instance.subscribe((
      source,
    ) async {
      if (linkSharedSongPath(source) != null) _scheduleExport(urgent: true);
    });
    // A phone host downloads nothing for other phones, so it sends no
    // download updates either.
    if (!_phone) {
      final updates = _downloadUpdates = LinkDownloadUpdates(
        items: () => ref.read(linkDownloadItemsProvider),
        send: (message, id) => _send(message, deviceId: id),
      )..keepConnected(state.clients);
      unawaited(updates.publish(snapshotsOnly: true));
      _appSubscriptions.add(
        ref.listen(linkDownloadItemsProvider, (_, _) => _scheduleDownloads()),
      );
    }
    _lyricsTranslations = LinkLyricsTranslations(
      sharing: ref.read(lyricsTranslationSharingProvider),
      send: (message, deviceId) async {
        if (ref.mounted && state.running && state.clients.isNotEmpty) {
          await _send(message, deviceId: deviceId);
        }
      },
      peers: () => ref.mounted
          ? state.clients.map((client) => client.deviceId)
          : const <String>[],
    )..start();
    _lyricsTranslations!.connected();
    _appSubscriptions.addAll([
      ref.listen(linkLibraryRevisionProvider, (_, _) => _scheduleExport()),
      ref.listen(
        settingsProvider.select((s) => (s.autoplay, s.autoMix)),
        (_, _) => _onPlayerChanged(),
      ),
    ]);
    _playerSubscription = _player?.changes.listen((_) => _onPlayerChanged());
    _onPlayerChanged();
    _updateHeartbeat();
  }

  void _cancelApp() {
    _unsubscribeSourceDeletion?.call();
    _unsubscribeSourceDeletion = null;
    _urgentExportScheduled = false;
    _downloadUpdates?.dispose();
    _downloadUpdates = null;
    _lyricsTranslations?.dispose();
    _lyricsTranslations = null;
    for (final subscription in _appSubscriptions) {
      subscription.close();
    }
    _appSubscriptions.clear();
    unawaited(_playerSubscription?.cancel());
    _playerSubscription = null;
    for (final timer in [_exportTimer, _stateTimer, _heartbeat]) {
      timer?.cancel();
    }
    _downloadsTimer?.cancel();
    _exportTimer = _stateTimer = _heartbeat = _downloadsTimer = null;
  }

  /// Answers one forwarded request with its handler's result or error.
  Future<void> _onRequest(LinkRequestEvent event) async {
    if (!ref.mounted) return;
    final serverRun = _serverRun;
    final router = ref.read(linkHostRouterProvider);
    Object? result;
    LinkException? error;
    try {
      result = await router.dispatch(
        LinkRequest(
          requestId: event.requestId,
          op: event.op,
          deviceId: event.deviceId,
          args: event.args,
        ),
      );
      if (event.op == LinkOps.command) {
        final command = LinkCommand.fromJson(event.args);
        if (command?.action == LinkActions.pause &&
            command?.args['continueOnPhone'] == true) {
          _followPhoneAfterHandoff(event.deviceId, serverRun);
        }
      }
    } on LinkException catch (failure) {
      error = failure;
    } on Object catch (failure) {
      error = LinkException('unavailable', failure.toString());
    }
    try {
      await _backend.reply(event.requestId, result: result, error: error);
    } on Object catch (failure) {
      _log.w('Could not answer ${event.op}: $failure');
    }
  }

  void _onMessage(LinkMessageEvent event) {
    if (event.type == LinkMessageTypes.downloadsSubscribe) {
      final updates = _downloadUpdates;
      if (updates?.subscribe(event.deviceId, event.message['deltas']) == true) {
        unawaited(updates!.publish(snapshotsOnly: true));
      }
      return;
    }
    if (state.clients.any((client) => client.deviceId == event.deviceId) &&
        (_lyricsTranslations?.handle(event.message, deviceId: event.deviceId) ??
            false)) {
      return;
    }
    if (_phoneSources?.onMessage(event.deviceId, event.message) ?? false) {
      return;
    }
    if (_transfers?.onMessage(event.deviceId, event.message) ?? false) {
      return;
    }
    if (event.type == LinkQueueControl.clientFeatures) {
      _onPhoneFeatures(event.deviceId, event.message['features']);
      return;
    }
    if (event.type == LinkQueueControl.commandResult) {
      final id = event.message[LinkQueueControl.commandId];
      if (_pendingCommands[id]?.deviceId == event.deviceId) {
        _answerCommand(id as String, LinkCommandResult.fromJson(event.message));
      }
      return;
    }
    if (event.type != LinkMessageTypes.playerState) return;
    final phoneState = LinkPlayerState.fromJson(event.message['state']);
    if (phoneState == null || event.deviceId.isEmpty) return;
    final was = state.phoneStates[event.deviceId];
    state = state.copyWith(
      phoneStates: {...state.phoneStates, event.deviceId: phoneState},
    );
    // A phone starting to play takes over the player screens, as the
    // desktop starting does on the phone, unless the desktop plays or the
    // two play together.
    if (!_localPlaying &&
        _plays(phoneState) &&
        !_plays(was) &&
        state.followedPhone != event.deviceId &&
        _together?.deviceId != event.deviceId) {
      state = state.copyWith(followedPhone: event.deviceId);
    }
  }

  static bool _plays(LinkPlayerState? player) =>
      player != null && player.playing && player.track != null;

  /// How long a command waits for a phone's answer, through a reconnect.
  static const commandTimeout = Duration(seconds: 15);

  /// Commands sent to phones that answer, by id, until answered.
  final _pendingCommands = <String, _PendingCommand>{};

  /// A connected phone told what it does, as it does first on each
  /// connection; the commands it has not answered go again.
  void _onPhoneFeatures(String deviceId, Object? features) {
    if (!state.clients.any((client) => client.deviceId == deviceId)) return;
    state = state.copyWith(
      phoneFeatures: {
        ...state.phoneFeatures,
        deviceId: List.unmodifiable([
          if (features is List)
            for (final feature in features)
              if (feature is String && feature.isNotEmpty) feature,
        ]),
      },
    );
    for (final pending in _pendingCommands.values) {
      if (pending.deviceId == deviceId) {
        unawaited(_send(pending.message, deviceId: deviceId));
      }
    }
  }

  void _answerCommand(String id, LinkCommandResult result) {
    final pending = _pendingCommands.remove(id);
    if (pending == null) return;
    pending.timer?.cancel();
    if (!pending.answer.isCompleted) pending.answer.complete(result);
  }

  void _failCommands() {
    for (final id in [..._pendingCommands.keys]) {
      _answerCommand(
        id,
        const LinkCommandResult.refused(LinkQueueControl.timeout),
      );
    }
  }

  /// Runs [command] on the phone [deviceId] and tells how it went. A phone
  /// that answers gets it with an id, sent again when it reconnects within
  /// [commandTimeout], which it runs once; an older phone tells nothing,
  /// so delivery stands for success.
  Future<LinkCommandResult> runOnPhone(
    String deviceId,
    LinkCommand command,
  ) async {
    if (!state.phoneControlsQueue(deviceId)) {
      return await sendCommand(deviceId, command)
          ? LinkCommandResult.delivered
          : const LinkCommandResult.refused(LinkQueueControl.timeout);
    }
    final id = newLinkCommandId();
    final pending = _pendingCommands[id] = _PendingCommand(deviceId, {
      'type': LinkMessageTypes.command,
      ...command.toJson(),
      LinkQueueControl.commandId: id,
    });
    pending.timer = Timer(
      commandTimeout,
      () => _answerCommand(
        id,
        const LinkCommandResult.refused(LinkQueueControl.timeout),
      ),
    );
    // One the socket did not take goes again once the phone is back.
    unawaited(_send(pending.message, deviceId: deviceId));
    return pending.answer.future;
  }

  /// Whether the desktop's own player played when last heard from.
  bool _localPlaying = false;

  /// One player at a time: the desktop starting pauses the phones that play
  /// and shows its own player again; the desktop stopping, as when a phone
  /// paused it, follows a phone that plays.
  void _onLocalPlaying(bool playing) {
    if (playing == _localPlaying) return;
    _localPlaying = playing;
    _updateHeartbeat();
    // Playing together, both players run and each pause is the session's.
    if (_together?.active ?? false) return;
    if (playing) {
      if (state.followedPhone != null) {
        state = state.copyWith(followedPhone: null);
      }
      for (final MapEntry(key: deviceId, value: phone)
          in state.phoneStates.entries) {
        if (phone.playing) {
          unawaited(
            sendCommand(deviceId, const LinkCommand(LinkActions.pause)),
          );
        }
      }
      return;
    }
    if (state.followedPhone != null) return;
    for (final MapEntry(key: deviceId, value: phone)
        in state.phoneStates.entries) {
      if (_plays(phone)) {
        state = state.copyWith(followedPhone: deviceId);
        return;
      }
    }
  }

  /// Shows the desktop's own player again, as playing one of its songs
  /// does.
  void stopFollowingPhone() {
    if (state.followedPhone != null) {
      state = state.copyWith(followedPhone: null);
    }
  }

  void _followPhoneAfterHandoff(String deviceId, int serverRun) {
    if (!ref.mounted ||
        _serverRun != serverRun ||
        !state.running ||
        !state.clients.any((client) => client.deviceId == deviceId)) {
      return;
    }
    // A handoff can leave both playing flags unchanged. Choose its target
    // explicitly so the UI does not remain on the paused local player.
    if (state.followedPhone != deviceId) {
      state = state.copyWith(followedPhone: deviceId);
    }
  }

  /// [ref], a track a phone plays, as the desktop shows it: its Library
  /// song or the file the phone sent, else the phone's song with its cover.
  Future<PlayableMedia?> phoneTrackMedia(String deviceId, TrackRef ref) async {
    // A station, episode or audiobook file shows as the phone describes it.
    if (!ref.kind.isSong) return null;
    try {
      final media = await _ops?.resolveRef(ref);
      if (media != null) return media;
    } on LinkException {
      // The catalog is not ready; the phone's own details still show.
    }
    final catalogs = _phoneCatalogs;
    if (catalogs == null) return null;
    final sourceId = linkPhoneSourceId(deviceId);
    final song = await catalogs.songForRef(sourceId, ref);
    if (song == null) return null;
    final coverKey = song.coverKey;
    final cover =
        (coverKey == null
            ? null
            : await catalogs.coverPath(sourceId, coverKey)) ??
        song.coverUrl;
    final durationMs = ref.durationMs ?? song.durationMs;
    return PlayableMedia(
      id: 'link:${song.fileId}',
      source: NetworkStorageService.source(sourceId, song.name),
      title: ref.title,
      artist: ref.artist,
      album: ref.album ?? '',
      artUri: cover == null ? null : normalizeArtUri(cover),
      duration: durationMs == null ? null : Duration(milliseconds: durationMs),
      bitDepth: song.bitDepth,
      sampleRate: song.sampleRate,
      bitrate: song.bitRate,
      format: song.suffix,
    );
  }

  void _onClients(List<LinkClientInfo> clients) {
    final ids = {for (final client in clients) client.deviceId};
    final known = {for (final client in state.clients) client.deviceId};
    // A new connection, also one replacing the last, tells its own features.
    final kept = {
      for (final client in clients)
        if (state.clients.any(
          (old) =>
              old.deviceId == client.deviceId &&
              old.connectedMs == client.connectedMs,
        ))
          client.deviceId,
    };
    state = state.copyWith(
      phoneFeatures: {
        for (final entry in state.phoneFeatures.entries)
          if (kept.contains(entry.key)) entry.key: entry.value,
      },
      clients: List.unmodifiable(clients),
      phoneStates: {
        for (final entry in state.phoneStates.entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      },
      phoneCatalogRevisions: {
        for (final entry in state.phoneCatalogRevisions.entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      },
      followedPhone: ids.contains(state.followedPhone)
          ? state.followedPhone
          : null,
    );
    _phoneSources?.keepConnected(ids);
    _transfers?.keepConnected(ids);
    _together?.keepConnected(ids);
    final updates = _downloadUpdates;
    updates?.keepConnected(clients);
    if (updates != null) unawaited(updates.publish(snapshotsOnly: true));
    _updateHeartbeat();
    // A phone that just connected gets the desktop's state right away.
    if (!known.containsAll(ids)) {
      for (final id in ids.difference(known)) {
        _lyricsTranslations?.connected(id);
        unawaited(_refreshPhoneLibrary(id));
      }
      _lastSentState = null;
      _onPlayerChanged();
      _tellCatalog();
    }
    unawaited(refreshDevices());
  }

  /// Sends `catalog.changed` to each connected phone not told of the
  /// catalog the server holds, as when it was offline during the push.
  void _tellCatalog() {
    if (_pushedCatalog?.run != _serverRun) return;
    for (final client in state.clients) {
      if (!_catalogTold.add(client.deviceId)) continue;
      unawaited(
        _send({
          'type': LinkMessageTypes.catalogChanged,
          'songs': ?state.catalogSongs,
        }, deviceId: client.deviceId),
      );
    }
  }

  void _onPairing(LinkPairingEvent event) {
    if (event is LinkPairedEvent) unawaited(refreshDevices());
    if (!_pairingEvents.isClosed) _pairingEvents.add(event);
  }

  void _onPairRequest(LinkPairRequestEvent event) {
    if (!_pairRequests.isClosed) _pairRequests.add(event);
  }

  void _onPlayerChanged() {
    final player = _player;
    final ops = _ops;
    if (player == null || ops == null || !state.running) return;
    final snapshot = player.snapshot();
    ops.observe(snapshot);
    _onLocalPlaying(snapshot.playing);
    if (state.clients.isEmpty) return;
    final next = ops.state();
    final last = _lastSentState;
    if (last != null && !linkPlayerStateChanged(last, next)) return;
    _stateTimer?.cancel();
    _stateTimer = Timer(stateDelay, () => unawaited(_pushState()));
  }

  void _updateHeartbeat() {
    final wanted = state.running && state.clients.isNotEmpty && _localPlaying;
    if (!wanted) {
      _heartbeat?.cancel();
      _heartbeat = null;
    } else {
      _heartbeat ??= Timer.periodic(
        stateInterval,
        (_) => unawaited(_pushState()),
      );
    }
  }

  Future<void> _pushState() async {
    _stateTimer?.cancel();
    _stateTimer = null;
    final ops = _ops;
    if (ops == null || !state.running || state.clients.isEmpty) return;
    final next = ops.state();
    _lastSentState = next;
    await _send({'type': LinkMessageTypes.playerState, 'state': next.toJson()});
  }

  void _scheduleDownloads() {
    if (!state.running || state.clients.isEmpty || _downloadsTimer != null) {
      return;
    }
    // Progress ticks arrive many times a second; one message per window.
    _downloadsTimer = Timer(downloadsDelay, () {
      _downloadsTimer = null;
      if (!ref.mounted || !state.running || state.clients.isEmpty) return;
      final updates = _downloadUpdates;
      if (updates != null) unawaited(updates.publish());
    });
  }

  Future<int> _send(Map<String, dynamic> message, {String? deviceId}) async {
    try {
      return await _backend.send(message, deviceId: deviceId);
    } on Object catch (error) {
      _log.w('Could not send ${message['type']}: $error');
      return 0;
    }
  }

  void _scheduleExport({bool urgent = false}) {
    if (!ref.mounted || !state.running) return;
    // Index updates following a confirmed file deletion must not postpone
    // its short refresh behind the normal Library debounce.
    if (_urgentExportScheduled && (_exportTimer?.isActive ?? false)) return;
    _urgentExportScheduled = urgent;
    _exportTimer?.cancel();
    _exportTimer = Timer(urgent ? deletionExportDelay : exportDelay, () {
      _exportTimer = null;
      _urgentExportScheduled = false;
      unawaited(exportCatalog());
    });
  }

  /// Writes the catalog and hands it to the server; runs on start and after
  /// Library changes. A catalog equal to the one the server has is not
  /// handed again, so phones do not rescan it. A request during an export
  /// runs once it finishes.
  Future<void> exportCatalog() async {
    if (_exporting) {
      _exportAgain = true;
      return;
    }
    final server = state.server;
    if (!ref.mounted || !state.running || server == null) return;
    _exporting = true;
    // Taken before the export reads the Library, which holds their songs.
    final rescan = {..._rescanAfterExport};
    _rescanAfterExport.clear();
    try {
      final export = await ref
          .read(linkCatalogExporterProvider)
          .export(
            includeLocal: ref.read(linkLibraryRevisionProvider).includeLocal,
            serverId: server.serverId,
          );
      if (!ref.mounted || !state.running) return;
      final pushed = (run: _serverRun, digest: export.digest);
      final changed = pushed != _pushedCatalog;
      int? songs;
      if (changed) {
        final connected = {for (final client in state.clients) client.deviceId};
        _pushedCatalog = null;
        songs = await _backend.setCatalog(export.path);
        if (!ref.mounted || !state.running) return;
        _pushedCatalog = pushed;
        _catalogTold
          ..clear()
          ..addAll([
            for (final client in state.clients)
              if (connected.contains(client.deviceId)) client.deviceId,
          ]);
      }
      // The server reads this catalog now, so the covers it does not want
      // can go. The fetch runs in the background.
      if (_webCovers case final webCovers?) {
        unawaited(webCovers.prune(export.webCoverSongs));
        webCovers.fetch(export.webCoverSongs);
      }
      _index = export.index;
      ref.read(linkCatalogIndexProvider.notifier).set(export.index);
      if (changed) {
        state = state.copyWith(catalogSongs: songs);
        // Phones that connected during the push may have missed it.
        _tellCatalog();
      }
      // Phone songs scanned before the index, or saved here by a transfer,
      // leave out the desktop's own.
      final library = ref.read(linkPhoneLibraryProvider);
      for (final sourceId in {...?_phoneSources?.takeUnindexed(), ...rescan}) {
        unawaited(
          library.rescan(sourceId).catchError((Object error) {
            _log.w('Could not rescan phone songs: $error');
          }),
        );
      }
      // Song ids in the player state may have changed.
      if (changed) _lastSentState = null;
      _onPlayerChanged();
    } on Object catch (error, stack) {
      _log.e('Could not export the Mornye Link catalog', error, stack);
      _rescanAfterExport.addAll(rescan);
    } finally {
      _exporting = false;
      if (_exportAgain && ref.mounted) {
        _exportAgain = false;
        unawaited(exportCatalog());
      }
    }
  }

  /// Reloads the paired devices; this works while the server is stopped.
  Future<void> refreshDevices() async {
    try {
      final devices = await _backend.devices();
      if (!ref.mounted) return;
      state = state.copyWith(devices: devices);
      unawaited(_prunePhones(devices));
    } on Object catch (error) {
      _log.w('Could not list paired devices: $error');
    }
  }

  /// Opens a pairing window.
  Future<LinkPairingWindow> beginPairing() => _backend.beginPairing();

  Future<void> endPairing() async {
    try {
      await _backend.endPairing();
    } on Object catch (error) {
      _log.w('Could not end pairing: $error');
    }
  }

  /// Removes a device's key; it has to pair again.
  Future<void> revoke(String deviceId) async {
    await _backend.revoke(deviceId);
    if (!ref.mounted) return;
    state = state.copyWith(
      devices: [
        for (final device in state.devices)
          if (device.deviceId != deviceId) device,
      ],
    );
    unawaited(refreshDevices());
  }

  /// Mints a key for a third-party Subsonic app called [name].
  Future<LinkAppKey> createAppKey(String name) async {
    final key = await _backend.createKey(name.trim());
    unawaited(refreshDevices());
    return key;
  }

  /// Sends a player [command] to the phone [deviceId]; returns whether it
  /// was delivered.
  Future<bool> sendCommand(String deviceId, LinkCommand command) async =>
      await _send({
        'type': LinkMessageTypes.command,
        ...command.toJson(),
      }, deviceId: deviceId) >
      0;

  /// The most songs one `queue_add` carries; a larger choice goes in parts.
  static const phoneQueueChunk = 200;

  /// Adds the songs of [items] to the queue of the phone [deviceId], after
  /// its current song when [playNext], as its own Play next and Add to queue
  /// do; songs only this computer has stream from it. Tells how many went,
  /// the songs not found there, and why none went.
  Future<({int added, List<PlayableMedia> missing, String? reason})>
  addToPhoneQueue(
    String deviceId,
    List<PlayableMedia> items, {
    required bool playNext,
  }) async {
    final songs = [
      for (final item in items)
        if (item.kind.isSong) item,
    ];
    if (songs.isEmpty) {
      return (added: 0, missing: songs, reason: LinkQueueControl.unavailable);
    }
    if (!state.phoneControlsQueue(deviceId)) {
      return (added: 0, missing: songs, reason: LinkQueueControl.unknown);
    }
    final index = _index;
    final parts = [
      for (var start = 0; start < songs.length; start += phoneQueueChunk)
        songs.sublist(start, math.min(start + phoneQueueChunk, songs.length)),
    ];
    var added = 0;
    final missing = <PlayableMedia>[];
    String? reason;
    // Each Play next part goes right after the current song: last part first.
    for (final part in playNext ? parts.reversed : parts) {
      final result = await runOnPhone(
        deviceId,
        LinkCommand(LinkQueueControl.enqueue, {
          'queue': [
            for (final song in part)
              linkTrackRef(
                LinkPlayerItem.fromMediaItem(song.toMediaItem()),
                index: index,
              ).toJson(),
          ],
          'next': playNext,
        }),
      );
      added += result.added ?? 0;
      missing.addAll([
        for (final i in result.missing)
          if (i >= 0 && i < part.length) part[i],
      ]);
      if (!result.ok) {
        reason ??= result.reason;
        // Without an answer the rest would wait as long; stop there.
        if (result.reason != LinkQueueControl.unavailable) break;
      }
    }
    return (added: added, missing: missing, reason: added > 0 ? null : reason);
  }

  /// Asks the phone [deviceId] to open [url].
  Future<bool> openOnPhone(String deviceId, String url) async =>
      await _send({
        'type': LinkMessageTypes.open,
        'url': url.trim(),
      }, deviceId: deviceId) >
      0;

  /// Whether the desktop has a current song to continue on a phone; a
  /// station, episode or audiobook file is none.
  bool hasCurrentTrack() => _player?.snapshot().current?.kind.isSong ?? false;

  /// Selects an already playing or paused phone without restarting it.
  bool followPhone(String deviceId) {
    _followPhoneAfterHandoff(deviceId, _serverRun);
    return ref.mounted && state.followedPhone == deviceId;
  }

  /// The phone prepares its current queue on this computer, including files
  /// it needs to send first. Keep its player visible until ours starts.
  Future<bool> continueOnComputer() async {
    final deviceId = state.followedPhone;
    if (deviceId == null || !state.running) return false;
    // A station, episode or audiobook file stays on the phone.
    if (!(state.phoneStates[deviceId]?.track?.kind.isSong ?? false)) {
      stopFollowingPhone();
      return true;
    }
    return sendCommand(deviceId, const LinkCommand(LinkActions.playOnDesktop));
  }

  void cancelLibraryJob(String deviceId, String id) =>
      _libraryJobs?.cancel(deviceId, id);

  /// Hands the desktop queue around the current song, at its position, to
  /// the phone [deviceId] and pauses the desktop once the phone has it.
  Future<bool> continueOnPhone(String deviceId) async {
    final ops = _ops;
    final player = _player;
    if (ops == null ||
        player == null ||
        !state.running ||
        !state.clients.any((client) => client.deviceId == deviceId)) {
      return false;
    }
    final serverRun = _serverRun;
    final current = ops.state();
    if (current.track?.kind.isSong != true || current.index < 0) return false;
    final position = current.positionAt(DateTime.now().millisecondsSinceEpoch);
    // A phone that answers says whether it found any of the songs.
    final delivered = (await runOnPhone(
      deviceId,
      LinkCommand(LinkActions.playQueue, {
        ...linkHandoffArgs(current, playing: true),
        'positionMs': position,
      }),
    )).ok;
    if (delivered) {
      if (!ref.mounted || _serverRun != serverRun || !state.running) {
        return false;
      }
      await player.pause();
      _followPhoneAfterHandoff(deviceId, serverRun);
    }
    return delivered;
  }

  /// "Send to (phone)": offers the desktop's own songs of [items] to the
  /// connected phone [deviceId]; returns the transfers started, none when
  /// no song can be sent.
  Future<List<LinkTransfer>> sendToPhone(
    String deviceId,
    List<UnifiedLibraryItem> items,
  ) async {
    final transfers = _transfers;
    final index = _index;
    if (transfers == null ||
        index == null ||
        !state.clients.any((client) => client.deviceId == deviceId)) {
      return const [];
    }
    final songs = await linkOutgoingSongs(items, index);
    if (songs.isEmpty || !ref.mounted) return const [];
    return transfers.send(deviceId, songs);
  }

  /// "Save to this computer": copies the songs of [items] that a connected
  /// phone has into the download folder; returns the transfers started.
  Future<List<LinkTransfer>> saveToComputer(
    List<UnifiedLibraryItem> items,
  ) async {
    final transfers = _transfers;
    final catalogs = _phoneCatalogs;
    if (transfers == null || catalogs == null) return const [];
    final started = <LinkTransfer>[];
    for (final MapEntry(key: sourceId, value: chosen) in linkPhoneSongsOf(
      items,
    ).entries) {
      final deviceId = _connectedPhone(sourceId);
      if (deviceId == null) continue;
      final songs = await linkIncomingSongs(catalogs, sourceId, chosen);
      if (!ref.mounted) break;
      started.addAll(transfers.receive(deviceId, songs));
    }
    return started;
  }

  void _dispose() {
    _failCommands();
    _together?.dispose();
    _unwatchPhone();
    _libraryJobs?.close();
    _cancelApp();
    _cancelBackend();
    _transfers?.close();
    _webCovers?.stop();
    unawaited(_webCoversAdded?.cancel());
    final phoneSources = _phoneSources;
    if (phoneSources != null) {
      phoneSources.close();
      final storage = NetworkStorageService.instance;
      if (identical(storage.virtualSources, phoneSources)) {
        storage.virtualSources = null;
      }
    }
    unawaited(_pairingEvents.close());
    unawaited(_pairRequests.close());
    unawaited(_arriving?.close());
    if (_serverStarted) {
      _serverStarted = false;
      unawaited(
        _backend.stop().catchError((Object error) {
          _log.w('Could not stop Mornye Link: $error');
        }),
      );
    }
  }
}

/// A command sent to a phone that answers, waiting for that answer.
class _PendingCommand {
  _PendingCommand(this.deviceId, this.message);

  final String deviceId;
  final Map<String, dynamic> message;
  final answer = Completer<LinkCommandResult>();
  Timer? timer;
}

/// The desktop Mornye Link host. It lives for the app's lifetime; the app
/// root reads it on desktop so the server starts when the owner turned it
/// on.
final linkDesktopHostProvider =
    NotifierProvider<LinkDesktopHost, LinkDesktopHostState>(
      LinkDesktopHost.new,
    );

/// Whether the player bar shows the Devices control: the server runs and a
/// phone is connected or file changes remain available to review.
final linkDevicesAvailableProvider = Provider<bool>(
  (ref) => ref.watch(
    linkDesktopHostProvider.select(
      (state) =>
          state.running &&
          (state.clients.isNotEmpty || state.libraryJobs.isNotEmpty),
    ),
  ),
);
