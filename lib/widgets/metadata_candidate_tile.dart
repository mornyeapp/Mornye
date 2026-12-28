import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/metadata_autofill_service.dart';
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/isrc_utils.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart' show AppSheetOption;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/track_card.dart';

class MetadataCandidateTile extends StatelessWidget {
  final Map<String, dynamic> candidate;
  final VoidCallback onTap;

  /// Where the result comes from and how well it fits, as the last line.
  final String? source;

  const MetadataCandidateTile({
    super.key,
    required this.candidate,
    required this.onTap,
    this.source,
  });

  @override
  Widget build(BuildContext context) {
    final title = (candidate['name'] ?? candidate['title'] ?? '')
        .toString()
        .trim();
    final artists = (candidate['artists'] ?? candidate['artist'] ?? '')
        .toString()
        .trim();
    final album = (candidate['album_name'] ?? candidate['album'] ?? '')
        .toString()
        .trim();
    final date = candidate['release_date']?.toString().trim() ?? '';
    final isrc = candidate['isrc']?.toString().trim() ?? '';
    final subtitle = [
      artists,
      album,
      if (date.isNotEmpty) date,
      if (isrc.isNotEmpty) 'ISRC ${formatIsrcForDisplay(isrc)}',
      ?source?.trim(),
    ].where((value) => value.isNotEmpty).join('\n');
    if (context.isMornye && isDesktopPlatform) {
      return _desktopRow(
        context,
        title: title,
        lines: [
          [artists, album, date].where((value) => value.isNotEmpty).join(' · '),
          [
            if (isrc.isNotEmpty) 'ISRC ${formatIsrcForDisplay(isrc)}',
            ?source?.trim(),
          ].where((value) => value.isNotEmpty).join(' · '),
        ],
      );
    }
    const padding = EdgeInsets.symmetric(horizontal: 16, vertical: 6);
    // A row grants its picture less than the cover and its size line need.
    final leading = OverflowBox(
      fit: OverflowBoxFit.deferToChild,
      alignment: Alignment.topCenter,
      maxHeight: double.infinity,
      child: _MetadataCandidateArtwork(
        coverUrl: MetadataAutofillService().coverUrl(candidate),
      ),
    );
    final titleText = Text(title, maxLines: 1, overflow: TextOverflow.ellipsis);
    final subtitleText = subtitle.isEmpty
        ? null
        : Text(subtitle, maxLines: 5, overflow: TextOverflow.ellipsis);
    if (materialRefreshedLayout(context)) {
      // A sheet option, so the result's box gives under a press; it starts
      // where the sheet's other rows do.
      return AppSheetOption(
        contentPadding: EdgeInsets.symmetric(
          horizontal: context.tokens.rowPaddingH,
          vertical: 6,
        ),
        leading: leading,
        title: titleText,
        subtitle: subtitleText,
        trailing: const RowChevron(size: 24),
        onTap: onTap,
      );
    }
    return ListTile(
      contentPadding: padding,
      leading: leading,
      title: titleText,
      subtitle: subtitleText,
      trailing: const RowChevron(size: 24),
      onTap: onTap,
    );
  }

  /// A Mornye computer panel's row: a 48 pt cover, a 13 pt title over 11 pt
  /// gray lines and a small chevron; a press dims it.
  Widget _desktopRow(
    BuildContext context, {
    required String title,
    required List<String> lines,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final base = theme.textTheme.bodyMedium ?? const TextStyle();
    final note = base.copyWith(
      fontSize: 11,
      height: 14 / 11,
      color: colors.onSurfaceVariant,
    );
    return CupertinoButton(
      padding: const EdgeInsets.symmetric(vertical: 8),
      minimumSize: Size.zero,
      pressedOpacity: 0.55,
      alignment: AlignmentDirectional.centerStart,
      onPressed: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: _MetadataCandidateArtwork(
              coverUrl: MetadataAutofillService().coverUrl(candidate),
              desktop: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: base.copyWith(
                    fontSize: 13,
                    height: 16 / 13,
                    color: colors.onSurface,
                  ),
                ),
                for (final line in lines)
                  if (line.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        line,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: note,
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: _MetadataCandidateArtwork.desktopSize,
            child: Icon(
              CupertinoIcons.chevron_right,
              size: 12,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetadataCandidateArtwork extends StatefulWidget {
  final String? coverUrl;

  /// A 48 pt squircle with its size line in 10 pt gray.
  final bool desktop;

  static const double desktopSize = 48;

  const _MetadataCandidateArtwork({
    required this.coverUrl,
    this.desktop = false,
  });

  @override
  State<_MetadataCandidateArtwork> createState() =>
      _MetadataCandidateArtworkState();
}

class _MetadataCandidateArtworkState extends State<_MetadataCandidateArtwork> {
  final _covers = MetadataCoverResources();
  String? _coverPath;
  String? _tempDir;
  ({int width, int height, int bytes})? _details;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.coverUrl?.isNotEmpty == true) {
      unawaited(_loadCover());
    }
  }

  Future<void> _loadCover() async {
    final generation = ++_generation;
    final preview = await _covers.download(widget.coverUrl!);
    if (!mounted || generation != _generation) {
      await _covers.release(preview?.tempDir);
      return;
    }
    setState(() {
      _coverPath = preview?.path;
      _tempDir = preview?.tempDir;
      _details = preview?.details;
    });
  }

  @override
  void didUpdateWidget(covariant _MetadataCandidateArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.coverUrl == oldWidget.coverUrl) return;
    _generation++;
    unawaited(_covers.release(_tempDir));
    _tempDir = null;
    _coverPath = null;
    _details = null;
    if (widget.coverUrl?.isNotEmpty == true) unawaited(_loadCover());
  }

  @override
  void dispose() {
    unawaited(_covers.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final coverUrl = widget.coverUrl;
    final details = _details;
    final desktop = widget.desktop;
    final size = desktop ? _MetadataCandidateArtwork.desktopSize : 56.0;
    final image = _coverPath != null
        ? Image.file(
            File(_coverPath!),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
            cacheHeight: (size * MediaQuery.devicePixelRatioOf(context))
                .round(),
            filterQuality: FilterQuality.low,
          )
        : LocalOrNetworkCoverImage(
            url: coverUrl ?? '',
            width: size,
            height: size,
            placeholder: (_) => Container(
              width: size,
              height: size,
              color: desktop
                  ? colorScheme.onSurface.withValues(alpha: 0.08)
                  : colorScheme.surfaceContainerHighest,
              child: desktop
                  ? Icon(
                      CupertinoIcons.music_note,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    )
                  : Icon(context.adaptiveIcon(Icons.music_note)),
            ),
          );

    if (desktop) {
      return SizedBox(
        width: size,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipPath(
              clipper: const ShapeBorderClipper(shape: MornyeSquircleBorder(5)),
              child: image,
            ),
            if (details != null) ...[
              const SizedBox(height: 3),
              Text(
                '${details.width}×${details.height} · '
                '${formatBytes(details.bytes)}',
                maxLines: 2,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  height: 12 / 10,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      width: 72,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(10), child: image),
          if (details != null) ...[
            const SizedBox(height: 3),
            Text(
              '${details.width}×${details.height} · '
              '${formatBytes(details.bytes)}',
              maxLines: 2,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.primary,
                fontSize: 11,
                height: 1.1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
