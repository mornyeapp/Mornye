import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/settings/link_settings_page.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/link_text_input_dialog.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_download_job_page.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_source.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Which downloads the Downloads page shows: this device's, or the download
/// server's. The Devices sheet's "Show all" picks the server.
class LinkDownloadsShowServer extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool server) => state = server;
}

final linkDownloadsShowServerProvider =
    NotifierProvider<LinkDownloadsShowServer, bool>(
      LinkDownloadsShowServer.new,
    );

/// Whether the Downloads page offers its Server segment: a paired computer
/// downloads.
final linkServerDownloadsAvailableProvider = Provider<bool>(
  (ref) => ref.watch(linkServerDownloadHostsProvider).isNotEmpty,
);

/// "This device | Server" at the top of the Downloads page.
class LinkDownloadsSegment extends ConsumerWidget {
  const LinkDownloadsSegment({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final server = ref.watch(linkDownloadsShowServerProvider);
    void choose(bool value) =>
        ref.read(linkDownloadsShowServerProvider.notifier).set(value);
    final labels = [l10n.serverDownloadsThisDevice, l10n.serverDownloadsServer];
    final inset = 16 + wideListInset(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
      child: Semantics(
        key: const ValueKey('server-downloads-segment'),
        label: l10n.serverDownloadsSegments,
        container: true,
        child: context.isMornye
            ? MornyeSegmentedControl(
                labels: labels,
                selectedIndex: server ? 1 : 0,
                onChanged: (index) => choose(index == 1),
              )
            : SegmentedButton<bool>(
                showSelectedIcon: false,
                expandedInsets: EdgeInsets.zero,
                segments: [
                  ButtonSegment(value: false, label: Text(labels[0])),
                  ButtonSegment(value: true, label: Text(labels[1])),
                ],
                selected: {server},
                onSelectionChanged: (value) => choose(value.first),
              ),
      ),
    );
  }
}

/// Opens the Downloads page on its Server segment: the shell's Downloads
/// page where it has one, else a pushed one. Only [context] is needed, so it
/// works from a snack bar action or a sheet that has just closed, as long as
/// [context] is still mounted (the root navigator's, say).
void openServerDownloadsSection(BuildContext context) {
  ProviderScope.containerOf(
    context,
    listen: false,
  ).read(linkDownloadsShowServerProvider.notifier).set(true);
  if (ShellNavigationService.requestLibraryLink('downloads')) return;
  unawaited(
    pushPage<void>(
      context,
      (_) => const Scaffold(body: QueueTab(librarySection: 'downloads')),
    ),
  );
}

/// The Server segment of the Downloads page, as slivers: the download host
/// and its state, paste link and search, then its jobs.
class LinkServerDownloadsSection extends ConsumerWidget {
  const LinkServerDownloadsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hosts = ref.watch(linkServerDownloadHostsProvider);
    final hostId = ref.watch(linkServerDownloadHostProvider);
    final host = hosts.where((h) => h.serverId == hostId).firstOrNull;
    final inset = wideListInset(context);
    if (host == null) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        sliver: const SliverToBoxAdapter(child: _NoHost()),
      );
    }
    final downloads = ref.watch(linkServerDownloadsProvider(host.serverId));
    final finished = [
      for (final job in downloads.jobs)
        if (job.finished) job.id,
    ];
    final connected = downloads.connection == LinkConnectionState.connected;
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final name = linkServerName(host);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: _HostHeader(
              host: host,
              hosts: hosts,
              connection: downloads.connection,
            ),
          ),
          SliverToBoxAdapter(
            child: _Actions(
              host: host,
              enabled: connected,
              onRemoveCompleted: finished.isEmpty
                  ? null
                  : () => ref
                        .read(linkServerDownloadActionsProvider(host.serverId))
                        .hide(finished),
            ),
          ),
          if (connected && !downloads.supportsJobs)
            SliverToBoxAdapter(
              child: Padding(
                key: const ValueKey('server-downloads-old-host'),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  l10n.serverDownloadsOldHost(name),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          if (downloads.loading && downloads.jobs.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: AppProgressIndicator.circular()),
              ),
            )
          else if (downloads.jobs.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                key: const ValueKey('server-downloads-empty'),
                padding: const EdgeInsets.all(32),
                child: Center(
                  child: Text(
                    l10n.serverDownloadsEmpty(name),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ),
            )
          else
            SliverToBoxAdapter(
              child: SettingsGroup(
                children: [
                  for (final (i, job) in downloads.jobs.indexed)
                    LinkServerDownloadJobRow(
                      key: ValueKey('server-download-job-${job.id}'),
                      job: job,
                      serverId: host.serverId,
                      actions: downloads.supportsJobs && connected,
                      showDivider: i < downloads.jobs.length - 1,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// No computer downloads: says how to get one, with a way to pair.
class _NoHost extends StatelessWidget {
  const _NoHost();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('server-downloads-no-host'),
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
      child: Column(
        children: [
          AppIcon(
            context.isMornye ? CupertinoIcons.desktopcomputer : Icons.dns,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            l10n.serverDownloadsNoHost,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.serverDownloadsNoHostBody,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const ValueKey('server-downloads-pair'),
            onPressed: () =>
                pushPage<void>(context, (_) => const LinkSettingsPage()),
            child: Text(l10n.serverDownloadsPair),
          ),
        ],
      ),
    );
  }
}

/// The download host: its name, a dot for its connection and, with more
/// than one, a way to pick another.
class _HostHeader extends ConsumerWidget {
  const _HostHeader({
    required this.host,
    required this.hosts,
    required this.connection,
  });

  final LinkServerRecord host;
  final List<LinkServerRecord> hosts;
  final LinkConnectionState connection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final (status, color) = switch (connection) {
      LinkConnectionState.connected => (
        l10n.linkConnectionConnected,
        const Color(0xFF34C759),
      ),
      LinkConnectionState.connecting => (
        l10n.serverDownloadsReconnecting,
        const Color(0xFFFF9F0A),
      ),
      LinkConnectionState.disconnected => (
        l10n.serverDownloadsOffline,
        Theme.of(context).colorScheme.outline,
      ),
    };
    return SettingsGroup(
      children: [
        SettingsItem(
          key: const ValueKey('server-downloads-host'),
          icon: Icons.dns,
          title: linkServerName(host),
          titleTrailing: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Container(
              key: ValueKey('server-downloads-dot-${connection.name}'),
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          subtitle: status,
          trailing: hosts.length > 1
              ? TextButton(
                  key: const ValueKey('server-downloads-change-host'),
                  onPressed: () => _chooseHost(context, ref),
                  child: Text(l10n.serverDownloadsChangeHost),
                )
              : const SizedBox.shrink(),
          showDivider: false,
        ),
      ],
    );
  }

  Future<void> _chooseHost(BuildContext context, WidgetRef ref) =>
      showAppBottomSheet<void>(
        context: context,
        title: context.l10n.serverDownloadsChangeHost,
        builder: (sheetContext) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetOptions(
              children: [
                for (final option in hosts)
                  AppSheetOption(
                    key: ValueKey('server-downloads-host-${option.serverId}'),
                    leading: const AppIcon.adaptive(Icons.dns),
                    title: Text(linkServerName(option)),
                    trailing: option.serverId == host.serverId
                        ? const AppIcon.adaptive(Icons.check)
                        : null,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      linkChooseServerDownloadHost(ref, option.serverId);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
}

/// Paste link, Search to download and, with finished jobs, Remove completed.
class _Actions extends ConsumerWidget {
  const _Actions({
    required this.host,
    required this.enabled,
    required this.onRemoveCompleted,
  });

  final LinkServerRecord host;
  final bool enabled;
  final VoidCallback? onRemoveCompleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mornye = context.isMornye;
    Widget button(
      String key,
      IconData icon,
      IconData mornyeIcon,
      String label,
      VoidCallback? onPressed,
    ) => FilledButton.tonalIcon(
      key: ValueKey(key),
      onPressed: onPressed,
      icon: AppIcon(mornye ? mornyeIcon : icon, size: 18),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Wrap(
        spacing: context.tokens.gapSm,
        runSpacing: context.tokens.gapSm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          button(
            'server-downloads-paste',
            Icons.content_paste,
            CupertinoIcons.doc_on_clipboard,
            l10n.serverDownloadsPasteLink,
            enabled ? () => unawaited(_pasteLink(context, ref)) : null,
          ),
          button(
            'server-downloads-search',
            Icons.search,
            CupertinoIcons.search,
            l10n.serverDownloadsSearch,
            ShellNavigationService.requestSearch,
          ),
          if (onRemoveCompleted != null)
            TextButton(
              key: const ValueKey('server-downloads-remove-completed'),
              onPressed: onRemoveCompleted,
              child: Text(l10n.serverDownloadsRemoveCompleted),
            ),
        ],
      ),
    );
  }

  Future<void> _pasteLink(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final url = await showLinkTextInputDialog(
      context,
      title: l10n.serverDownloadsPasteLinkTitle(linkServerName(host)),
      label: l10n.serverDownloadsLinkLabel,
      hint: 'https://',
      confirmLabel: l10n.serverDownloadsDownload,
      keyboardType: TextInputType.url,
    );
    if (url == null || url.isEmpty || !context.mounted) return;
    await linkDownloadOnDesktop(context, ref, linkDownloadUrlBody(url));
  }
}

/// One job: its cover, title, how far it got, the track it downloads, its
/// error and the actions its state allows. A tap lists its tracks.
class LinkServerDownloadJobRow extends ConsumerWidget {
  const LinkServerDownloadJobRow({
    super.key,
    required this.job,
    required this.serverId,
    required this.actions,
    this.showDivider = true,
  });

  final LinkDownloadJob job;
  final String serverId;

  /// The host controls its jobs and is connected.
  final bool actions;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    final details = [
      l10n.serverDownloadsProgress(job.done, job.total),
      linkDownloadJobStatus(l10n, job),
      if (job.failed > 0) l10n.serverDownloadsFailedCount(job.failed),
    ].join(' · ');
    final error = job.error;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    Widget action(
      String name,
      IconData icon,
      IconData mornyeIcon,
      String tooltip,
      Future<void> Function(LinkServerDownloadActions actions) run,
    ) => AppIconButton(
      key: ValueKey('server-download-$name-${job.id}'),
      icon: AppIcon(mornye ? mornyeIcon : icon),
      tooltip: tooltip,
      onPressed: () => unawaited(_run(context, ref, run)),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => pushPage<void>(
            context,
            (_) => LinkServerDownloadJobPage(serverId: serverId, job: job),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                _JobCover(cover: job.cover, kind: job.kind),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        job.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: secondary,
                      ),
                      if (job.status == 'downloading' && job.current.isNotEmpty)
                        Text(
                          l10n.serverDownloadsCurrent(job.current),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: secondary,
                        ),
                      if (error != null &&
                          error.isNotEmpty &&
                          job.status != 'cancelled')
                        Text(
                          error,
                          key: ValueKey('server-download-error-${job.id}'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.error,
                          ),
                        ),
                      if (!job.finished) ...[
                        const SizedBox(height: 6),
                        AppProgressIndicator.linear(
                          value: job.progress,
                          trackColor: colors.surfaceContainerHighest,
                        ),
                      ],
                    ],
                  ),
                ),
                if (actions && job.canPause)
                  action(
                    'pause',
                    Icons.pause,
                    CupertinoIcons.pause_fill,
                    l10n.actionPause,
                    (a) => a.pause(job.id),
                  ),
                if (actions && job.canResume)
                  action(
                    'resume',
                    Icons.play_arrow,
                    CupertinoIcons.play_fill,
                    l10n.actionResume,
                    (a) => a.resume(job.id),
                  ),
                if (actions && job.canRetry)
                  action(
                    'retry',
                    Icons.refresh,
                    CupertinoIcons.arrow_clockwise,
                    l10n.dialogRetry,
                    (a) => a.retry(job.id),
                  ),
                if (actions && job.canCancel)
                  action(
                    'cancel',
                    Icons.close,
                    CupertinoIcons.xmark,
                    l10n.actionCancel,
                    (a) => a.cancel(job.id),
                  ),
              ],
            ),
          ),
        ),
        if (showDivider)
          Divider(height: 1, indent: 76, color: colors.outlineVariant),
      ],
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(LinkServerDownloadActions actions) run,
  ) async {
    try {
      await run(ref.read(linkServerDownloadActionsProvider(serverId)));
    } on Object {
      if (!context.mounted) return;
      final host = ref
          .read(linkServerDownloadHostsProvider)
          .where((h) => h.serverId == serverId)
          .firstOrNull;
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.linkRequestFailed(
            host == null ? 'Mornye' : linkServerName(host),
          ),
        ),
      );
    }
  }
}

/// The words for a job's [LinkDownloadJob.status].
String linkDownloadJobStatus(AppLocalizations l10n, LinkDownloadJob job) =>
    switch (job.status) {
      'downloading' => l10n.linkDownloadStatusDownloading,
      'paused' => l10n.serverDownloadsStatusPaused,
      'completed' => l10n.linkDownloadStatusDone,
      'failed' => l10n.linkDownloadStatusFailed,
      'cancelled' => l10n.serverDownloadsStatusCancelled,
      _ => l10n.linkDownloadStatusQueued,
    };

class _JobCover extends StatelessWidget {
  const _JobCover({required this.cover, required this.kind});

  final String cover;
  final String kind;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = context.tokens.borderRadiusThumb;
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: radius,
      ),
      child: Center(
        child: AppIcon.adaptive(switch (kind) {
          'album' => Icons.album,
          'playlist' => Icons.queue_music,
          'artist' => Icons.person,
          _ => Icons.music_note,
        }, color: colors.onSurfaceVariant),
      ),
    );
    return SizedBox.square(
      dimension: 48,
      child: cover.isEmpty
          ? fallback
          : ClipRRect(
              borderRadius: radius,
              child: CachedCoverImage(
                imageUrl: cover,
                fit: BoxFit.cover,
                memCacheWidth: (48 * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                placeholder: (context, _) => ShimmerLoading(
                  child: ColoredBox(color: colors.surfaceContainerHighest),
                ),
                errorWidget: (context, _, _) => fallback,
              ),
            ),
    );
  }
}
