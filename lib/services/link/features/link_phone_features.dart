import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/providers/deleted_library_files.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_leftovers_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_auto_keep.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_download_partials.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_library_lookup.dart';
import 'package:mornye/services/link/features/link_library_jobs_client.dart';
import 'package:mornye/services/link/features/link_metadata_update.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_files.dart';
import 'package:mornye/services/link/features/link_phone_library.dart';
import 'package:mornye/services/link/features/link_phone_library_sync.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_phone_receiver.dart';
import 'package:mornye/services/link/features/link_phone_sender.dart';
import 'package:mornye/services/link/features/link_phone_session.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/features/link_upload_transcode.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_lyrics_translations.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/services/lyrics_translation_sharing.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/share_intent_service.dart';
import 'package:mornye/services/system_volume_service.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/file_access.dart';

export 'package:mornye/services/link/features/link_phone_client.dart';

/// Opens a link the way a link shared to the app opens: through
/// [ShareIntentService.injectUrl], which `MainShell` handles like any shared
/// URL (Search tab, metadata lookup, error snackbars).
final linkOpenUrlProvider = Provider<LinkOpenUrl>(
  (ref) => ShareIntentService().injectUrl,
);

/// The phone's downloads and Library for resolving desktop tracks.
final linkLibraryLookupProvider = Provider<LinkLibraryLookup>(
  (ref) => LinkDatabaseLookup(
    history: () => ref.read(downloadHistoryProvider.notifier),
    library: ref.watch(musicPlayerRuntimeProvider).dependencies.libraryDatabase,
    includeLibrary: () => ref.read(settingsProvider).localLibraryEnabled,
  ),
);

/// The phone's player as the link features drive it.
final linkPhonePlayerProvider = Provider<LinkPhonePlayer>(
  (ref) => LinkMusicPhonePlayer(
    runtime: ref.watch(musicPlayerRuntimeProvider),
    // This phone's own player, also while the desktop plays in its place.
    controller: MusicPlayerController(
      runtime: ref.watch(musicPlayerRuntimeProvider),
    ),
    writeVolume: ref.watch(systemVolumeWriterProvider),
    volumeChanges: SystemVolumeService.instance.changes,
    writeAutoplay: (enabled) =>
        ref.read(settingsProvider.notifier).setAutoplay(enabled),
    writeAutoMix: (enabled) =>
        ref.read(settingsProvider.notifier).setAutoMix(enabled),
  ),
);

/// Queue item refs for the paired desktop, remembered for its session.
final linkTrackRefCacheProvider = Provider<LinkTrackRefCache>((ref) {
  final pairedServers = ref.watch(
    linkClientControllerProvider.select((state) => state.servers),
  );
  final servers = {for (final server in pairedServers) server.serverId: server};
  return LinkTrackRefCache(
    lookup: ref.watch(linkLibraryLookupProvider),
    server: ref.watch(linkPhoneClientProvider)?.server,
    servers: servers,
  );
});

final linkTrackResolverProvider = Provider<LinkTrackResolver>((ref) {
  final pairedServers = ref.watch(
    linkClientControllerProvider.select((state) => state.servers),
  );
  final servers = {for (final server in pairedServers) server.serverId: server};
  return LinkTrackResolver(
    lookup: ref.watch(linkLibraryLookupProvider),
    server: ref.watch(linkPhoneClientProvider)?.server,
    servers: servers,
  );
});

/// Sends this phone's song files to the paired desktop. One instance for the
/// app, so a new handoff stops the uploads of the one before.
final linkPhoneFilesProvider = Provider<LinkPhoneFiles>(
  (ref) => LinkPhoneFiles(
    acquireTransfer: NotificationService().acquireLinkTransferWork,
    transcoder: FFmpegLinkUploadTranscoder(),
    // Read at each upload, so a change applies to the next song.
    compress: () => ref.read(linkPhoneOptionsProvider).compressUploads,
  ),
);

/// Handoff with the paired desktop, or null when none is paired.
final linkHandoffProvider = Provider<LinkHandoff?>((ref) {
  final client = ref.watch(linkPhoneClientProvider);
  if (client == null) return null;
  return LinkHandoff(
    client: client,
    player: ref.watch(linkPhonePlayerProvider),
    refs: ref.watch(linkTrackRefCacheProvider),
    resolver: ref.watch(linkTrackResolverProvider),
    files: ref.watch(linkPhoneFilesProvider),
    isCharging: PlatformBridge.isCharging,
  );
});

/// Whether the download history holds [id] and its file is still there.
Future<bool> linkHistoryFileExists(String id) async {
  final json = await HistoryDatabase.instance.getById(id);
  final path = json?['filePath'];
  return path is String && await fileExists(path);
}

/// Downloads from a desktop that broke off, in the cache folder.
final _linkDownloadPartials = LinkDownloadPartials(
  () async =>
      Directory(p.join((await getTemporaryDirectory()).path, 'link_partial')),
);

/// How long the session to the paired desktop has been up, for its kept
/// downloads (contract 13.9); one per client, whatever else rebuilds.
final _linkSessionUptimeProvider = Provider<LinkSessionUptime?>((ref) {
  final client = ref.watch(linkPhoneClientProvider);
  if (client == null) return null;
  final uptime = LinkSessionUptime(client);
  ref.onDispose(uptime.dispose);
  return uptime;
});

/// Saves the paired desktop's songs to this phone, or null when none is
/// paired. A transfer keeps the saver, and so the folder settings, it was
/// queued with.
final linkOfflineSaverProvider = Provider<LinkOfflineSaver?>((ref) {
  final client = ref.watch(linkPhoneClientProvider);
  if (client == null) return null;
  final connectionId = client.server.connectionId;
  // Captured rather than read through `ref` later: a run outlives a rebuild
  // of this provider.
  final history = ref.watch(downloadHistoryProvider.notifier);
  final session = ref.watch(_linkSessionUptimeProvider);
  return LinkOfflineSaver(
    serverId: client.server.serverId,
    openTransport: () => LinkSubsonicTransport(
      connectionId: connectionId,
      serverId: client.server.serverId,
      session: session,
      // Only a desktop that versions its downloads has a part go on.
      partials:
          linkHostHasTransferFeature(
            client.server.features,
            LinkTransferFeatures.downloadResume,
          )
          ? _linkDownloadPartials
          : null,
    ),
    destination: LinkDownloadFolderDestination(ref.watch(settingsProvider)),
    record: history.saveOfflineCopy,
    existsOrigin: (origin) async {
      final row = await HistoryDatabase.instance.findOfflineCopy(origin);
      return row != null && await fileExists(row['filePath'] as String);
    },
    temporaryDirectory: getTemporaryDirectory,
    exists: linkHistoryFileExists,
  );
});

/// Brings the connected host's tags to the copies saved from it, or null
/// when no host is connected.
final linkMetadataUpdaterProvider = Provider<LinkMetadataUpdater?>((ref) {
  final client = ref.watch(linkPhoneClientProvider);
  if (client == null) return null;
  final server = client.server;
  final history = ref.watch(downloadHistoryProvider.notifier);
  return LinkMetadataUpdater(
    name: linkDesktopName(client),
    collector: LinkMetadataCollector(
      server: server,
      copies: () async => [
        for (final row in await HistoryDatabase.instance.getAll())
          DownloadHistoryItem.fromJson(row),
      ],
      computerSongs: () => linkComputerCatalog(server),
    ),
    applier: LinkMetadataApplier(
      artistTagMode: () => artistTagModeForExistingTags(
        ref.read(settingsProvider).artistTagMode,
      ),
      record: (item) => history.updateMetadataForItem(
        id: item.id,
        trackName: item.trackName,
        artistName: item.artistName,
        albumName: item.albumName,
        albumArtist: item.albumArtist,
        isrc: item.isrc,
        trackNumber: item.trackNumber,
        discNumber: item.discNumber,
        releaseDate: item.releaseDate,
        genre: item.genre,
        hasLyrics: item.hasLyrics ? true : null,
      ),
    ),
  );
});

/// What a transfer with the paired desktop is called in its snackbar and
/// notification: "Saving 12 songs from Studio PC", or the song's title when
/// there is one.
String linkTransferTitle(AppLocalizations l10n, LinkTransfer transfer) {
  final count = transfer.entries.length;
  final title = count == 1 ? transfer.entries.single.title : '';
  return transfer.direction == LinkTransferDirection.incoming
      ? l10n.linkTransferPhoneReceiving(count, title, transfer.peerName)
      : l10n.linkSendSending(count, title, transfer.peerName);
}

/// How far [transfer] is, and "3/12 • Song" for the one being copied.
({int percent, String body}) linkTransferProgress(LinkTransfer transfer) {
  final index = transfer.status.index;
  final total = transfer.entries.length;
  return (
    percent: (transfer.status.fraction * 100).floor(),
    body: total > 1 && index < total
        ? '${index + 1}/$total • ${transfer.entries[index].title}'
        : '',
  );
}

/// Keeps a transfer with the paired desktop running while the app is in the
/// background (Android's foreground service, an iOS background task). Tests
/// override it.
final linkTransferWorkProvider = Provider<LinkTransferWork>((ref) {
  final notifications = NotificationService();
  return (transfer) async {
    final incoming = transfer.direction == LinkTransferDirection.incoming;
    final kind = 'link_transfer_${incoming ? 'in_' : ''}${transfer.id}';
    final l10n = appLocalizationsFor(ref.read(settingsProvider).locale);
    final title = linkTransferTitle(l10n, transfer);
    await notifications.beginBackgroundWork(
      kind,
      title: title,
      onCancel: () =>
          ref.read(linkTransfersProvider.notifier).cancel(transfer.id),
    );
    var shown = '';
    final progress = ref.listen(linkTransfersProvider, (_, _) {
      final now = ref.read(linkTransfersProvider.notifier).byId(transfer.id);
      if (now == null || !now.active) return;
      final (:percent, :body) = linkTransferProgress(now);
      if (shown == '$percent $body') return;
      shown = '$percent $body';
      unawaited(
        notifications.showWorkProgress(
          kind,
          title: title,
          body: body,
          progress: percent,
        ),
      );
    });
    return () {
      progress.close();
      return notifications.endBackgroundWork(kind);
    };
  };
});

/// Receives the paired desktop's songs on this phone, for the app's
/// lifetime: "Save to this phone" and the desktop's `transfers.offer` queue
/// here and run one at a time.
final linkPhoneReceiverProvider = Provider<LinkPhoneReceiver>((ref) {
  final receiver = LinkPhoneReceiver(
    transfers: ref.watch(linkTransfersProvider.notifier),
    saver: () => ref.read(linkOfflineSaverProvider),
    acquireWork: ref.watch(linkTransferWorkProvider),
    allows: linkComputerAllowsFrom(ref),
    // An offer made before the choices are read waits for them.
    ready: () =>
        ref.read(linkComputerPermissionsProvider.notifier).ensureLoaded(),
  );
  ref.listen(
    linkPhoneClientProvider,
    (_, client) => receiver.attach(client),
    fireImmediately: true,
  );
  ref.onDispose(receiver.dispose);
  return receiver;
});

/// Sends this phone's songs to the paired desktop, for the app's lifetime.
final linkPhoneSenderProvider = Provider<LinkPhoneSender>((ref) {
  final sender = LinkPhoneSender(
    transfers: ref.watch(linkTransfersProvider.notifier),
    acquireWork: ref.watch(linkTransferWorkProvider),
  );
  ref.listen(
    linkPhoneClientProvider,
    (_, client) => sender.attach(client),
    fireImmediately: true,
  );
  ref.onDispose(sender.dispose);
  return sender;
});

/// Whether a transfer with the paired desktop runs or waits. The app root
/// keeps the session connected in the background meanwhile, so the desktop
/// can still ask for this phone's files and hear the status.
final linkPhoneTransfersActiveProvider = Provider<bool>(
  (ref) => ref.watch(
    linkTransfersProvider.select(
      (transfers) => transfers.any((transfer) => transfer.active),
    ),
  ),
);

/// What this phone's song list for the paired desktop depends on: finished
/// downloads, scans and whether scanned sources show in the Library. Tests
/// override it.
final linkPhoneLibraryRevisionProvider = Provider<LinkPhoneLibraryRevision>(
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

/// Pages the phone's Library Songs rows for the paired desktop. Tests
/// override it.
final linkPhoneLibraryRowsProvider = Provider<LinkPhoneRowLoader>(
  (ref) => LibraryDatabase.instance.getQueueTrackPageResult,
);

/// This phone's songs as paired computers list them, built once for all of
/// them; an empty list unless [shared].
final _linkPhoneSongsProvider = Provider.family<LinkPhoneLibrary, bool>((
  ref,
  shared,
) {
  late LinkPhoneLibraryRevision revision;
  ref.listen(
    linkPhoneLibraryRevisionProvider,
    (_, next) => revision = next,
    fireImmediately: true,
  );
  return LinkPhoneLibrary(
    revision: () => revision,
    loadPage: shared
        ? ref.watch(linkPhoneLibraryRowsProvider)
        : (_) async => const QueueLibraryDbPage(rows: [], nextCursor: null),
  );
});

/// [linkPhoneLibraryForProvider] of the computer this phone's Link features
/// talk to. Null while no desktop is paired.
final linkPhoneLibraryProvider = Provider<LinkPhoneLibraryPublisher?>((ref) {
  final serverId = ref.watch(
    linkPhoneClientProvider.select((client) => client?.server.serverId),
  );
  return serverId == null
      ? null
      : ref.watch(linkPhoneLibraryForProvider(serverId));
});

/// Keeps [linkPhoneLibraryForProvider] running for every paired computer:
/// each one shows what this phone plays, so each needs its songs and covers.
final linkPhoneLibrariesProvider = Provider<void>((ref) {
  final servers = ref.watch(
    linkClientControllerProvider.select((state) => state.servers),
  );
  for (final server in servers) {
    // A phone shared with others keeps no list of another phone's songs.
    if (!server.isPhone) {
      ref.watch(linkPhoneLibraryForProvider(server.serverId));
    }
  }
});

/// Puts this phone's songs in the Library of paired computer [serverId]:
/// sends the list while connected and again after the Library changes, and
/// uploads a song when the computer plays it. With sharing off it sends an
/// empty list, which takes them out. Null while it is not paired.
final linkPhoneLibraryForProvider = Provider.autoDispose
    .family<LinkPhoneLibraryPublisher?, String>((ref, serverId) {
      final client = ref.watch(linkPairedClientProvider(serverId));
      final options = ref.watch(linkPhoneOptionsProvider);
      // Null until loaded; false keeps this phone's songs from this computer.
      final shown = ref.watch(
        linkComputerPermissionsProvider.select(
          (computers) => computers.loaded
              ? computers.allows(serverId, LinkPermission.catalog)
              : null,
        ),
      );
      if (!isLinkPhonePlatform ||
          client == null ||
          !options.loaded ||
          shown == null) {
        return null;
      }
      final library = ref.watch(
        _linkPhoneSongsProvider(options.shareSongs && shown),
      );
      final publisher = LinkPhoneLibraryPublisher(
        client: client,
        library: library,
      );
      final container = ref.container;
      final sender = ref.watch(linkPhoneSenderProvider);
      final requests = LinkPhoneFileRequests(
        client: client,
        library: library,
        files: ref.watch(linkPhoneFilesProvider),
        // Transfers go to the active computer; no other may take their files.
        offered: (name) =>
            ref.mounted && identical(ref.read(linkPhoneClientProvider), client)
            ? sender.fileNamed(name)
            : null,
        deleteSharedFile: options.shareSongs
            ? (path) async {
                if (!await container.read(songLeftoversProvider).delete(path)) {
                  return false;
                }
                await removeDeletedLibraryFileEntries(container, [path]);
                publisher.publish();
                return true;
              }
            : null,
        allows: linkComputerAllowsFrom(ref),
      );
      ref.listen(
        linkPhoneLibraryRevisionProvider,
        (_, _) => publisher.libraryChanged(),
      );
      publisher.start();
      requests.start();
      ref.onDispose(() {
        publisher.dispose();
        requests.dispose();
      });
      return publisher;
    });

/// The phone's side of the paired desktop's session, for the app's
/// lifetime: watched at the app root on phones, it reports this phone's
/// player to the desktop, applies the desktop's `command` and `open`
/// messages and keeps [linkPhoneLibrariesProvider] and the song transfers
/// running. Null while no desktop is paired.
final linkPhoneFeaturesProvider = Provider<LinkPhoneSession?>((ref) {
  ref.listen(linkLibraryJobsProvider, (_, _) {});
  ref.listen(linkPhoneLibraryProvider, (_, _) {});
  ref.listen(linkPhoneLibrariesProvider, (_, _) {});
  ref.listen(linkPhoneReceiverProvider, (_, _) {});
  ref.listen(linkPhoneSenderProvider, (_, _) {});
  ref.listen(linkAutoKeepProvider, (_, _) {});
  ref.listen(linkPhoneOtherSessionsProvider, (_, _) {});
  final client = ref.watch(linkPhoneClientProvider);
  final handoff = ref.watch(linkHandoffProvider);
  final computersLoaded = ref.watch(
    linkComputerPermissionsProvider.select((computers) => computers.loaded),
  );
  if (client == null || handoff == null || !computersLoaded) return null;
  return _startPhoneSession(ref, handoff, active: true);
});

/// Every host uses the same permission and queue-lock checks. Only the
/// destination can switch this phone's player to its desktop player.
LinkPhoneSession _startPhoneSession(
  Ref ref,
  LinkHandoff handoff, {
  required bool active,
}) {
  final client = handoff.client;
  final session = LinkPhoneSession(
    client: client,
    player: handoff.player,
    refs: handoff.refs,
    handoff: handoff,
    openUrl: ref.watch(linkOpenUrlProvider),
    allows: linkComputerAllowsFrom(ref),
    letsRelay: (server) => ref
        .read(linkComputerPermissionsProvider)
        .allows(
          server.serverId,
          LinkPermission.relay,
          phoneHost: server.isPhone,
        ),
    queueLocked: () => ref.read(settingsProvider).queueLocked,
    lyricsTranslations: !active
        ? null
        : LinkLyricsTranslations(
            sharing: ref.watch(lyricsTranslationSharingProvider),
            send: (message, _) {
              if (client.connectionState == LinkConnectionState.connected) {
                client.send(message);
              }
            },
          ),
    onDesktopPlaybackStarted: !active
        ? null
        : () {
            if (ref.mounted) {
              ref.read(linkPlaysOnDesktopProvider.notifier).set(true);
            }
          },
  )..start();
  ref.listen(settingsProvider.select((s) => (s.autoplay, s.autoMix)), (_, _) {
    scheduleMicrotask(() {
      if (ref.mounted) session.pushState();
    });
  });
  // The host reads from it whether it may hand this phone's queue on.
  ref.listen(linkComputerPermissionsProvider, (_, _) {
    session.announceAllows();
  });
  ref.onDispose(session.dispose);
  return session;
}

/// The phone's side of the session with paired computer [serverId] when it
/// is not the one [linkPhoneFeaturesProvider] talks to: that computer lists
/// this phone too, so it hears what the phone plays and may steer it ("Play
/// on iPhone" there). Without it the phone reports to the active computer
/// alone, and the other one shows a stale phone that ignores its commands.
/// Hand-offs it asks for go to that computer, through its own session.
final linkPhoneOtherSessionProvider = Provider.autoDispose
    .family<LinkPhoneSession?, String>((ref, serverId) {
      if (!isLinkPhonePlatform) return null;
      final client = ref.watch(linkClientForServerProvider(serverId));
      final active = ref.watch(
        linkPhoneClientProvider.select(
          (current) => current?.server.serverId == serverId,
        ),
      );
      final loaded = ref.watch(
        linkComputerPermissionsProvider.select((s) => s.loaded),
      );
      if (client == null || active || !loaded) return null;
      final handoff = LinkHandoff(
        client: client,
        player: ref.watch(linkPhonePlayerProvider),
        refs: ref.watch(linkTrackRefCacheProvider),
        resolver: ref.watch(linkTrackResolverProvider),
        files: ref.watch(linkPhoneFilesProvider),
        isCharging: PlatformBridge.isCharging,
      );
      return _startPhoneSession(ref, handoff, active: false);
    });

/// Keeps [linkPhoneOtherSessionProvider] running for every paired computer.
final linkPhoneOtherSessionsProvider = Provider<void>((ref) {
  final servers = ref.watch(
    linkClientControllerProvider.select((state) => state.servers),
  );
  for (final server in servers) {
    ref.watch(linkPhoneOtherSessionProvider(server.serverId));
  }
});
