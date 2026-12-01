import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// The name of a store [category], as its filter and detail page say it.
String repoCategoryLabel(BuildContext context, String category) {
  final l10n = context.l10n;
  return switch (category) {
    RepoCategory.metadata => l10n.storeCategoryMetadata,
    RepoCategory.download => l10n.storeCategoryDownload,
    RepoCategory.utility => l10n.storeCategoryUtility,
    RepoCategory.lyrics => l10n.storeCategoryLyrics,
    RepoCategory.integration => l10n.storeCategoryIntegration,
    _ => category,
  };
}

/// The store categories in the order of the filter control.
const repoCategoryOrder = [
  RepoCategory.metadata,
  RepoCategory.download,
  RepoCategory.utility,
  RepoCategory.lyrics,
  RepoCategory.integration,
];

/// The store as a Mornye computer lists it: a 15 pt heading per category over
/// rows in up to three columns, hairlines between them, on the page itself.
/// Without [headings] (one category chosen) the rows stand alone.
List<Widget> repoDesktopCatalogSlivers(
  BuildContext context, {
  required List<RepoExtension> extensions,
  required double edge,
  required String? downloadingId,
  required bool showRepository,
  required bool headings,
  required IconData Function(String category) categoryIcon,
  required ValueChanged<RepoExtension> onInstall,
  required ValueChanged<RepoExtension> onUpdate,
  required ValueChanged<RepoExtension> onOpen,
}) {
  final groups = <String, List<RepoExtension>>{
    for (final category in repoCategoryOrder) category: [],
  };
  for (final ext in extensions) {
    (groups[ext.category] ??= []).add(ext);
  }
  final actionWidth = RepoStoreCapsule.slotWidth(context);
  return [
    for (final MapEntry(key: category, value: rows) in groups.entries)
      if (rows.isNotEmpty) ...[
        if (headings)
          SliverToBoxAdapter(
            child: RadioSectionHeading(
              title: repoCategoryLabel(context, category),
              inset: edge,
            ),
          )
        else
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        _RepoDesktopGrid(
          key: ValueKey('store-desktop-section-$category'),
          edge: edge,
          extensions: rows,
          itemBuilder: (ext, last) => RepoDesktopRow(
            extension: ext,
            fallbackIcon: categoryIcon(ext.category),
            showRepository: showRepository,
            isDownloading: downloadingId == ext.id,
            actionWidth: actionWidth,
            showRule: !last,
            onInstall: () => onInstall(ext),
            onUpdate: () => onUpdate(ext),
            onTap: () => onOpen(ext),
          ),
        ),
      ],
    // The count closes the list in quiet gray, as an album's song count does.
    SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(edge, 20, edge, 24),
        child: Text(
          context.l10n.storeExtensionsCount(extensions.length),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
  ];
}

/// Rows of one category, reading left to right, in as many columns of at
/// least [_minColumn] as fit, up to three.
class _RepoDesktopGrid extends StatelessWidget {
  const _RepoDesktopGrid({
    super.key,
    required this.edge,
    required this.extensions,
    required this.itemBuilder,
  });

  static const _minColumn = 300.0;
  static const _gap = 28.0;

  final double edge;
  final List<RepoExtension> extensions;
  final Widget Function(RepoExtension ext, bool lastRow) itemBuilder;

  static int columnsFor(double width) =>
      ((width + _gap) / (_minColumn + _gap)).floor().clamp(1, 3);

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: edge),
    sliver: SliverLayoutInfoBuilder<int>(
      select: (constraints) => columnsFor(constraints.crossAxisExtent),
      builder: (context, columns) {
        final rows = (extensions.length / columns).ceil();
        return SliverList.builder(
          itemCount: rows,
          itemBuilder: (context, row) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) const SizedBox(width: _gap),
                Expanded(
                  child: row * columns + column < extensions.length
                      ? itemBuilder(
                          extensions[row * columns + column],
                          // No rule under a row with nothing below it.
                          (row + 1) * columns + column >= extensions.length,
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

/// One extension of the desktop store: a 44 pt icon, a 13 pt name, a gray
/// line of description and the version, and a small capsule at the end. A
/// click opens the extension's page; nothing lights under the pointer.
class RepoDesktopRow extends StatelessWidget {
  const RepoDesktopRow({
    super.key,
    required this.extension,
    required this.fallbackIcon,
    required this.showRepository,
    required this.isDownloading,
    required this.actionWidth,
    required this.showRule,
    required this.onInstall,
    required this.onUpdate,
    required this.onTap,
  });

  static const height = 60.0;

  final RepoExtension extension;
  final IconData fallbackIcon;
  final bool showRepository;
  final bool isDownloading;
  final double actionWidth;
  final bool showRule;
  final VoidCallback onInstall;
  final VoidCallback onUpdate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final type = theme.textTheme;
    final l10n = context.l10n;
    final ext = extension;
    final gray = colors.onSurfaceVariant;
    final details = [
      'v${ext.version}',
      if (showRepository && !ext.sourceMissing && ext.registryName.isNotEmpty)
        ext.registryName,
    ].join(' · ');
    final Widget action;
    if (isDownloading) {
      action = const AppLoadingIndicator(size: 16, strokeWidth: 2);
    } else if (ext.isInstalled && !ext.hasUpdate) {
      action = Text(
        l10n.storeInstalled,
        maxLines: 1,
        style: type.bodySmall?.copyWith(fontSize: 12, color: gray),
      );
    } else {
      action = RepoStoreCapsule(
        label: ext.hasUpdate ? l10n.storeUpdate : l10n.storeInstall,
        onPressed: ext.hasUpdate ? onUpdate : onInstall,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            Row(
              children: [
                ExtensionAvatar(
                  imageUrl: ext.iconUrl,
                  fallbackIcon: fallbackIcon,
                  background: colors.onSurface.withValues(alpha: 0.07),
                  foreground: gray,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ext.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyMedium?.copyWith(
                          fontSize: 13,
                          height: 16 / 13,
                          color: colors.onSurface,
                        ),
                      ),
                      Text(
                        ext.requiresNewerApp
                            ? l10n.storeRequiresVersion(ext.minAppVersion ?? '')
                            : ext.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodySmall?.copyWith(
                          fontSize: 11,
                          height: 14 / 11,
                          color: ext.requiresNewerApp ? colors.error : gray,
                        ),
                      ),
                      Text(
                        ext.sourceMissing
                            ? '$details · ${l10n.storeSourceMissingShort}'
                            : details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodySmall?.copyWith(
                          fontSize: 11,
                          height: 14 / 11,
                          color: ext.sourceMissing
                              ? colors.error
                              : gray.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: actionWidth,
                  child: Center(child: action),
                ),
              ],
            ),
            // The rule runs under the text, as between Up Next rows.
            if (showRule)
              PositionedDirectional(
                start: ExtensionAvatar.size + 12,
                end: 0,
                bottom: 0,
                height: 1,
                child: ColoredBox(
                  color: colors.onSurface.withValues(alpha: 0.15),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A store's small gray capsule with an accent label, such as Install or
/// Update. A press dims it.
class RepoStoreCapsule extends StatelessWidget {
  const RepoStoreCapsule({
    super.key,
    required this.label,
    required this.onPressed,
  });

  static const height = 22.0;
  static const _padding = 12.0;

  final String label;
  final VoidCallback? onPressed;

  static TextStyle _style(BuildContext context) =>
      (Theme.of(context).textTheme.labelMedium ?? const TextStyle()).copyWith(
        fontSize: 12,
        height: 1,
        fontWeight: FontWeight.w600,
      );

  /// Room for the widest of Install, Update and Installed in the current
  /// language and text size, so every row puts its capsule in one place.
  static double slotWidth(BuildContext context) {
    final l10n = context.l10n;
    var widest = 0.0;
    for (final label in [
      l10n.storeInstall,
      l10n.storeUpdate,
      l10n.storeInstalled,
    ]) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: _style(context)),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return (widest + _padding * 2).clamp(64.0, double.infinity);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CupertinoButton(
      onPressed: onPressed,
      padding: const EdgeInsets.symmetric(horizontal: _padding),
      minimumSize: Size(64, MediaQuery.textScalerOf(context).scale(height)),
      borderRadius: BorderRadius.circular(height),
      color: colors.onSurface.withValues(alpha: dark ? 0.10 : 0.06),
      pressedOpacity: 0.4,
      child: Text(
        label,
        maxLines: 1,
        style: _style(context).copyWith(color: colors.primary),
      ),
    );
  }
}
