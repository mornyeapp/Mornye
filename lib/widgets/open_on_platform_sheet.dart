import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoColors, CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart' show PromptNotice;
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/error_card.dart' show EmptyState;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/song_action_sheet.dart' show SheetGroupInset;
import 'package:mornye/widgets/track_card.dart' show connectedRunTitleInset;
import 'package:flutter/services.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:url_launcher/url_launcher.dart';

/// Bottom sheet listing every streaming platform song.link resolves for a
/// track. Data-driven from the generic platform-link map so the app core
/// stays service-agnostic; tapping a row opens the link externally.
class OpenOnPlatformSheet extends StatefulWidget {
  final String spotifyId;
  final String isrc;

  const OpenOnPlatformSheet({super.key, this.spotifyId = '', this.isrc = ''});

  static Future<void> show(
    BuildContext context, {
    String spotifyId = '',
    String isrc = '',
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: colorScheme.surfaceContainerHigh,
      title: context.l10n.trackOpenOn,
      maxHeightFactor: 0.7,
      builder: (_) => OpenOnPlatformSheet(spotifyId: spotifyId, isrc: isrc),
    );
  }

  @override
  State<OpenOnPlatformSheet> createState() => _OpenOnPlatformSheetState();
}

class _OpenOnPlatformSheetState extends State<OpenOnPlatformSheet> {
  late Future<Map<String, String>> _links;

  /// Shown in the sheet when a link does not open, as a page message would
  /// sit behind it.
  bool _openFailed = false;

  @override
  void initState() {
    super.initState();
    _loadLinks();
  }

  @override
  void didUpdateWidget(OpenOnPlatformSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spotifyId != widget.spotifyId ||
        oldWidget.isrc != widget.isrc) {
      _loadLinks();
    }
  }

  void _loadLinks() {
    _openFailed = false;
    _links = PlatformBridge.getTrackPlatformLinks(
      spotifyId: widget.spotifyId,
      isrc: widget.isrc,
    );
  }

  static const Map<String, String> _platformNames = {
    'spotify': 'Spotify',
    'appleMusic': 'Apple Music',
    'itunes': 'iTunes',
    'youtube': 'YouTube',
    'youtubeMusic': 'YouTube Music',
    'deezer': 'Deezer',
    'tidal': 'TIDAL',
    'amazonMusic': 'Amazon Music',
    'amazonStore': 'Amazon Store',
    'qobuz': 'Qobuz',
    'soundcloud': 'SoundCloud',
    'pandora': 'Pandora',
    'napster': 'Napster',
    'yandex': 'Yandex Music',
    'audiomack': 'Audiomack',
    'anghami': 'Anghami',
    'boomplay': 'Boomplay',
  };

  static final _camelBoundary = RegExp(r'([a-z])([A-Z])');

  static String _displayName(String platformId) {
    final known = _platformNames[platformId];
    if (known != null) return known;
    // Humanize unknown camelCase IDs ("someNewService" -> "Some New Service").
    final spaced = platformId.replaceAllMapped(
      _camelBoundary,
      (m) => '${m[1]} ${m[2]}',
    );
    return spaced.isEmpty
        ? platformId
        : spaced[0].toUpperCase() + spaced.substring(1);
  }

  Future<void> _openLink(String url) async {
    HapticFeedback.selectionClick();
    setState(() => _openFailed = false);
    final uri = Uri.tryParse(url);
    var opened = false;
    try {
      opened =
          uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (mounted && !opened) setState(() => _openFailed = true);
  }

  /// Mornye on a computer: 13 pt rows with hairlines and an arrow, quiet
  /// gray notes, and push buttons at the bottom end.
  Widget _buildDesktop(
    BuildContext context,
    AsyncSnapshot<Map<String, String>> snapshot,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final note = TextStyle(
      fontSize: 13,
      height: 16 / 13,
      color: scheme.onSurfaceVariant,
    );
    final done = DesktopPushButton(
      label: context.l10n.dialogDone,
      onPressed: () => Navigator.pop(context),
    );
    final List<Widget> children;
    if (snapshot.connectionState != ConnectionState.done) {
      children = [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: AppLoadingIndicator(size: 16, strokeWidth: 2)),
        ),
      ];
    } else if (snapshot.hasError) {
      children = [
        Text(context.l10n.trackOpenOnLoadFailed, style: note),
        DesktopSheetButtons(
          children: [
            done,
            DesktopPushButton(
              key: const ValueKey('open-on-retry'),
              label: context.l10n.dialogRetry,
              accent: true,
              onPressed: () => setState(_loadLinks),
            ),
          ],
        ),
      ];
    } else {
      final links = snapshot.data ?? const <String, String>{};
      final entries = links.entries.toList()
        ..sort((a, b) => _displayName(a.key).compareTo(_displayName(b.key)));
      final arrow = Icon(
        CupertinoIcons.arrow_up_right,
        size: 12,
        color: scheme.onSurfaceVariant,
      );
      children = [
        if (entries.isEmpty) Text(context.l10n.trackOpenOnNoLinks, style: note),
        for (final (index, entry) in entries.indexed)
          DesktopSheetChoiceRow.action(
            key: ValueKey('open-on-${entry.key}'),
            label: _displayName(entry.key),
            trailing: arrow,
            rule: index < entries.length - 1,
            onTap: () => _openLink(entry.value),
          ),
        if (_openFailed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                context.l10n.announcementUnableToOpenLink,
                style: const TextStyle(
                  fontSize: 11,
                  height: 14 / 11,
                  color: CupertinoColors.systemRed,
                ),
              ),
            ),
          ),
        DesktopSheetButtons(children: [done]),
      ];
    }
    return SingleChildScrollView(
      key: const ValueKey('open-on-desktop'),
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  /// The refreshed Material sheet: a short wait instead of a sheet that
  /// jumps tall, the shared empty row for a failure or no links, and the
  /// links as connected rows with the sheet's notice under them.
  Widget _buildRefreshed(
    BuildContext context,
    AsyncSnapshot<Map<String, String>> snapshot,
  ) {
    final tokens = context.tokens;
    if (snapshot.connectionState != ConnectionState.done) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: tokens.gapXl),
        child: const Center(heightFactor: 1, child: AppLoadingIndicator()),
      );
    }
    final links = snapshot.data ?? const <String, String>{};
    if (snapshot.hasError || links.isEmpty) {
      // Scrolls so a wide screen's centred state keeps to its own height.
      return SingleChildScrollView(
        padding: EdgeInsets.only(bottom: tokens.gapLg),
        child: SheetGroupInset(
          child: EmptyState(
            icon: Icons.link_off_rounded,
            title: snapshot.hasError
                ? context.l10n.trackOpenOnLoadFailed
                : context.l10n.trackOpenOnNoLinks,
            action: snapshot.hasError
                ? ExpressiveButton(
                    key: const ValueKey('open-on-retry'),
                    onPressed: () => setState(_loadLinks),
                    child: Text(context.l10n.dialogRetry),
                  )
                : null,
            inline: true,
          ),
        ),
      );
    }
    final entries = links.entries.toList()
      ..sort((a, b) => _displayName(a.key).compareTo(_displayName(b.key)));
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: tokens.gapLg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSheetOptions(
            children: [
              for (final entry in entries)
                AppSheetOption(
                  key: ValueKey('open-on-${entry.key}'),
                  title: Text(_displayName(entry.key)),
                  trailing: AppIcon(
                    Icons.open_in_new,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => _openLink(entry.value),
                ),
            ],
          ),
          if (_openFailed)
            Padding(
              padding: EdgeInsets.fromLTRB(
                connectedRunTitleInset + tokens.gapLg,
                tokens.gapMd,
                connectedRunTitleInset + tokens.gapLg,
                0,
              ),
              child: PromptNotice(context.l10n.announcementUnableToOpenLink),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<Map<String, String>>(
      future: _links,
      builder: (context, snapshot) {
        if (context.isMornye && isDesktopPlatform) {
          return _buildDesktop(context, snapshot);
        }
        if (materialRefreshedLayout(context)) {
          return _buildRefreshed(context, snapshot);
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: AppLoadingIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n.trackOpenOnLoadFailed,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                ExpressiveButton(
                  onPressed: () => setState(_loadLinks),
                  child: Text(context.l10n.dialogRetry),
                ),
              ],
            ),
          );
        }
        final links = snapshot.data ?? const <String, String>{};
        if (links.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Text(
              context.l10n.trackOpenOnNoLinks,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }
        final entries = links.entries.toList()
          ..sort((a, b) => _displayName(a.key).compareTo(_displayName(b.key)));
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSheetOptions(
                children: [
                  for (final entry in entries)
                    AppSheetOption(
                      title: Text(_displayName(entry.key)),
                      trailing: AppIcon.adaptive(
                        Icons.open_in_new,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      onTap: () => _openLink(entry.value),
                    ),
                ],
              ),
              if (_openFailed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      context.l10n.announcementUnableToOpenLink,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}
