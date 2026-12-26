import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/supported_locales.dart';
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
import 'package:mornye/services/link/desktop/link_host_devices.dart';
import 'package:mornye/services/link/desktop/link_host_files.dart';
import 'package:mornye/services/link/desktop/link_phone_catalogs.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_phone_host_lifetime.dart';
import 'package:mornye/services/link/desktop/link_phone_library.dart';
import 'package:mornye/services/link/desktop/link_phone_sources.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/desktop/link_transfer_songs.dart';
import 'package:mornye/services/link/desktop/link_web_covers.dart';
import 'package:mornye/services/link/features/link_handoff.dart'
    show linkSameTrack;
import 'package:mornye/services/link/features/link_library_lookup.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_lyrics_translations.dart';
import 'package:mornye/services/link/link_permissions.dart';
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

/// Only a sharing Android phone requests the connected-device service.
final linkPhoneHostServiceProvider = Provider<AndroidLinkHostService?>((ref) {
  if (!Platform.isAndroid) return null;
  final locale = ref.watch(
    settingsProvider.select((settings) => settings.locale),
  );
  final strings = appLocalizationsFor(locale);
  return AndroidLinkHostService(strings.linkPhoneHostActive);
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

/// The host's clock for moves between devices, in milliseconds; tests give
/// it fake time.
final linkHostClockProvider = Provider<int Function()>(
  (ref) =>
      () => DateTime.now().millisecondsSinceEpoch,
);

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
    this.chosenPhone,
    this.pickWaiting = false,
    this.movingTo,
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
  /// Continue on phone. Null while the desktop shows its own player. It
  /// stays on a [chosenPhone] that is away.
  final String? followedPhone;

  /// The phone picked in the Devices choices, by paired id. While set, songs
  /// played or queued here go to it and this computer stays silent, also
  /// while it is away. Following a phone that started by itself leaves it
  /// null, and a pick here then plays here.
  final String? chosenPhone;

  /// A pick that could not reach [chosenPhone] waits for Try again or Play
  /// here.
  final bool pickWaiting;

  /// The device playback moves to while that move waits for it to start.
  final String? movingTo;

  /// Whether [chosenPhone] has no connection now.
  bool get chosenPhoneAway {
    final chosen = chosenPhone;
    return chosen != null &&
        !clients.any((client) => client.deviceId == chosen);
  }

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

  /// Whether the phone [deviceId] may be chosen or followed here: it needs
  /// this device's `player`. One not in the paired list counts as allowed.
  bool mayPlayOn(String deviceId) =>
      devices
          .where((device) => device.deviceId == deviceId)
          .firstOrNull
          ?.allows(LinkPermission.player) ??
      true;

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
    Object? chosenPhone = _keep,
    bool? pickWaiting,
    Object? movingTo = _keep,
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
    chosenPhone: identical(chosenPhone, _keep)
        ? this.chosenPhone
        : chosenPhone as String?,
    pickWaiting: pickWaiting ?? this.pickWaiting,
    movingTo: identical(movingTo, _keep) ? this.movingTo : movingTo as String?,
  );
}

/// Runs the Mornye Link server on desktop: keeps its settings, starts and
/// stops it, exports the catalog, answers forwarded requests through
/// [linkHostRouterProvider] and pushes the desktop player to phones.
///
/// On a phone the same host shares the phone while enabled and allowed by
/// [LinkPhoneHostLifetime]. It leaves out what only a computer does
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
  final _refusals = StreamController<LinkDeviceRefusal>.broadcast();

  /// The last of the permission changes, which run one after another.
  Future<void> _permissionChange = Future.value();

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

  /// Counts the device changes shown, so a list read before one is dropped.
  int _deviceChanges = 0;

  /// The digest of the catalog the server of [_serverRun] read last.
  ({int run, String digest})? _pushedCatalog;

  /// Activity, playback and background service while sharing on a phone.
  LinkPhoneHostLifetime? _lifetime;
  AppLifecycleListener? _lifecycle;
  ProviderSubscription<bool>? _playing;
  bool _phonePartsInstalled = false;

  /// Whether this host shares a phone rather than a computer.
  bool get _phone => !isDesktopPlatform;

  String get _enabledKey =>
      _phone ? linkPhoneHostEnabledKey : linkDesktopEnabledKey;

  String get _nameKey => _phone ? linkPhoneHostNameKey : linkDesktopNameKey;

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
    final platform = ref.read(linkPhoneHostIdentityProvider).platform;
    final lifetime = _lifetime = LinkPhoneHostLifetime(
      foreground:
          lifecycle != AppLifecycleState.paused &&
          lifecycle != AppLifecycleState.hidden &&
          lifecycle != AppLifecycleState.detached,
      playing: ref.read(playbackPlayingProvider),
      service: platform == 'android'
          ? ref.read(linkPhoneHostServiceProvider)
          : null,
      // iOS suspends a silent app within seconds and may take its listening
      // socket, so it stops at once instead of serving from a dead socket.
      grace: platform == 'ios' ? Duration.zero : const Duration(seconds: 10),
      onChanged: (allowed, reason) {
        if (!ref.mounted || !state.enabled) return;
        if (allowed) {
          unawaited(_queue(_start));
        } else {
          unawaited(
            _queue(() async {
              // A foreground promotion or resume can overtake a slow start.
              if (ref.mounted && !_mayRun) await _stop(reason: reason);
            }),
          );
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
      withheld: (sourceId) =>
          ref.mounted &&
          state.devices.any(
            (device) =>
                !device.allows(LinkPermission.transfers) &&
                linkPhoneSourceId(device.deviceId) == sourceId,
          ),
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
      withheld: (deviceId) =>
          ref.mounted &&
          state.devices.any(
            (device) =>
                device.deviceId == deviceId &&
                !device.allows(LinkPermission.transfers),
          ),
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

  /// What a paired phone's owner did not allow this computer, as the phone
  /// said it.
  Stream<LinkDeviceRefusal> refusals() => _refusals.stream;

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
    if (!ref.mounted || state.enabled != enabled) return;
    if (_phone) {
      if (enabled) {
        _watchPhone();
        await _askLocalNetwork();
      } else {
        _unwatchPhone();
      }
    }
    if (!ref.mounted || state.enabled != enabled) return;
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
      _lifetime?.hosting = true;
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
            ? const [
                LinkQueueControl.hostRemoveMany,
                ...LinkTransferFeatures.all,
                LinkHostFeatures.connectDevices,
              ]
            : const [
                ...LinkHostFeatures.all,
                LinkHostFeatures.pairCompare,
                LinkQueueControl.hostRemoveMany,
                ...LinkTransferFeatures.all,
                LinkHostFeatures.connectDevices,
              ],
      );
      if (!ref.mounted) {
        // Disposal while start was pending could not stop this server yet.
        await _backend.stop();
        return;
      }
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
      _lifetime?.hosting = false;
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
    _lifetime?.hosting = false;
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
      chosenPhone: null,
      pickWaiting: false,
    );
    _waitingPicks.clear();
    _pickRun++;
    _tail = null;
    _failCommands();
    _gaveUp.clear();
    _devicesTimer?.cancel();
    _devicesTimer = null;
    _devicesListeners.clear();
    _devicesTold.clear();
    _phoneGrants.clear();
    _announcedOn.clear();
    _playedMs.clear();
    _soundedLast = _movedTo = _startedOn = null;
    _owedPauses.clear();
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
    router
      ..register(LinkOps.devices, _devicesOp)
      ..register(LinkOps.transfer, _transferOp);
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
        mayChange: (deviceId) async => (await _backend.devices()).any(
          (device) =>
              device.deviceId == deviceId &&
              !device.isSubsonicApp &&
              device.allows(LinkPermission.files),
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
        _devicesChanged();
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
  /// [devices]. A phone that may not copy songs keeps them, hidden by
  /// `linkSourcePresenceProvider`.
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
      final request = LinkRequest(
        requestId: event.requestId,
        op: event.op,
        deviceId: event.deviceId,
        args: event.args,
      );
      // One naming another device never runs here.
      final target = _targetOf(request);
      result = target == null
          ? await router.dispatch(request)
          : await _routed(request, target);
      if (event.op == LinkOps.command) {
        final command = LinkCommand.fromJson(event.args);
        if (command?.action == LinkActions.pause &&
            command?.args['continueOnPhone'] == true) {
          if (target == null) {
            _followPhoneAfterHandoff(event.deviceId, serverRun);
          } else {
            _moved(from: target, to: event.deviceId);
          }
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
    if (LinkDeviceRefusal.fromMessage(event.deviceId, event.message)
        case final refusal?) {
      if (!_refusals.isClosed) _refusals.add(refusal);
      if (event.type == LinkPermissionMessages.refused) return;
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
      _onPhoneFeatures(
        event.deviceId,
        event.message['features'],
        event.message[LinkQueueControl.allows],
      );
      return;
    }
    if (event.type == LinkQueueControl.commandResult) {
      final id = event.message[LinkQueueControl.commandId];
      if (id is! String) return;
      final result = LinkCommandResult.fromJson(event.message);
      if (_pendingCommands[id]?.deviceId == event.deviceId) {
        _answerCommand(id, result);
      } else if (_gaveUp[id]?.deviceId == event.deviceId) {
        _gaveUp.remove(id)!.late(result);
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
    if (_plays(phoneState) && !_plays(was)) _soundedLast = event.deviceId;
    if (_plays(phoneState) || _plays(was)) _playedMs[event.deviceId] = _now();
    _payOwedPause(event.deviceId, phoneState);
    _devicesChanged();
    // A phone starting to play takes over the player screens, as the
    // desktop starting does on the phone, unless the desktop plays, the two
    // play together, the person chose a phone or this one lacks `player`.
    if (!_localPlaying &&
        _plays(phoneState) &&
        !_plays(was) &&
        state.followedPhone != event.deviceId &&
        state.chosenPhone == null &&
        _together?.deviceId != event.deviceId &&
        state.mayPlayOn(event.deviceId)) {
      state = state.copyWith(followedPhone: event.deviceId);
    }
  }

  static bool _plays(LinkPlayerState? player) =>
      player != null && player.playing && player.track != null;

  /// How long a command waits for a phone's answer, through a reconnect.
  static const commandTimeout = Duration(seconds: 15);

  /// Commands sent to phones that answer, by id, until answered.
  final _pendingCommands = <String, _PendingCommand>{};

  /// Commands given up on that may still be answered, by id, with what a
  /// late answer does.
  final _gaveUp =
      <
        String,
        ({String deviceId, void Function(LinkCommandResult result) late})
      >{};
  static const _gaveUpKept = 64;

  /// The connection each phone last told its features on, by `connectedMs`.
  final _announcedOn = <String, int>{};

  /// A connected phone told what it does, as it does first on each
  /// connection; on a new one the commands it has not answered go again.
  void _onPhoneFeatures(String deviceId, Object? features, Object? allows) {
    final client = state.clients
        .where((client) => client.deviceId == deviceId)
        .firstOrNull;
    if (client == null) return;
    final again = _announcedOn[deviceId] == client.connectedMs;
    _announcedOn[deviceId] = client.connectedMs;
    // A phone that does not say (before 5.5.6) grants nothing here.
    if (allows is List) {
      _phoneGrants[deviceId] = {
        for (final name in allows)
          if (name is String) name,
      };
    } else {
      _phoneGrants.remove(deviceId);
    }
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
    if (!again) {
      for (final pending in _pendingCommands.values) {
        if (pending.deviceId == deviceId) {
          unawaited(_send(pending.message, deviceId: deviceId));
        }
      }
      _resumeTail(deviceId);
    }
    _devicesChanged();
  }

  void _answerCommand(String id, LinkCommandResult result) {
    final pending = _pendingCommands.remove(id);
    if (pending == null) return;
    pending.timer?.cancel();
    if (!pending.answer.isCompleted) pending.answer.complete(result);
  }

  /// Stops waiting for the command [id]: it counts as not answered, and an
  /// answer that still comes goes to its late handler.
  void _giveUp(String id) {
    final pending = _pendingCommands[id];
    if (pending == null) return;
    if (pending.late case final late?) {
      _gaveUp[id] = (deviceId: pending.deviceId, late: late);
      while (_gaveUp.length > _gaveUpKept) {
        _gaveUp.remove(_gaveUp.keys.first);
      }
    }
    _answerCommand(
      id,
      const LinkCommandResult.refused(LinkQueueControl.timeout),
    );
  }

  /// Gives up the commands waiting for [deviceId], or for every phone, so
  /// none goes again on a reconnect.
  void _failCommands([String? deviceId]) {
    final ids = [
      for (final MapEntry(:key, :value) in _pendingCommands.entries)
        if (deviceId == null || value.deviceId == deviceId) key,
    ];
    ids.forEach(_giveUp);
  }

  /// Runs [command] on the phone [deviceId] and tells how it went. A phone
  /// that answers gets it with an id, [id] to send one again, which it runs
  /// once; it goes again when the phone reconnects within [commandTimeout].
  /// [late] gets an answer that comes after that. An older phone tells
  /// nothing, so delivery stands for success.
  Future<LinkCommandResult> runOnPhone(
    String deviceId,
    LinkCommand command, {
    String? id,
    void Function(LinkCommandResult result)? late,
  }) async {
    if (!state.clients.any((client) => client.deviceId == deviceId)) {
      return const LinkCommandResult.refused(LinkQueueControl.timeout);
    }
    if (!state.phoneControlsQueue(deviceId)) {
      return await sendCommand(deviceId, command)
          ? LinkCommandResult.delivered
          : const LinkCommandResult.refused(LinkQueueControl.timeout);
    }
    final commandId = id ?? newLinkCommandId();
    _gaveUp.remove(commandId);
    final pending = _pendingCommands[commandId] ??= _PendingCommand(deviceId, {
      'type': LinkMessageTypes.command,
      ...command.toJson(),
      LinkQueueControl.commandId: commandId,
    }, late: late);
    pending.timer ??= Timer(commandTimeout, () => _giveUp(commandId));
    // One the socket did not take goes again once the phone is back.
    unawaited(_send(pending.message, deviceId: deviceId));
    return pending.answer.future;
  }

  /// Clients that read `GET devices` on their current connection, by that
  /// connection's `connectedMs`: only they get `devices` pushes.
  final _devicesListeners = <String, int>{};

  /// What each listener was told last, without positions.
  final _devicesTold = <String, String>{};
  Timer? _devicesTimer;

  /// The device that started playing last: a phone's id, or [_hostMark].
  String? _soundedLast;
  static const _hostMark = '#host';

  /// The device a move just reached, and when; the list shows it as the
  /// one that sounds for [_movedGraceMs] or until another starts.
  String? _movedTo;
  int _movedMs = 0;
  static const _movedGraceMs = 5000;

  /// This host in the `devices` list and as a `target`: its server id.
  String get _hostId => state.server?.serverId ?? '';

  /// The permission names each phone itself grants this host, as its
  /// `client.features` said on its current connection.
  final _phoneGrants = <String, Set<String>>{};

  /// Whether the phone [deviceId] lets this host control its player: its
  /// own choice, which this host's [LinkDesktopHostState.mayPlayOn] is not.
  bool _phoneLetsPlay(String deviceId) =>
      _phoneLets(deviceId, LinkPermission.player);

  bool _phoneLets(String deviceId, LinkPermission permission) =>
      _phoneGrants[deviceId]?.contains(permission.wire) ?? false;

  /// Whether the phone [deviceId] lets [requester], another phone, reach
  /// its music through this host; this host's own choices need only player.
  bool _phoneLetsReach(String requester, String deviceId) =>
      _phoneLetsPlay(deviceId) &&
      (requester == _hostId ||
          requester == deviceId ||
          _phoneLets(deviceId, LinkPermission.relay));

  int _now() => ref.read(linkHostClockProvider)();

  /// When each device was last heard playing, by host time: a phone's id
  /// or [_hostMark].
  final _playedMs = <String, int>{};

  /// How long after a device stopped a move still takes its song from it.
  static const moveSourceRecent = Duration(minutes: 5);

  bool _connected(String deviceId) =>
      state.clients.any((client) => client.deviceId == deviceId);

  /// The device that sounds, else the one that sounded last while it still
  /// holds a song; this host while it plays together with a phone.
  String? activeDevice() {
    final host = _hostId;
    if (_together?.active ?? false) return host;
    // A device that just took playback, until its own state says so.
    final moved = _movedTo;
    if (moved != null &&
        moved == _soundedLast &&
        _now() - _movedMs < _movedGraceMs &&
        (moved == _hostMark || _connected(moved))) {
      return moved == _hostMark ? host : moved;
    }
    if (_localPlaying) return host;
    bool plays(String id) => _connected(id) && _plays(state.phoneStates[id]);
    final last = _soundedLast;
    if (last != null && last != _hostMark && plays(last)) return last;
    for (final id in state.phoneStates.keys) {
      if (plays(id)) return id;
    }
    if (last != null &&
        last != _hostMark &&
        _connected(last) &&
        state.phoneStates[last]?.track != null) {
      return last;
    }
    return _ops?.state().track != null ? host : null;
  }

  /// Whether [requester] may move playback to [deviceId] ([whyNotFor]).
  bool canPlayFor(String requester, String deviceId) =>
      whyNotFor(requester, deviceId) == null;

  /// Why [requester] may not move playback to [deviceId], a [LinkDeviceWhy]
  /// value; null when it may.
  String? whyNotFor(String requester, String deviceId) {
    if (deviceId == requester) return null;
    final together = (_together?.active ?? false) ? _together?.deviceId : null;
    if (deviceId == _hostId) {
      return together == null || together == requester
          ? null
          : LinkDeviceWhy.together;
    }
    if (together != null) return LinkDeviceWhy.together;
    if (!_connected(deviceId) || !state.phoneControlsQueue(deviceId)) {
      return LinkDeviceWhy.update;
    }
    if (!state.mayPlayOn(deviceId)) return LinkDeviceWhy.offHere;
    if (!_phoneLetsReach(requester, deviceId)) return LinkDeviceWhy.notAllowed;
    return null;
  }

  /// Whether [requester]'s list shows [deviceId] playing or active: only a
  /// phone that lets it reach its music.
  bool _showsPlaying(String requester, String deviceId) =>
      deviceId == requester ||
      deviceId == _hostId ||
      requester == _hostId ||
      _phoneLetsReach(requester, deviceId);

  /// The phone whose playback choosing another device in this host's own
  /// Devices choices moves: a connected phone that sounds and lets this
  /// host control its player. Null while this host plays or nothing does.
  String? movableSource() {
    final active = activeDevice();
    if (active == null || active == _hostId) return null;
    if (!_plays(state.phoneStates[active])) return null;
    return state.mayPlayOn(active) && _phoneLetsPlay(active) ? active : null;
  }

  /// [whyNotFor] this host's own Devices choices.
  String? whyNotHere(String deviceId) => whyNotFor(_hostId, deviceId);

  /// The `devices` list as [requester] sees it: itself, this host, then the
  /// other clients, each phone's playing shown only if it lets [requester].
  Map<String, dynamic> devicesFor(String requester) {
    final host = _hostId;
    final hostState = _ops?.state();
    final current = requester == host || _phoneGrants.containsKey(requester);
    LinkHostDevice phone(String id, String name, String platform) {
      final player = state.phoneStates[id];
      final why = whyNotFor(requester, id);
      return LinkHostDevice(
        id: id,
        name: name,
        kind: linkHostDeviceKind(platform),
        canPlay: why == null,
        why: why,
        self: id == requester,
        state: player == null || !_showsPlaying(requester, id)
            ? null
            : id == requester
            ? linkHostDeviceState(player)
            : linkHostDeviceBusy(player),
      );
    }

    final self = state.clients
        .where((client) => client.deviceId == requester)
        .firstOrNull;
    final active = activeDevice();
    return linkHostDevicesPayload(
      hostId: host,
      activeId:
          active != null &&
              (active == requester ||
                  active == host ||
                  (current && _showsPlaying(requester, active)))
          ? active
          : null,
      devices: [
        phone(
          requester,
          (self?.name.isNotEmpty ?? false)
              ? self!.name
              : _deviceName(requester),
          self?.platform ?? '',
        ),
        LinkHostDevice(
          id: host,
          name: state.name,
          kind: _phone
              ? LinkHostDeviceKinds.phone
              : LinkHostDeviceKinds.computer,
          canPlay: canPlayFor(requester, host),
          why: whyNotFor(requester, host),
          state: hostState == null ? null : linkHostDeviceState(hostState),
        ),
        for (final client in state.clients)
          if (current && client.deviceId != requester)
            phone(
              client.deviceId,
              client.name.isEmpty ? _deviceName(client.deviceId) : client.name,
              client.platform,
            ),
      ],
    );
  }

  /// `GET devices`: the list as the requester sees it. Its connection then
  /// hears of each change.
  Future<Object?> _devicesOp(LinkRequest request) async {
    final payload = devicesFor(request.deviceId);
    final client = state.clients
        .where((client) => client.deviceId == request.deviceId)
        .firstOrNull;
    if (client != null) {
      _devicesListeners[client.deviceId] = client.connectedMs;
      _devicesTold[client.deviceId] = linkHostDevicesSignature(payload);
    }
    return payload;
  }

  /// Sends each listener its list shortly, when it changed for it.
  void _devicesChanged() {
    if (_devicesListeners.isEmpty || _devicesTimer != null) return;
    _devicesTimer = Timer(stateDelay, _pushDevices);
  }

  void _pushDevices() {
    _devicesTimer = null;
    if (!ref.mounted || !state.running) return;
    for (final id in [..._devicesListeners.keys]) {
      final payload = devicesFor(id);
      final signature = linkHostDevicesSignature(payload);
      if (_devicesTold[id] == signature) continue;
      _devicesTold[id] = signature;
      unawaited(
        _send({'type': LinkMessageTypes.devices, ...payload}, deviceId: id),
      );
    }
  }

  /// The device other than this host that [request] names in `target`, or
  /// null. Subsonic methods, `devices` and `transfer` read it themselves.
  String? _targetOf(LinkRequest request) {
    final op = request.op;
    final target = request.args['target'];
    if (target == null ||
        op.startsWith(LinkOps.subsonicPrefix) ||
        op == LinkOps.devices ||
        op == LinkOps.transfer) {
      return null;
    }
    if (target is! String || target.isEmpty) {
      throw const LinkException(
        LinkDeviceErrors.unsupported,
        'Unreadable target',
      );
    }
    return target == _hostId ? null : target;
  }

  /// The commands another device may relay to a phone through this host.
  static const _relayedActions = {
    LinkActions.play,
    LinkActions.pause,
    LinkActions.toggle,
    LinkActions.next,
    LinkActions.previous,
    LinkActions.seek,
    LinkActions.volume,
    LinkActions.shuffle,
    LinkActions.repeat,
    LinkActions.autoplay,
    LinkActions.autoMix,
  };

  /// [request] for [target], another device: relayed to it as that phone's
  /// own command, or refused. Nothing of it runs on this host.
  Future<Object?> _routed(LinkRequest request, String target) async {
    final name = _deviceName(target);
    // Phones before 5.5.6 never name one; one that does must say its own.
    if (target == request.deviceId ||
        !_phoneGrants.containsKey(request.deviceId)) {
      throw const LinkException(
        LinkDeviceErrors.unsupported,
        'This device cannot reach another one here',
      );
    }
    if (!_connected(target)) {
      throw LinkException(LinkDeviceErrors.away, '$name is not connected');
    }
    // Any request, also a plain command, needs the target's own leave.
    switch (whyNotFor(request.deviceId, target)) {
      case LinkDeviceWhy.notAllowed:
        throw _notLetting(target);
      case final String why:
        throw LinkException(
          LinkDeviceErrors.cannotPlay,
          '$name cannot be reached from here ($why)',
        );
      case null:
    }
    final args = request.args;
    switch (request.op) {
      case LinkOps.command:
        final command = LinkCommand.fromJson(args);
        // Its queue is not the requester's to change: player controls only.
        if (command == null || !_relayedActions.contains(command.action)) {
          throw LinkException(
            LinkDeviceErrors.unsupported,
            'This cannot go to $name from here',
          );
        }
        final result = await runOnPhone(target, command);
        if (!result.ok) throw _refusal(target, result);
        return const {'ok': true};
      case LinkOps.handoffCurrent:
        final player = state.phoneStates[target];
        if (player == null || player.track == null) {
          throw LinkException(LinkDeviceErrors.nothing, '$name plays nothing');
        }
        return {
          ...linkHandoffArgs(player),
          'positionMs': player.positionAt(_now()),
        };
      case LinkOps.handoffPlay:
        return _playOn(request.deviceId, target, args);
      case LinkOps.queueAdd:
        final queue = args['queue'];
        if (queue is! List) {
          throw const LinkException(LinkDeviceErrors.unsupported, 'No queue');
        }
        // One part, as the computer sends them; an empty queue only fills.
        final result = await runOnPhone(
          target,
          LinkCommand(LinkQueueControl.enqueue, {
            'queue': queue.take(phoneQueueChunk).toList(),
            'next': args['next'] == true,
            LinkQueueControl.relayed: true,
          }),
        );
        if (result.ok) return {'resolved': result.added ?? 0};
        if (result.reason == LinkQueueControl.unavailable) {
          return const {'resolved': 0};
        }
        throw _refusal(target, result);
    }
    throw LinkException(
      LinkDeviceErrors.unsupported,
      'This cannot go to $name from here',
    );
  }

  /// `handoff/play` for [target]: the requester's songs there as a
  /// `play_queue`, then the requester paused. A `check` asks for no files.
  Future<Map<String, dynamic>> _playOn(
    String requester,
    String target,
    Map<String, dynamic> args,
  ) async {
    if (args['check'] == true) {
      return const {'resolved': 0, 'missing': <int>[]};
    }
    final queue = args['queue'];
    if (queue is! List) {
      throw const LinkException(LinkDeviceErrors.unsupported, 'No queue');
    }
    final index = args['index'] is num ? (args['index'] as num).toInt() : 0;
    final window = linkQueueWindow(queue.length, index, max: phoneQueueChunk);
    final playing = args['playing'] != false;
    final command = LinkCommand(LinkActions.playQueue, {
      'queue': queue.sublist(window.start, window.end),
      'index': index - window.start,
      'positionMs': args['positionMs'] is num ? args['positionMs'] : 0,
      'playing': playing,
      for (final key in const ['shuffle', 'repeat', 'autoplay', 'autoMix'])
        if (args[key] != null) key: args[key],
      LinkQueueControl.relayed: true,
    });
    final result = playing
        ? await _move(target, () => _startOn(target, command))
        : await runOnPhone(target, command);
    final missing = [for (final i in result.missing) i + window.start];
    if (result.ok) {
      if (playing) {
        _moved(from: requester, to: target);
        // A reply lost on the way would leave the requester playing too.
        unawaited(runOnPhone(requester, const LinkCommand(LinkActions.pause)));
      }
      return {
        'resolved': result.added ?? window.end - window.start,
        'missing': missing,
      };
    }
    if (result.reason == LinkQueueControl.unavailable) {
      return {
        'resolved': 0,
        'missing': missing.isNotEmpty
            ? missing
            : [for (var i = window.start; i < window.end; i++) i],
      };
    }
    throw _refusal(target, result);
  }

  /// Whether a move, or the computer's handoff to its chosen phone, waits
  /// for its device; another is refused meanwhile.
  bool _moving = false;

  /// Runs [run], a move to [target], unless one already waits; the Devices
  /// choices show [target] waiting meanwhile.
  Future<T> _move<T>(String target, Future<T> Function() run) async {
    if (_moving) {
      throw const LinkException(
        LinkDeviceErrors.busy,
        'Playback is already moving',
      );
    }
    _moving = true;
    state = state.copyWith(movingTo: target);
    try {
      return await run();
    } finally {
      _moving = false;
      if (ref.mounted) state = state.copyWith(movingTo: null);
    }
  }

  /// The device the newest start of a move went to, and that start's
  /// number: a refused move sends none.
  String? _startedOn;
  int _starts = 0;

  /// Starts [command] on [target] for a move. Given up on, it pauses
  /// [target] on a late answer, or as owed while another device plays.
  Future<LinkCommandResult> _startOn(String target, LinkCommand command) async {
    final start = ++_starts;
    _startedOn = target;
    _owedPauses.remove(target);
    final id = newLinkCommandId();
    final result = await runOnPhone(
      target,
      command,
      id: id,
      late: (result) {
        if (!result.ok || !ref.mounted) return;
        if (_starts != start && _startedOn == target) return;
        unawaited(runOnPhone(target, const LinkCommand(LinkActions.pause)));
      },
    );
    if (_gaveUp.containsKey(id)) {
      final queue = command.args['queue'];
      final index = command.args['index'];
      _owedPauses[target] = (
        ms: _now(),
        track: queue is List && index is int && index >= 0
            ? TrackRef.fromJson(queue.elementAtOrNull(index))
            : null,
        whileAnotherPlays: true,
      );
    }
    return result;
  }

  /// The refusal when the phone [deviceId] does not let this host control
  /// its player.
  LinkException _notLetting(String deviceId) => LinkException(
    LinkDeviceErrors.refused,
    '${_deviceName(deviceId)} does not allow this',
  );

  /// The refusal when [source], the device that plays, does not let its
  /// music move from here.
  LinkException _sourceRefusing(String source) => LinkException(
    LinkDeviceErrors.sourceRefused,
    '${_deviceName(source)} does not let its music move',
  );

  /// The plain refusal for [result], an answer of [deviceId].
  LinkException _refusal(String deviceId, LinkCommandResult result) {
    final name = _deviceName(deviceId);
    return switch (result.reason) {
      LinkQueueControl.timeout => LinkException(
        LinkDeviceErrors.noAnswer,
        '$name did not answer',
      ),
      linkForbiddenCode => LinkException(
        LinkDeviceErrors.refused,
        '$name does not allow this',
      ),
      LinkQueueControl.unavailable => LinkException(
        LinkDeviceErrors.noneFound,
        '$name has none of these songs',
      ),
      LinkQueueControl.locked => LinkException(
        LinkDeviceErrors.locked,
        '$name has its queue locked',
      ),
      _ => LinkException(LinkDeviceErrors.failed, '$name could not do it'),
    };
  }

  /// Playback moved from [from] to [to], device ids, this host's too: the
  /// list shows [to] at once, [from] as paused, and a choice of [from] on
  /// this computer goes along when [to] can take picks.
  void _moved({required String from, required String to}) {
    if (!ref.mounted) return;
    final host = _hostId;
    _soundedLast = _movedTo = to == host ? _hostMark : to;
    _movedMs = _now();
    _playedMs[_movedTo!] = _movedMs;
    if (state.phoneStates[from] case final player? when from != host) {
      state = state.copyWith(
        phoneStates: {...state.phoneStates, from: _held(player, _movedMs)},
      );
    }
    final chosen = state.chosenPhone;
    if (to == host) {
      // This computer plays: its own player shows, as when it starts.
      stopFollowingPhone();
    } else if (chosen == from &&
        state.phoneControlsQueue(to) &&
        state.mayPlayOn(to)) {
      stopFollowingPhone();
      state = state.copyWith(chosenPhone: to, followedPhone: to);
    } else if (from == host ||
        chosen == from ||
        state.followedPhone == from ||
        (chosen == null && state.followedPhone == null && !_localPlaying)) {
      // The player screens show the device that plays now.
      stopFollowingPhone();
      if (state.mayPlayOn(to)) state = state.copyWith(followedPhone: to);
    }
    _devicesChanged();
  }

  /// `POST transfer {"target"}`: [movePlayback] for the requester, which
  /// then gets its list and `skipped`.
  Future<Object?> _transferOp(LinkRequest request) async {
    final target = request.args['target'];
    if (target is! String || target.isEmpty) {
      throw const LinkException(
        LinkDeviceErrors.unsupported,
        'Unreadable target',
      );
    }
    // A phone before 5.5.6 lists only itself and this host: nothing to move.
    if (!_phoneGrants.containsKey(request.deviceId)) {
      throw const LinkException(
        LinkDeviceErrors.unsupported,
        'This device cannot move playback here',
      );
    }
    final skipped = await movePlayback(target, requester: request.deviceId);
    return {...devicesFor(request.deviceId), 'skipped': skipped};
  }

  /// Moves what sounds, or the song last heard, to [target]: a phone's
  /// id, or this host's. The target starts first; the source pauses once
  /// the target said it started, so a failure leaves the source playing.
  /// [requester] is this host's own Devices list when null. Tells how many
  /// songs the target did not find; throws a plain [LinkException].
  Future<int> movePlayback(String target, {String? requester}) =>
      _move(target, () => _movePlayback(target, requester ?? _hostId));

  Future<int> _movePlayback(String target, String requester) async {
    final host = _hostId;
    if (_together?.active ?? false) {
      throw const LinkException(
        LinkDeviceErrors.cannotPlay,
        'Play together is on',
      );
    }
    final source = activeDevice();
    // Only music that plays, or stopped a moment ago, moves.
    if (source == null || !_playedLately(source)) {
      throw const LinkException(LinkDeviceErrors.nothing, 'Nothing plays');
    }
    if (source == target) return 0;
    if (target != host && !_connected(target)) {
      throw LinkException(
        LinkDeviceErrors.away,
        '${_deviceName(target)} is not connected',
      );
    }
    // A phone taking it itself must say when it started.
    final selfTooOld =
        target == requester &&
        requester != host &&
        !state.phoneControlsQueue(requester);
    final why = whyNotFor(requester, target);
    if (why == LinkDeviceWhy.notAllowed) throw _notLetting(target);
    if (selfTooOld || why != null) {
      throw LinkException(
        LinkDeviceErrors.cannotPlay,
        '${_deviceName(target)} cannot take playback from here',
      );
    }
    if (target == host && _phone && ref.read(settingsProvider).queueLocked) {
      throw LinkException(
        LinkDeviceErrors.locked,
        '${state.name} has its queue locked',
      );
    }
    if (source != host && !state.mayPlayOn(source)) {
      throw LinkException(
        LinkDeviceErrors.cannotPlay,
        '${_deviceName(source)} may not be paused from here',
      );
    }
    // Its queue goes to another device only with the phone's own leave.
    if (source != host && !_phoneLetsReach(requester, source)) {
      throw _sourceRefusing(source);
    }
    final now = _now();
    if (source == host) {
      final current = _ops?.state();
      if (current == null ||
          current.track?.kind.isSong != true ||
          current.index < 0) {
        throw const LinkException(LinkDeviceErrors.nothing, 'Nothing plays');
      }
      final result = await _startOn(
        target,
        LinkCommand(LinkActions.playQueue, {
          ...linkHandoffArgs(current, playing: true),
          'positionMs': current.positionAt(now),
          LinkQueueControl.relayed: true,
        }),
      );
      if (!result.ok) throw _refusal(target, result);
      if (!ref.mounted) return result.missing.length;
      await _player?.pause();
      _moved(from: host, to: target);
      return result.missing.length;
    }
    final playing = state.phoneStates[source];
    if (playing == null || playing.track?.kind.isSong != true) {
      throw const LinkException(LinkDeviceErrors.nothing, 'Nothing plays');
    }
    final args = {
      ...linkHandoffArgs(playing, playing: true),
      'positionMs': playing.positionAt(now),
      LinkQueueControl.relayed: true,
    };
    final int skipped;
    if (target == host) {
      final ops = _ops;
      if (ops == null) {
        throw const LinkException(LinkDeviceErrors.failed, 'Not ready');
      }
      final reply = await ops.playHandoff(args);
      final resolved = reply['resolved'];
      if (resolved is! int || resolved == 0) {
        throw LinkException(
          LinkDeviceErrors.noneFound,
          '${state.name} has none of these songs',
        );
      }
      skipped = (reply['missing'] as List?)?.length ?? 0;
    } else {
      final result = await _startOn(
        target,
        LinkCommand(LinkActions.playQueue, args),
      );
      if (!result.ok) throw _refusal(target, result);
      skipped = result.missing.length;
    }
    if (!ref.mounted) return skipped;
    final pausing = runOnPhone(source, const LinkCommand(LinkActions.pause));
    final paused = await _within(pausing, sourcePauseWait);
    if (!ref.mounted) return skipped;
    if (paused.reason == linkForbiddenCode) {
      // The source keeps playing: the target stops again.
      if (target == host) {
        await _player?.pause();
      } else {
        unawaited(runOnPhone(target, const LinkCommand(LinkActions.pause)));
      }
      throw _sourceRefusing(source);
    }
    if (!paused.ok) {
      // Paused once it is heard playing this song again, or answers late.
      _owedPauses[source] = (
        ms: _now(),
        track: playing.track,
        whileAnotherPlays: false,
      );
      unawaited(
        pausing.then((late) {
          if (late.ok) _owedPauses.remove(source);
        }),
      );
    }
    _moved(from: source, to: target);
    return skipped;
  }

  /// How long a move waits for the device it leaves to pause, after the
  /// target's [commandTimeout]: both stay under the 20 s request limit.
  static const sourcePauseWait = Duration(seconds: 3);

  /// [answer], or a timeout once [wait] passed.
  static Future<LinkCommandResult> _within(
    Future<LinkCommandResult> answer,
    Duration wait,
  ) {
    final result = Completer<LinkCommandResult>();
    final timer = Timer(wait, () {
      if (!result.isCompleted) {
        result.complete(
          const LinkCommandResult.refused(LinkQueueControl.timeout),
        );
      }
    });
    unawaited(
      answer.then((value) {
        timer.cancel();
        if (!result.isCompleted) result.complete(value);
      }),
    );
    return result.future;
  }

  /// Devices a move owes a pause: sources it did not hear pause and targets
  /// of a start given up on, which pay only beside another player.
  final _owedPauses =
      <String, ({int ms, TrackRef? track, bool whileAnotherPlays})>{};

  /// How long a move's pause stays owed to a device that is away.
  static const owedPauseKept = Duration(minutes: 10);

  /// [player], the first state of [deviceId] after a move owed it a pause:
  /// still playing the song that moved, it is paused now.
  void _payOwedPause(String deviceId, LinkPlayerState player) {
    final owed = _owedPauses.remove(deviceId);
    final (moved, track) = (owed?.track, player.track);
    if (owed == null || moved == null || track == null) return;
    if (!_plays(player) || !linkSameTrack(moved, track)) return;
    if (_now() - owed.ms > owedPauseKept.inMilliseconds) return;
    // A target left playing it alone keeps playing.
    if (owed.whileAnotherPlays && !_anotherPlays(deviceId, moved)) return;
    unawaited(runOnPhone(deviceId, const LinkCommand(LinkActions.pause)));
  }

  /// Whether a device other than [deviceId], this host included, plays
  /// [track] now.
  bool _anotherPlays(String deviceId, TrackRef track) {
    final here = _ops?.state().track;
    if (_localPlaying && here != null && linkSameTrack(track, here)) {
      return true;
    }
    return state.phoneStates.entries.any(
      (entry) =>
          entry.key != deviceId &&
          _connected(entry.key) &&
          _plays(entry.value) &&
          linkSameTrack(track, entry.value.track!),
    );
  }

  /// Whether [deviceId] plays, or stopped within [moveSourceRecent].
  bool _playedLately(String deviceId) {
    final host = deviceId == _hostId;
    if (host ? _localPlaying : _plays(state.phoneStates[deviceId])) {
      return true;
    }
    final ms = _playedMs[host ? _hostMark : deviceId];
    return ms != null && _now() - ms <= moveSourceRecent.inMilliseconds;
  }

  /// Whether the desktop's own player played when last heard from.
  bool _localPlaying = false;

  /// One player at a time: the desktop starting pauses the phones that play
  /// and shows its own player again; the desktop stopping, as when a phone
  /// paused it, follows a phone that plays.
  void _onLocalPlaying(bool playing) {
    if (playing == _localPlaying) return;
    _localPlaying = playing;
    _playedMs[_hostMark] = _now();
    if (playing) _soundedLast = _hostMark;
    _devicesChanged();
    _updateHeartbeat();
    // Playing together, both players run and each pause is the session's.
    if (_together?.active ?? false) return;
    if (playing) {
      // This computer playing ends a choice of phone too.
      stopFollowingPhone();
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
    final chosen = state.chosenPhone;
    for (final MapEntry(key: deviceId, value: phone)
        in state.phoneStates.entries) {
      // A phone chosen before it took this computer's song is the only one.
      if (_plays(phone) &&
          (chosen == null || deviceId == chosen) &&
          state.mayPlayOn(deviceId)) {
        state = state.copyWith(followedPhone: deviceId);
        return;
      }
    }
  }

  /// Shows the desktop's own player again, as playing one of its songs
  /// does, and ends a choice of phone.
  void stopFollowingPhone() {
    _waitingPicks.clear();
    // The rest of a long pick stops going to the phone.
    _pickRun++;
    _tail = null;
    if (state.followedPhone != null ||
        state.chosenPhone != null ||
        state.pickWaiting) {
      final away = state.chosenPhoneAway ? state.chosenPhone : null;
      // What it did not take stays here; it must not start there later.
      if (away != null) _failCommands(away);
      state = state.copyWith(
        followedPhone: null,
        chosenPhone: null,
        pickWaiting: false,
        phoneStates: away == null
            ? null
            : {
                for (final entry in state.phoneStates.entries)
                  if (entry.key != away) entry.key: entry.value,
              },
      );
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
      final keep = state.chosenPhone == deviceId;
      if (!keep) _waitingPicks.clear();
      state = state.copyWith(
        followedPhone: deviceId,
        chosenPhone: keep ? deviceId : null,
        pickWaiting: keep && state.pickWaiting,
      );
    }
  }

  /// [player] of a phone that left, paused where it was at [nowMs]: nothing
  /// tells how it goes on there.
  static LinkPlayerState _held(LinkPlayerState player, int nowMs) =>
      !player.playing
      ? player
      : LinkPlayerState(
          track: player.track,
          playing: false,
          positionMs: player.positionAt(nowMs),
          durationMs: player.durationMs,
          updatedMs: nowMs,
          queue: player.queue,
          index: player.index,
          shuffle: player.shuffle,
          repeat: player.repeat,
          volume: player.volume,
          autoplay: player.autoplay,
          autoMix: player.autoMix,
          queueRev: player.queueRev,
        );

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
    _lifetime?.connected = clients.isNotEmpty;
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
    // A chosen phone that leaves stays chosen and shown, held where it was,
    // until it is back or the person plays here. The rest of a pick still
    // going to it goes on once it is back.
    final chosen = state.chosenPhone;
    final now = DateTime.now().millisecondsSinceEpoch;
    state = state.copyWith(
      phoneFeatures: {
        for (final entry in state.phoneFeatures.entries)
          if (kept.contains(entry.key)) entry.key: entry.value,
      },
      clients: List.unmodifiable(clients),
      phoneStates: {
        for (final entry in state.phoneStates.entries)
          if (ids.contains(entry.key))
            entry.key: entry.value
          else if (entry.key == chosen)
            entry.key: _held(entry.value, now),
      },
      phoneCatalogRevisions: {
        for (final entry in state.phoneCatalogRevisions.entries)
          if (ids.contains(entry.key)) entry.key: entry.value,
      },
      followedPhone:
          ids.contains(state.followedPhone) || state.followedPhone == chosen
          ? state.followedPhone
          : null,
    );
    _phoneSources?.keepConnected(ids);
    _transfers?.keepConnected(ids);
    _together?.keepConnected(ids);
    // Only the connection that read the list hears of changes to it.
    _devicesListeners.removeWhere(
      (id, connectedMs) =>
          !clients.any((c) => c.deviceId == id && c.connectedMs == connectedMs),
    );
    _devicesTold.removeWhere((id, _) => !_devicesListeners.containsKey(id));
    _phoneGrants.removeWhere((id, _) => !kept.contains(id));
    _announcedOn.removeWhere((id, _) => !ids.contains(id));
    _devicesChanged();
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
    _devicesChanged();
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
      final asked = _deviceChanges;
      final devices = await _backend.devices();
      if (!ref.mounted) return;
      // Read before a change that has shown since: older than the page.
      if (asked != _deviceChanges) return await refreshDevices();
      state = state.copyWith(devices: devices);
      _devicesChanged();
      unawaited(_prunePhones(devices));
    } on Object catch (error) {
      _log.w('Could not list paired devices: $error');
    }
  }

  Future<LinkPairingWindow> beginPairing() => _backend.beginPairing();

  /// The listener stays bound when a cable is plugged in or the network
  /// changes. Only its contact addresses need updating, never its clients,
  /// pairing window or trusted networks.
  Future<void> refreshAddresses() async {
    final before = state.server;
    if (before == null || !state.running) return;
    try {
      final latest = (await _backend.status()).server;
      if (!ref.mounted ||
          latest == null ||
          !identical(before, state.server) ||
          before.serverId != latest.serverId ||
          before.fingerprint != latest.fingerprint ||
          before.port != latest.port ||
          listEquals(before.addresses, latest.addresses)) {
        return;
      }
      state = state.copyWith(server: latest);
    } on Exception {
      // A temporary failure to read the interfaces leaves the last list.
    }
  }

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
    _deviceChanges++;
    if (!ref.mounted) return;
    if (state.chosenPhone == deviceId) stopFollowingPhone();
    state = state.copyWith(
      devices: [
        for (final device in state.devices)
          if (device.deviceId != deviceId) device,
      ],
    );
    unawaited(refreshDevices());
  }

  /// Sets what [deviceId] may do here; its live session follows at once.
  Future<void> setPermissions(
    String deviceId,
    Set<LinkPermission> permissions,
  ) async {
    final chosen = await _backend.setPermissions(deviceId, permissions);
    _deviceChanges++;
    if (!ref.mounted) return;
    state = state.copyWith(
      devices: [
        for (final device in state.devices)
          device.deviceId == deviceId ? device.withPermissions(chosen) : device,
      ],
    );
    _devicesChanged();
    // Its transfers that wait or are queued here end at once.
    if (!linkEffectivePermissions(chosen).contains(LinkPermission.transfers)) {
      _transfers?.refuseWithheld();
    }
    // Playing together and playing on, or following, a phone need the
    // player.
    if (!linkEffectivePermissions(chosen).contains(LinkPermission.player)) {
      _together?.keepConnected({
        for (final client in state.clients)
          if (client.deviceId != deviceId) client.deviceId,
      });
      if (state.chosenPhone == deviceId || state.followedPhone == deviceId) {
        stopFollowingPhone();
      }
    }
  }

  /// Turns [permission] on or off for [deviceId]. Changes run one after
  /// another, each from the choices the server holds then.
  Future<void> changePermission(
    String deviceId,
    LinkPermission permission, {
    required bool allowed,
  }) {
    final change = _permissionChange.then((_) async {
      final device = (await _backend.devices())
          .where((device) => device.deviceId == deviceId)
          .firstOrNull;
      if (device == null || !ref.mounted) return;
      await setPermissions(
        deviceId,
        linkWithPermission(
          device.chosen ?? LinkPermission.all,
          permission,
          allowed: allowed,
        ),
      );
    });
    _permissionChange = change.then<void>((_) {}, onError: (Object _) {});
    return change;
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
  /// the songs not found there, and why none went. The first part goes as
  /// [firstId] with [late].
  Future<({int added, List<PlayableMedia> missing, String? reason})>
  addToPhoneQueue(
    String deviceId,
    List<PlayableMedia> items, {
    required bool playNext,
    String? firstId,
    void Function(LinkCommandResult result)? late,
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
    final parts = _parts(songs);
    var added = 0;
    final missing = <PlayableMedia>[];
    String? reason;
    var first = true;
    // Each Play next part goes right after the current song: last part first.
    for (final part in playNext ? parts.reversed : parts) {
      final result = await runOnPhone(
        deviceId,
        _enqueueCommand(part, playNext: playNext),
        id: first ? firstId : null,
        late: first ? late : null,
      );
      first = false;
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

  static List<List<PlayableMedia>> _parts(List<PlayableMedia> songs) => [
    for (var start = 0; start < songs.length; start += phoneQueueChunk)
      songs.sublist(start, math.min(start + phoneQueueChunk, songs.length)),
  ];

  /// A `queue_add` of [part]; [partOf] names the command whose queue it
  /// continues, so a phone playing another queue by now refuses it.
  LinkCommand _enqueueCommand(
    List<PlayableMedia> part, {
    required bool playNext,
    bool atStart = false,
    String? partOf,
  }) {
    final index = _index;
    return LinkCommand(LinkQueueControl.enqueue, {
      'queue': [
        for (final song in part)
          linkTrackRef(
            LinkPlayerItem.fromMediaItem(song.toMediaItem()),
            index: index,
          ).toJson(),
      ],
      'next': playNext,
      if (atStart) LinkQueueControl.atStart: true,
      LinkQueueControl.partOf: ?partOf,
    });
  }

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

  /// The Devices choice of the phone [deviceId]: hands it this computer's
  /// song when nothing is followed, else shows it. A phone that edits its
  /// queue for this computer becomes [LinkDesktopHostState.chosenPhone] at
  /// once, as the person chose, and takes the picks made here. A song
  /// handed over plays on here, with the player bar on it, until the phone
  /// takes it; one it has not answered waits as a pick. An older phone is
  /// followed as before, so a pick here plays here. A phone without this
  /// device's `player` cannot be chosen ([LinkDesktopHostState.mayPlayOn]).
  Future<bool> choosePhone(String deviceId) async {
    // One handoff or move at a time; a later move's owed pause is moot.
    if (_moving || !state.mayPlayOn(deviceId)) return false;
    _owedPauses.remove(deviceId);
    // While another phone plays, this computer's paused song stays here.
    final anotherPlays =
        !_localPlaying &&
        state.phoneStates.entries.any(
          (entry) =>
              entry.key != deviceId &&
              _connected(entry.key) &&
              _plays(entry.value),
        );
    final handOver =
        state.followedPhone == null && hasCurrentTrack() && !anotherPlays;
    if (!state.phoneControlsQueue(deviceId)) {
      return handOver ? continueOnPhone(deviceId) : followPhone(deviceId);
    }
    if (handOver) {
      if (!state.running ||
          !state.clients.any((client) => client.deviceId == deviceId)) {
        return false;
      }
    } else if (!followPhone(deviceId)) {
      return false;
    }
    _pickRun++;
    _waitingPicks.clear();
    state = state.copyWith(chosenPhone: deviceId, pickWaiting: false);
    if (!handOver) return true;
    final result = await _move(
      deviceId,
      () => _sendPick(deviceId, _LinkPick.handoff(), run: _pickRun),
    );
    if (!ref.mounted) return false;
    switch (result.outcome) {
      case LinkPickOutcome.sent ||
          LinkPickOutcome.away ||
          LinkPickOutcome.noAnswer:
        return true;
      case LinkPickOutcome.noneFound || LinkPickOutcome.refused:
        // The phone has none of it: the choice ends, this computer goes on.
        if (state.chosenPhone == deviceId) stopFollowingPhone();
        return false;
      case LinkPickOutcome.notAllowed:
        // It arrived; the phone's refusal says why, in place of "not
        // received".
        return true;
    }
  }

  /// Picks that could not reach the chosen phone, in order. A Play drops
  /// the ones before it.
  final _waitingPicks = <_LinkPick>[];

  /// Counts each Play for the chosen phone, Try again, Play here and end
  /// of a choice: what a pick sent before still has to send stops.
  int _pickRun = 0;

  /// Whether a pick sent in [run] to [deviceId] still sends its next part:
  /// no newer run and still chosen, also after a reconnect.
  bool Function() _going(String deviceId, int run) =>
      () => ref.mounted && _pickRun == run && state.chosenPhone == deviceId;

  /// The rest of the last pick, while the phone has not confirmed all of it.
  _LinkTail? _tail;

  /// Ends once each pick before has sent what it sends now, its rest too.
  Future<void> _queueing = Future.value();

  /// Runs [send] as the next pick to go out. An addition [wait]s for the
  /// picks before it, so it lands after all of their songs; a Play is
  /// [fresh]: what the picks before it still send stops.
  Future<T> _inTurn<T>(
    Future<T> Function() send, {
    bool wait = false,
    bool fresh = false,
  }) async {
    final before = _queueing;
    final turn = Completer<void>();
    _queueing = fresh ? turn.future : Future.wait([before, turn.future]);
    try {
      if (wait) await before;
      return await send();
    } finally {
      turn.complete();
    }
  }

  void _clearWaiting() {
    _waitingPicks.clear();
    _showWaiting();
  }

  void _showWaiting() {
    if (state.pickWaiting != _waitingPicks.isNotEmpty) {
      state = state.copyWith(pickWaiting: _waitingPicks.isNotEmpty);
    }
  }

  /// Plays [items] from [index] on the chosen phone [deviceId] in place of
  /// this computer, which stays silent. With [shuffle] the rest come in a
  /// random order after the picked one, as this computer's own Play does
  /// with shuffle on. Stations, episodes and audiobook files are left out.
  Future<LinkPickResult> playOnPhone(
    String deviceId,
    List<PlayableMedia> items, {
    int index = 0,
    bool shuffle = false,
  }) async {
    final songs = <PlayableMedia>[];
    var start = 0;
    for (final (i, item) in items.indexed) {
      if (!item.kind.isSong) continue;
      if (i == index) start = songs.length;
      songs.add(item);
    }
    if (songs.isEmpty) return const LinkPickResult(LinkPickOutcome.noneFound);
    if (shuffle) {
      final picked = songs.removeAt(start);
      songs
        ..shuffle()
        ..insert(0, picked);
      start = 0;
    }
    // A new Play stops what earlier ones still send.
    return _sendPick(
      deviceId,
      _LinkPick(songs, index: start, shuffle: shuffle),
      run: ++_pickRun,
    );
  }

  /// Adds the songs of [items] to the chosen phone [deviceId]'s queue, as
  /// [addToPhoneQueue] does, keeping them for Try again when it is away.
  Future<LinkPickResult> enqueueOnPhone(
    String deviceId,
    List<PlayableMedia> items, {
    required bool playNext,
  }) {
    final songs = [
      for (final item in items)
        if (item.kind.isSong) item,
    ];
    if (songs.isEmpty) {
      return Future.value(const LinkPickResult(LinkPickOutcome.noneFound));
    }
    return _sendPick(
      deviceId,
      _LinkPick(songs, playNext: playNext),
      run: _pickRun,
    );
  }

  /// Sends the picks waiting for the chosen phone again, in order, to that
  /// phone only and under the ids they first went with, so one the phone
  /// took meanwhile is not taken twice. Stops at one it still does not
  /// take; that one and the rest keep waiting. A new Play or the end of the
  /// choice stops the rest.
  Future<LinkPickResult?> retryPick() async {
    final deviceId = state.chosenPhone;
    if (deviceId == null || _waitingPicks.isEmpty) return null;
    var run = _pickRun;
    final missing = <PlayableMedia>[];
    for (final pick in [..._waitingPicks]) {
      // A Play stops what earlier ones still send; an addition goes after.
      if (pick.playNext == null) run = ++_pickRun;
      final result = await _sendPick(deviceId, pick, run: run, retry: true);
      if (!ref.mounted) return result;
      if (result.outcome == LinkPickOutcome.away ||
          result.outcome == LinkPickOutcome.noAnswer) {
        return result;
      }
      // A pick the phone took, or never will, waits no more.
      _waitingPicks.remove(pick);
      _showWaiting();
      if (result.outcome != LinkPickOutcome.sent) return result;
      missing.addAll(result.missing);
      if (_pickRun != run || state.chosenPhone != deviceId) break;
    }
    return LinkPickResult(LinkPickOutcome.sent, missing: missing);
  }

  /// Sends [pick] to [deviceId] in [run]: its first command under the pick's
  /// own id, then the rest while [_going] holds. An addition goes once the
  /// picks before it sent what they send now.
  Future<LinkPickResult> _sendPick(
    String deviceId,
    _LinkPick pick, {
    required int run,
    bool retry = false,
  }) {
    pick.run = run;
    return _inTurn(
      () => _sendFirst(deviceId, pick, run: run, retry: retry),
      wait: pick.playNext != null,
      fresh: pick.playNext == null,
    );
  }

  /// A phone that does not let this computer control its player can take
  /// no pick: the choice of it ends, and what is picked next plays here.
  LinkPickResult _notAllowed(String deviceId) {
    if (state.chosenPhone == deviceId) stopFollowingPhone();
    return const LinkPickResult(LinkPickOutcome.notAllowed);
  }

  Future<LinkPickResult> _sendFirst(
    String deviceId,
    _LinkPick pick, {
    required int run,
    required bool retry,
  }) async {
    // An addition for a queue a newer Play replaced meanwhile goes nowhere.
    if (!_going(deviceId, run)()) {
      return const LinkPickResult(LinkPickOutcome.sent);
    }
    bool here() => state.clients.any((client) => client.deviceId == deviceId);
    LinkPickResult away() {
      if (!ref.mounted) return const LinkPickResult(LinkPickOutcome.refused);
      // Only the chosen phone may take it later, through Try again, and
      // only the newest Play.
      if (!retry && state.chosenPhone == deviceId && _pickRun == run) {
        if (pick.playNext == null) _waitingPicks.clear();
        _waitingPicks.add(pick);
        _showWaiting();
      }
      return LinkPickResult(
        here() ? LinkPickOutcome.noAnswer : LinkPickOutcome.away,
      );
    }

    void late(LinkCommandResult result) => _lateAnswer(deviceId, pick, result);

    if (!here()) return away();
    final songs = pick.songs;
    final playNext = pick.playNext;
    if (playNext != null) {
      // The part that goes first: the last one for Play next.
      final from = playNext
          ? (songs.length - 1) ~/ phoneQueueChunk * phoneQueueChunk
          : 0;
      final added = await addToPhoneQueue(
        deviceId,
        songs.sublist(from, math.min(from + phoneQueueChunk, songs.length)),
        playNext: playNext,
        firstId: pick.id,
        late: late,
      );
      if (!ref.mounted) return const LinkPickResult(LinkPickOutcome.refused);
      if (added.added > 0 || added.reason == LinkQueueControl.unavailable) {
        pick.taken = added.added > 0;
        final rest = await _sendRest(deviceId, pick);
        if (added.added + rest.added == 0) {
          return LinkPickResult(LinkPickOutcome.noneFound, missing: songs);
        }
        pick.taken = true;
        return LinkPickResult(
          LinkPickOutcome.sent,
          missing: [...added.missing, ...rest.missing],
        );
      }
      return switch (added.reason) {
        // Unknown: back, but it has not said what it does yet.
        LinkQueueControl.timeout || LinkQueueControl.unknown => away(),
        linkForbiddenCode => _notAllowed(deviceId),
        _ => const LinkPickResult(LinkPickOutcome.refused),
      };
    }
    final LinkCommand command;
    var head = const <PlayableMedia>[];
    if (pick.handoff) {
      // This computer's own song and queue, from where it is now.
      final current = _ops?.state();
      if (current == null ||
          current.track?.kind.isSong != true ||
          current.index < 0) {
        return const LinkPickResult(LinkPickOutcome.noneFound);
      }
      command = LinkCommand(LinkActions.playQueue, {
        ...linkHandoffArgs(current, playing: true),
        'positionMs': current.positionAt(DateTime.now().millisecondsSinceEpoch),
      });
    } else {
      final catalog = _index;
      final window = linkQueueWindow(songs.length, pick.index);
      head = songs.sublist(window.start, window.end);
      command = LinkCommand(LinkActions.playQueue, {
        'queue': [
          for (final song in head)
            linkTrackRef(
              LinkPlayerItem.fromMediaItem(song.toMediaItem()),
              index: catalog,
            ).toJson(),
        ],
        'index': pick.index - window.start,
        'positionMs': 0,
        'playing': true,
        'shuffle': pick.shuffle,
      });
    }
    final result = await runOnPhone(deviceId, command, id: pick.id, late: late);
    if (!ref.mounted) return const LinkPickResult(LinkPickOutcome.refused);
    if (!result.ok) {
      return switch (result.reason) {
        LinkQueueControl.timeout => away(),
        LinkQueueControl.unavailable => LinkPickResult(
          LinkPickOutcome.noneFound,
          missing: head,
        ),
        linkForbiddenCode => _notAllowed(deviceId),
        _ => const LinkPickResult(LinkPickOutcome.refused),
      };
    }
    // A new Play there replaces what waited for it.
    if (!await _tookPlay(deviceId, pick, replacesWaiting: !retry)) {
      return const LinkPickResult(LinkPickOutcome.sent);
    }
    final missing = [
      for (final i in result.missing)
        if (i >= 0 && i < head.length) head[i],
    ];
    missing.addAll((await _sendRest(deviceId, pick)).missing);
    return LinkPickResult(LinkPickOutcome.sent, missing: missing);
  }

  /// The phone [deviceId] plays [pick], on time or late. False when it no
  /// longer should: this computer plays by now or the choice ended, which
  /// pauses that phone, or a newer Play replaces it there.
  Future<bool> _tookPlay(
    String deviceId,
    _LinkPick pick, {
    required bool replacesWaiting,
  }) async {
    if (state.chosenPhone != deviceId) {
      if (_together?.deviceId != deviceId) {
        unawaited(sendCommand(deviceId, const LinkCommand(LinkActions.pause)));
      }
      return false;
    }
    if (pick.run != _pickRun) return false;
    if (replacesWaiting) {
      _clearWaiting();
    } else if (_waitingPicks.remove(pick)) {
      _showWaiting();
    }
    // The chosen phone plays in this computer's place; the player bar shows
    // it as this computer pauses.
    if (state.followedPhone != deviceId) {
      state = state.copyWith(followedPhone: deviceId);
    }
    if (_localPlaying && !(_together?.active ?? false)) await _player?.pause();
    return ref.mounted;
  }

  /// The phone [deviceId] answered the first command of [pick] after this
  /// gave up on it: a Play it took plays on as if on time; an addition it
  /// took waits no more and its other parts follow.
  void _lateAnswer(String deviceId, _LinkPick pick, LinkCommandResult result) {
    if (!result.ok || !ref.mounted) return;
    if (pick.playNext != null) {
      if (!_going(deviceId, pick.run)() || !_waitingPicks.remove(pick)) return;
      pick.taken = true;
      _showWaiting();
      unawaited(_inTurn(() => _sendRest(deviceId, pick)));
      return;
    }
    unawaited(
      _inTurn(() async {
        if (await _tookPlay(deviceId, pick, replacesWaiting: false)) {
          await _sendRest(deviceId, pick);
        }
      }),
    );
  }

  /// What [pick] sends after its first command, as the [_tail]: for a Play,
  /// the songs before the 200 the phone got, placed before them, then those
  /// after; for an addition, its other parts. Each part names the pick's
  /// first command, so a phone that plays another queue by now refuses it.
  /// Tells how many songs went and those the phone did not find.
  Future<({int added, List<PlayableMedia> missing})> _sendRest(
    String deviceId,
    _LinkPick pick,
  ) {
    const none = (added: 0, missing: <PlayableMedia>[]);
    if (pick.handoff || !state.phoneControlsQueue(deviceId)) {
      return Future.value(none);
    }
    final songs = pick.songs;
    final parts = <_LinkTailPart>[];
    void add(
      List<PlayableMedia> rest, {
      required bool playNext,
      bool atStart = false,
    }) {
      final chunks = _parts(rest);
      // Each part placed before the others goes in last part first.
      for (final chunk in playNext || atStart ? chunks.reversed : chunks) {
        parts.add((
          id: newLinkCommandId(),
          songs: chunk,
          command: _enqueueCommand(
            chunk,
            playNext: playNext,
            atStart: atStart,
            partOf: pick.id,
          ),
        ));
      }
    }

    if (pick.playNext case final playNext?) {
      // The part that went first: the last one for Play next.
      final first = playNext
          ? (songs.length - 1) ~/ phoneQueueChunk * phoneQueueChunk
          : 0;
      add(
        playNext
            ? songs.sublist(0, first)
            : songs.sublist(math.min(phoneQueueChunk, songs.length)),
        playNext: playNext,
      );
    } else {
      final window = linkQueueWindow(songs.length, pick.index);
      // Previous and Repeat All reach the songs before the picked one too.
      add(songs.sublist(0, window.start), playNext: false, atStart: true);
      add(songs.sublist(window.end), playNext: false);
    }
    if (parts.isEmpty) return Future.value(none);
    return _runTail(_tail = _LinkTail(deviceId, pick, parts));
  }

  /// Sends the parts of [tail] the phone has not confirmed, in order, while
  /// [_going] holds. One without an answer stops it there, kept for when
  /// the phone is back ([_resumeTail]); one the phone refuses ends it.
  Future<({int added, List<PlayableMedia> missing})> _runTail(
    _LinkTail tail,
  ) async {
    var added = 0;
    final missing = <PlayableMedia>[];
    final going = _going(tail.deviceId, tail.pick.run);
    tail.sending = true;
    try {
      while (tail.next < tail.parts.length) {
        if (!identical(_tail, tail) || !going()) break;
        final part = tail.parts[tail.next];
        final result = await runOnPhone(
          tail.deviceId,
          part.command,
          id: part.id,
          late: (_) => _resumeTail(tail.deviceId),
        );
        if (!ref.mounted) break;
        if (result.reason == LinkQueueControl.timeout) {
          return (added: added, missing: missing);
        }
        if (!result.ok && result.reason != LinkQueueControl.unavailable) break;
        added += result.added ?? 0;
        missing.addAll([
          for (final i in result.missing)
            if (i >= 0 && i < part.songs.length) part.songs[i],
        ]);
        tail.next++;
      }
      if (identical(_tail, tail)) _tail = null;
      return (added: added, missing: missing);
    } finally {
      tail.sending = false;
    }
  }

  /// Goes on with the rest the phone [deviceId] has not confirmed, as it is
  /// back or answers late: from that part, under its id, so the phone adds
  /// it once.
  void _resumeTail(String deviceId) {
    final tail = _tail;
    if (tail == null || tail.deviceId != deviceId || tail.sending) return;
    if (!_going(deviceId, tail.pick.run)()) {
      _tail = null;
      return;
    }
    unawaited(_inTurn(() => _runTail(tail)));
  }

  /// Ends the choice of a phone and plays on this computer: a Play that
  /// could not reach the phone, else the phone's last song from where it
  /// was, with the songs around it this computer has and the songs that
  /// waited to be queued there. False when there was nothing here to play.
  Future<bool> playHereInstead() async {
    final deviceId = state.chosenPhone ?? state.followedPhone;
    final picks = [..._waitingPicks];
    final last = deviceId == null ? null : state.phoneStates[deviceId];
    // A phone that never took this computer's song left it playing here.
    final kept =
        state.chosenPhone != null && state.followedPhone != state.chosenPhone;
    stopFollowingPhone();
    final player = _player;
    if (player == null) return false;
    var queued = picks;
    final play = picks.isNotEmpty && picks.first.playNext == null
        ? picks.first
        : null;
    if (play != null && !play.handoff) {
      queued = picks.sublist(1);
      await player.playQueue(
        play.songs,
        index: play.index,
        position: Duration.zero,
        playing: true,
      );
    } else if (play != null || kept) {
      // This computer's own song never left: it goes on here.
      if (play != null) queued = picks.sublist(1);
      if (!_localPlaying) await player.play();
    } else {
      final ops = _ops;
      final found = <PlayableMedia>[];
      // The phone's song where this computer has it, else the nearest one
      // after it from its start; never one already heard.
      var index = -1;
      var resume = false;
      for (final (i, track) in (last?.queue ?? const <TrackRef>[]).indexed) {
        PlayableMedia? media;
        try {
          media = track.kind.isSong ? await ops?.resolveRef(track) : null;
        } on LinkException {
          break;
        }
        if (media == null) continue;
        if (index < 0 && i >= last!.index) {
          index = found.length;
          resume = i == last.index;
        }
        found.add(media);
      }
      if (!ref.mounted) return false;
      if (index < 0) {
        if (picks.isEmpty) return false;
        queued = picks.sublist(1);
        found
          ..clear()
          ..addAll(picks.first.songs);
        index = 0;
      }
      await player.playQueue(
        found,
        index: index,
        position: Duration(
          milliseconds: resume
              ? last!.positionAt(DateTime.now().millisecondsSinceEpoch)
              : 0,
        ),
        playing: true,
      );
    }
    // The songs that waited to be queued there are queued here.
    for (final pick in queued) {
      if (!ref.mounted) break;
      await player.append(pick.songs, playNext: pick.playNext ?? false);
    }
    return true;
  }

  /// The phone prepares its current queue on this computer, including files
  /// it needs to send first. Keep its player visible until ours starts.
  Future<bool> continueOnComputer() async {
    final deviceId = state.followedPhone ?? state.chosenPhone;
    if (deviceId == null || !state.running) return false;
    final chosen = state.chosenPhone == deviceId;
    // A phone away cannot hand its queue over, one that has not answered a
    // Play does not play it, and a song it has not taken never left: they
    // play here.
    if (state.chosenPhoneAway ||
        (chosen &&
            (state.followedPhone != deviceId ||
                _waitingPicks.any((pick) => pick.playNext == null)))) {
      return playHereInstead();
    }
    // A station, episode or audiobook file stays on the phone.
    if (!(state.phoneStates[deviceId]?.track?.kind.isSong ?? false)) {
      stopFollowingPhone();
      return true;
    }
    if (!chosen) {
      return sendCommand(
        deviceId,
        const LinkCommand(LinkActions.playOnDesktop),
      );
    }
    // The choice holds until the phone says this computer has the song;
    // the songs that waited to be queued there are then queued here.
    final queued = [..._waitingPicks];
    void queueHere(LinkCommandResult result) {
      final player = _player;
      if (!result.ok || !ref.mounted || player == null) return;
      unawaited(() async {
        for (final pick in queued) {
          if (!ref.mounted) break;
          if (pick.taken) continue;
          await player.append(pick.songs, playNext: pick.playNext ?? false);
        }
      }());
    }

    final result = await runOnPhone(
      deviceId,
      const LinkCommand(LinkActions.playOnDesktop),
      late: queueHere,
    );
    if (!ref.mounted) return false;
    if (result.ok) {
      if (state.chosenPhone == deviceId) stopFollowingPhone();
      queueHere(result);
      return true;
    }
    // Without an answer the files it sends first may still be on the way.
    return result.reason == LinkQueueControl.timeout;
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
    _devicesTimer?.cancel();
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
    unawaited(_refusals.close());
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

/// How a pick sent to the chosen phone went.
enum LinkPickOutcome {
  /// The phone plays or queued it; [LinkPickResult.missing] it lacks.
  sent,

  /// The phone has no connection; the pick waits for Try again.
  away,

  /// The phone did not answer; the pick waits for Try again.
  noAnswer,

  /// None of the songs plays on the phone; nothing changed there.
  noneFound,

  /// The phone took none of it for another reason.
  refused,

  /// The phone does not allow this computer to control its player; its
  /// refusal says so in plain words, and the choice of it ended.
  notAllowed,
}

class LinkPickResult {
  const LinkPickResult(this.outcome, {this.missing = const []});

  final LinkPickOutcome outcome;

  /// The picked songs the phone could not find.
  final List<PlayableMedia> missing;
}

/// Songs picked on this computer for the chosen phone: played from [index],
/// or queued when [playNext] is set.
class _LinkPick {
  _LinkPick(this.songs, {this.index = 0, this.shuffle = false, this.playNext})
    : handoff = false;

  /// This computer's own song and queue, handed over as the phone was
  /// chosen.
  _LinkPick.handoff()
    : songs = const [],
      index = 0,
      shuffle = false,
      playNext = null,
      handoff = true;

  final List<PlayableMedia> songs;
  final int index;
  final bool shuffle;
  final bool? playNext;
  final bool handoff;

  /// The id its first command goes with, each time.
  final String id = newLinkCommandId();

  /// The run it went out in last.
  int run = 0;

  /// Whether the phone took songs of this addition.
  bool taken = false;
}

typedef _LinkTailPart = ({
  String id,
  List<PlayableMedia> songs,
  LinkCommand command,
});

/// The parts [pick] sends after its first command, each under its own id.
class _LinkTail {
  _LinkTail(this.deviceId, this.pick, this.parts);

  final String deviceId;
  final _LinkPick pick;
  final List<_LinkTailPart> parts;

  /// The first part the phone has not confirmed.
  int next = 0;
  bool sending = false;
}

/// A command sent to a phone that answers, waiting for that answer.
class _PendingCommand {
  _PendingCommand(this.deviceId, this.message, {this.late});

  final String deviceId;
  final Map<String, dynamic> message;
  final void Function(LinkCommandResult result)? late;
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
/// phone is connected or chosen, or file changes remain available to review.
final linkDevicesAvailableProvider = Provider<bool>(
  (ref) => ref.watch(
    linkDesktopHostProvider.select(
      (state) =>
          state.running &&
          (state.clients.isNotEmpty ||
              state.libraryJobs.isNotEmpty ||
              state.chosenPhone != null),
    ),
  ),
);
