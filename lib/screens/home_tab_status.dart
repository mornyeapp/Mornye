part of 'home_tab.dart';

/// Opens the download queue: Mornye's desktop sidebar page, otherwise the
/// Library's Downloads page.
void _openHomeDownloads(BuildContext context) {
  if (ShellNavigationService.requestLibraryLink('downloads')) return;
  pushPage<void>(
    context,
    (_) => const Scaffold(body: QueueTab(librarySection: 'downloads')),
  );
}

/// What changed since the last visit, and what a press on each part opens:
/// songs added and songs downloading. Empty while neither is true.
List<(String, VoidCallback)> _homeStatusParts(
  BuildContext context,
  WidgetRef ref,
) {
  final l10n = context.l10n;
  final arrivals = ref.watch(homeArrivalsProvider);
  // Download focus shows the queue in its own section.
  final downloading = ref.watch(playerUiEnabledProvider)
      ? ref.watch(homeActiveDownloadsProvider)
      : 0;
  return [
    if (arrivals.count > 0)
      (
        arrivals.sinceYesterday
            ? l10n.homeStatusAddedSinceYesterday(arrivals.count)
            : l10n.homeStatusAddedSinceLastVisit(arrivals.count),
        () => ShellNavigationService.requestTab(ShellTab.library),
      ),
    if (downloading > 0)
      (
        l10n.homeStatusDownloading(downloading),
        () => _openHomeDownloads(context),
      ),
  ];
}

/// One quiet line under Home's greeting with the [_homeStatusParts].
class _HomeStatusLine extends ConsumerWidget {
  const _HomeStatusLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parts = _homeStatusParts(context, ref);
    final inset = _homeDesktop(context)
        ? _homeCoversStart
        : (context.isMornye ? mornyePageMargin() : 24) +
              homeContentInset(context);
    return _HomeTabState._resizeSection(
      AppMotion.surface(context),
      parts.isEmpty
          ? const SizedBox.shrink()
          : Padding(
              // Each part's press area reaches 4 past its text.
              padding: EdgeInsetsDirectional.fromSTEB(
                inset - 4,
                0,
                inset - 4,
                4,
              ),
              child: _HomeStatusParts(parts: parts),
            ),
    );
  }
}

/// The parts at their own widths while they fit, otherwise each shortened
/// in proportion to its length.
class _HomeStatusParts extends StatelessWidget {
  const _HomeStatusParts({required this.parts});

  final List<(String, VoidCallback)> parts;

  /// The same part keeps its place by its words, so only its count rolls.
  static Key _partKey(String label) =>
      ValueKey(label.replaceAll(RegExp('[0-9]'), ''));

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Secondary text on a computer is 13 pt, as under the matched shelves.
    final desktop = _homeMornyeDesktop(context);
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontSize: desktop ? 13 : null,
      letterSpacing: desktop ? 0 : null,
    );
    const separator = ' · ';
    double widthOf(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final widths = [for (final (label, _) in parts) widthOf(label) + 8];
        final total =
            widths.fold(0.0, (sum, width) => sum + width) +
            (parts.length - 1) * widthOf(separator);
        final fits = total <= constraints.maxWidth;
        return Row(
          children: [
            for (final (index, (label, onTap)) in parts.indexed) ...[
              if (index > 0)
                ExcludeSemantics(child: Text(separator, style: style)),
              if (fits)
                _HomeStatusPart(
                  key: _partKey(label),
                  label: label,
                  style: style,
                  onTap: onTap,
                )
              else
                Flexible(
                  key: _partKey(label),
                  flex: widths[index].ceil(),
                  child: _HomeStatusPart(
                    label: label,
                    style: style,
                    onTap: onTap,
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _HomeStatusPart extends StatelessWidget {
  const _HomeStatusPart({
    super.key,
    required this.label,
    required this.style,
    required this.onTap,
  });

  final String label;
  final TextStyle? style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = RollingCountText(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (context.isMornye) {
      return CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(0, 32),
        onPressed: onTap,
        child: text,
      );
    }
    // A Material phone gives each part a full touch target.
    final phone = _homeMaterialPhone(context);
    return Semantics(
      button: true,
      child: PhonePressable(
        builder: (context, onPress) => InkWell(
          borderRadius: phone ? null : BorderRadius.circular(8),
          customBorder: phone ? const StadiumBorder() : null,
          onTap: onTap,
          onHighlightChanged: onPress,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: phone ? context.tokens.minTouchTarget : 32,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                alignment: AlignmentDirectional.centerStart,
                child: text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Download focus leads Home with the queue: the song downloading now, then
/// what waits, finished today and failed.
class _HomeDownloadsSection extends ConsumerWidget {
  const _HomeDownloadsSection({required this.inset});

  final double inset;

  /// Only while another app plays, when Home reads as a downloader.
  static bool hasContent(WidgetRef ref) => !ref.watch(playerUiEnabledProvider);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final queue = ref.watch(homeQueueSummaryProvider);
    final finishedToday = ref.watch(homeFinishedTodayProvider);
    final downloading = queue.currentId;
    final counts = [
      if (queue.paused) l10n.homeDownloadsPaused,
      if (queue.waiting > 0) l10n.homeDownloadsWaiting(queue.waiting),
      if (finishedToday > 0) l10n.homeDownloadsFinishedToday(finishedToday),
      if (queue.failed > 0) l10n.homeDownloadsFailed(queue.failed),
    ];
    void open() => _openHomeDownloads(context);
    // Nothing downloads now: one row, led by what waits when anything does.
    final waits = downloading == null && queue.active > 0 && counts.isNotEmpty;
    final rest = waits ? counts.skip(1) : counts;

    if (_homeDesktop(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HomeCoversHeading(title: l10n.libraryDownloads, onShowAll: open),
          _HomeNoteRows(
            rows: downloading != null
                ? [
                    _HomeDownloadingRow(
                      key: ValueKey(downloading),
                      itemId: downloading,
                      onTap: open,
                      showDivider: false,
                    ),
                    if (counts.isNotEmpty)
                      _HomeNoteRow(
                        icon: Icons.schedule,
                        title: counts.join(' · '),
                        onTap: open,
                      ),
                  ]
                : [
                    _HomeNoteRow(
                      icon: waits
                          ? Icons.schedule
                          : Icons.download_done_rounded,
                      title: waits ? counts.first : l10n.homeDownloadsNothing,
                      subtitle: rest.isEmpty ? null : rest.join(' · '),
                      onTap: open,
                    ),
                  ],
          ),
        ],
      );
    }

    if (_homeMornyeDesktop(context)) {
      return _HomeSection(
        title: l10n.libraryDownloads,
        inset: inset,
        onShowAll: open,
        child: _HomeDesktopRows(
          rows: downloading != null
              ? [
                  _HomeDownloadingRow(
                    key: ValueKey(downloading),
                    itemId: downloading,
                    onTap: open,
                    showDivider: false,
                  ),
                  if (counts.isNotEmpty)
                    _HomeDesktopRow(
                      icon: Icons.schedule,
                      title: counts.join(' · '),
                      onTap: open,
                    ),
                ]
              : [
                  _HomeDesktopRow(
                    icon: waits ? Icons.schedule : Icons.download_done_rounded,
                    title: waits ? counts.first : l10n.homeDownloadsNothing,
                    subtitle: rest.isEmpty ? null : rest.join(' · '),
                    onTap: open,
                  ),
                ],
        ),
      );
    }

    final List<Widget> rows;
    if (downloading != null) {
      rows = [
        _HomeDownloadingRow(
          key: ValueKey(downloading),
          itemId: downloading,
          onTap: open,
          showDivider: counts.isNotEmpty,
        ),
        if (counts.isNotEmpty)
          SettingsItem(
            title: counts.join(' · '),
            showDivider: false,
            onTap: open,
          ),
      ];
    } else {
      rows = [
        SettingsItem(
          icon: waits ? Icons.schedule : Icons.download_done_rounded,
          title: waits ? counts.first : l10n.homeDownloadsNothing,
          subtitle: rest.isEmpty ? null : rest.join(' · '),
          showDivider: false,
          onTap: open,
        ),
      ];
    }
    return _HomeSection(
      title: l10n.libraryDownloads,
      inset: inset,
      onShowAll: open,
      child: SettingsGroup(
        margin: EdgeInsets.zero,
        connected: true,
        children: rows,
      ),
    );
  }
}

/// The song downloading now. It follows progress samples on its own, and
/// only when the shown percentage changes, so the sections above keep still.
class _HomeDownloadingRow extends ConsumerWidget {
  const _HomeDownloadingRow({
    super.key,
    required this.itemId,
    required this.onTap,
    required this.showDivider,
  });

  final String itemId;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(
      downloadQueueLookupProvider.select(
        (lookup) => homeDownloadingSong(lookup, itemId),
      ),
    );
    if (item == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final finalizing = item.finalizing;
    final state = finalizing
        ? l10n.queueFinalizingDownload
        : item.percent > 0
        ? '${item.percent}%'
        : l10n.queueDownloadStarting;
    final subtitle = item.artist.isEmpty ? state : '${item.artist} · $state';
    if (_homeDesktop(context)) {
      return RepaintBoundary(
        child: _HomeNoteRow(
          icon: Icons.downloading_rounded,
          title: item.title,
          subtitle: subtitle,
          progress: finalizing ? 1 : item.percent / 100,
          onTap: onTap,
        ),
      );
    }
    if (_homeMornyeDesktop(context)) {
      return RepaintBoundary(
        child: _HomeDesktopRow(
          icon: Icons.downloading_rounded,
          title: item.title,
          subtitle: subtitle,
          onTap: onTap,
          footer: _HomeDesktopProgress(
            value: finalizing ? 1 : item.percent / 100,
            semanticsLabel: item.title,
          ),
        ),
      );
    }
    return RepaintBoundary(
      child: SettingsItem(
        icon: Icons.downloading_rounded,
        title: item.title,
        subtitle: subtitle,
        showDivider: showDivider,
        onTap: onTap,
        footer: AppProgressIndicator.linear(
          wavy: false,
          value: finalizing ? 1 : item.percent / 100,
          minHeight: 4,
          borderRadius: BorderRadius.circular(2),
          semanticsLabel: item.title,
        ),
      ),
    );
  }
}
