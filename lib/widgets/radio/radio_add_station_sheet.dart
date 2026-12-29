import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart'
    show desktopInfoLabelGap, desktopInfoNoteStyle, desktopInfoValueStyle;
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/metadata_text_field.dart'
    show MetadataTextField, metadataEditorLabelWidth;
import 'package:mornye/widgets/motion/fold_away.dart' show foldedPart;
import 'package:mornye/widgets/radio/radio_services.dart';

final _log = AppLogger('RadioView');

/// Opens the Add a station sheet; a saved station is announced on the page
/// the sheet was opened from.
Future<void> showAddRadioStationSheet(BuildContext context) async {
  final added = await showAppBottomSheet<RadioStation>(
    context: context,
    title: context.l10n.radioAddStation,
    builder: (_) => const RadioAddStationForm(),
  );
  if (added == null || !context.mounted) return;
  showAppSnackBar(
    context,
    content: Text(context.l10n.radioStationAdded(added.name)),
  );
}

/// Why a station link leads nowhere, in the listener's words.
String radioProbeErrorText(BuildContext context, StreamOpenException error) {
  final l10n = context.l10n;
  return switch (error.failure) {
    StreamOpenFailure.invalidUrl => l10n.radioProbeInvalidUrl,
    StreamOpenFailure.network => l10n.radioProbeNetwork,
    StreamOpenFailure.unavailable =>
      error.statusCode == null
          ? l10n.radioProbeUnavailable
          : l10n.radioProbeUnavailableCode(error.statusCode!),
    StreamOpenFailure.notAudio => l10n.radioProbeNotAudio,
    StreamOpenFailure.emptyPlaylist => l10n.radioProbeEmptyPlaylist,
    StreamOpenFailure.tooDeep => l10n.radioProbeTooDeep,
  };
}

/// The body of the Add a station sheet: a link and an optional name. Check
/// link reads what the link leads to; a stream can then be added, a
/// playlist offers its entries, and a failure says why. It pops with the
/// saved station.
class RadioAddStationForm extends ConsumerStatefulWidget {
  const RadioAddStationForm({super.key});

  @override
  ConsumerState<RadioAddStationForm> createState() =>
      _RadioAddStationFormState();
}

class _RadioAddStationFormState extends ConsumerState<RadioAddStationForm> {
  final _link = TextEditingController();
  final _name = TextEditingController();

  bool _checking = false;
  bool _saving = false;

  /// What the last check found, for the link [_checked].
  StreamProbe? _probe;
  String? _checked;

  /// The playlist entry to save.
  StreamCandidate? _choice;

  /// How many playlist entries are offered.
  static const _maxEntries = 8;

  @override
  void initState() {
    super.initState();
    _link.addListener(_onLinkChanged);
  }

  @override
  void dispose() {
    _link.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onLinkChanged() {
    if (_probe != null && _link.text.trim() != _checked) {
      setState(() {
        _probe = null;
        _checked = null;
        _choice = null;
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _check() async {
    final link = _link.text.trim();
    if (link.isEmpty || _checking) return;
    final url = RadioStation.streamUri(link);
    if (url == null) {
      setState(() {
        _checked = link;
        _probe = FailedStreamProbe(
          StreamOpenException(
            StreamOpenFailure.invalidUrl,
            url: Uri.tryParse(link) ?? Uri(),
          ),
        );
      });
      return;
    }
    setState(() => _checking = true);
    StreamProbe probe;
    try {
      probe = await ref.read(radioStreamProbeProvider)(url);
    } catch (error) {
      _log.w('Station link check failed: $error');
      probe = FailedStreamProbe(
        StreamOpenException(StreamOpenFailure.network, url: url),
      );
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _checked = link;
      _probe = probe;
      _choice = null;
      if (probe is PlaylistStreamProbe) {
        final first = switch (probe.first) {
          AudioStreamProbe(:final url) || HlsStreamProbe(:final url) => url,
          _ => null,
        };
        final entries = probe.candidates.take(_maxEntries);
        _choice =
            entries.where((entry) => entry.url == first).firstOrNull ??
            entries.firstOrNull;
      }
      final found = _foundName(probe);
      if (_name.text.trim().isEmpty && found != null) _name.text = found;
    });
  }

  /// The name the stream gives itself, if any.
  String? _foundName(StreamProbe? probe) {
    final name = switch (probe) {
      AudioStreamProbe(:final name) => name,
      PlaylistStreamProbe(first: AudioStreamProbe(:final name)) => name,
      _ => null,
    };
    final tidy = RadioStation.tidyName(name ?? '');
    return tidy.isEmpty ? null : tidy;
  }

  Future<void> _save({bool anyway = false}) async {
    if (_saving) return;
    final probe = _probe;
    final link = switch (probe) {
      PlaylistStreamProbe() when !anyway => _choice?.url.toString(),
      _ => _checked,
    };
    if (link == null) return;
    var name = _name.text.trim();
    if (name.isEmpty && probe is PlaylistStreamProbe) {
      name = _choice?.title?.trim() ?? '';
    }
    setState(() => _saving = true);
    try {
      final station = await ref
          .read(radioProvider.notifier)
          .addCustom(link, name: name.isEmpty ? null : name);
      if (mounted) Navigator.of(context).pop(station);
    } on FormatException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _probe = FailedStreamProbe(
          StreamOpenException(
            StreamOpenFailure.invalidUrl,
            url: Uri.tryParse(link) ?? Uri(),
          ),
        );
      });
    } catch (error, stack) {
      _log.e('Could not save a station', error, stack);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final probe = _probe;
    final canSave = switch (probe) {
      AudioStreamProbe() || HlsStreamProbe() => true,
      PlaylistStreamProbe() => _choice != null,
      _ => false,
    };
    final failure = probe is FailedStreamProbe ? probe.error.failure : null;
    final mayAddAnyway =
        failure == StreamOpenFailure.network ||
        failure == StreamOpenFailure.unavailable;
    final busy = _checking || _saving;
    final hasLink = _link.text.trim().isNotEmpty;
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(
        context,
        probe: probe,
        canSave: canSave,
        mayAddAnyway: mayAddAnyway,
        busy: busy,
        hasLink: hasLink,
      );
    }
    final pad = EdgeInsets.symmetric(horizontal: tokens.gapXl);

    final Widget primary;
    if (canSave) {
      primary = ExpressiveButton(
        onPressed: busy ? null : _save,
        child: Text(l10n.radioSaveStation),
      );
    } else {
      primary = ExpressiveButton(
        onPressed: busy || !hasLink ? null : _check,
        icon: _checking
            ? AppLoadingIndicator(
                size: 18,
                semanticLabel: l10n.radioCheckingLink,
              )
            : null,
        child: Text(l10n.radioCheckLink),
      );
    }

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: pad.copyWith(top: tokens.gapSm),
            child: AppTextField(
              controller: _link,
              label: l10n.radioStationLink,
              hint: 'https://',
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofocus: true,
              onSubmitted: (_) => _check(),
            ),
          ),
          SizedBox(height: tokens.gapMd),
          Padding(
            padding: pad,
            child: AppTextField(
              controller: _name,
              label: l10n.radioStationName,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => canSave ? _save() : _check(),
            ),
          ),
          ...foldedPart(
            context,
            shown: probe != null,
            part: () => Padding(
              padding: EdgeInsets.only(top: tokens.gapLg),
              child: _result(context, probe!),
            ),
          ),
          SizedBox(height: tokens.gapLg),
          Padding(
            padding: pad,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                primary,
                ...foldedPart(
                  context,
                  shown: mayAddAnyway,
                  part: () => Padding(
                    padding: EdgeInsets.only(top: tokens.gapSm),
                    child: ExpressiveButton(
                      text: true,
                      onPressed: busy ? null : () => _save(anyway: true),
                      child: Text(l10n.radioAddAnyway),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: tokens.gapLg),
        ],
      ),
    );
  }

  /// Mornye on a computer: a labeled form, the check's result under the
  /// fields, and push buttons at the bottom end.
  Widget _desktop(
    BuildContext context, {
    required StreamProbe? probe,
    required bool canSave,
    required bool mayAddAnyway,
    required bool busy,
    required bool hasLink,
  }) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('radio-add-station-desktop'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MetadataTextField(
                  colors,
                  l10n.radioStationLink,
                  _link,
                  hint: 'https://',
                  keyboard: TextInputType.url,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  autofocus: true,
                  onSubmitted: (_) => _check(),
                ),
                MetadataTextField(
                  colors,
                  l10n.radioStationName,
                  _name,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => canSave ? _save() : _check(),
                ),
                if (probe != null)
                  Padding(
                    // Under the fields, past their labels.
                    padding: const EdgeInsetsDirectional.only(
                      start: metadataEditorLabelWidth + desktopInfoLabelGap,
                      top: 6,
                    ),
                    child: _desktopResult(context, probe),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: DesktopSheetButtons(
            children: [
              if (mayAddAnyway) ...[
                DesktopPushButton(
                  label: l10n.radioAddAnyway,
                  onPressed: busy ? null : () => _save(anyway: true),
                ),
                const Spacer(),
              ],
              DesktopPushButton(
                label: l10n.dialogCancel,
                onPressed: () => Navigator.maybePop(context),
              ),
              if (canSave)
                DesktopPushButton(
                  label: l10n.radioSaveStation,
                  accent: true,
                  busy: _saving,
                  onPressed: busy ? null : _save,
                )
              else
                DesktopPushButton(
                  label: l10n.radioCheckLink,
                  accent: true,
                  busy: _checking,
                  onPressed: busy || !hasLink ? null : _check,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The check's result as a 13 pt line after a 14 pt glyph; a playlist
  /// lists its entries as checkmark rows.
  Widget _desktopResult(BuildContext context, StreamProbe probe) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    Widget line(IconData icon, Color tint, String text, {String? detail}) =>
        Semantics(
          liveRegion: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 14, color: tint),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, style: desktopInfoValueStyle(context)),
                    if (detail != null && detail.isNotEmpty)
                      Text(
                        detail,
                        style: desktopInfoNoteStyle(
                          context,
                        ).copyWith(fontSize: 11),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
    const found = CupertinoIcons.checkmark_circle_fill;
    switch (probe) {
      case AudioStreamProbe():
        final name = _foundName(probe);
        return line(
          found,
          colors.primary,
          name == null
              ? l10n.radioFoundStream
              : l10n.radioFoundStreamNamed(name),
          detail: [
            if (probe.genre?.trim().isNotEmpty ?? false) probe.genre!.trim(),
            if ((probe.bitrate ?? 0) > 0) l10n.radioBitrate(probe.bitrate!),
          ].join(' · '),
        );
      case HlsStreamProbe():
        return line(found, colors.primary, l10n.radioFoundStream);
      case PlaylistStreamProbe():
        final entries = probe.candidates.take(_maxEntries).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            line(
              CupertinoIcons.music_note_list,
              colors.onSurfaceVariant,
              l10n.radioFoundPlaylist,
            ),
            const SizedBox(height: 4),
            for (final (index, entry) in entries.indexed)
              DesktopSheetChoiceRow(
                label: entry.title?.trim().isNotEmpty == true
                    ? entry.title!.trim()
                    : entry.url.host,
                note: entry.url.toString(),
                selected: entry == _choice,
                rule: index < entries.length - 1,
                onTap: () => setState(() => _choice = entry),
              ),
          ],
        );
      case FailedStreamProbe(:final error):
        return line(
          CupertinoIcons.exclamationmark_circle_fill,
          colors.error,
          radioProbeErrorText(context, error),
        );
    }
  }

  Widget _result(BuildContext context, StreamProbe probe) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pad = EdgeInsets.symmetric(horizontal: tokens.gapXl);
    Widget line(IconData icon, String text, {Color? color, String? detail}) =>
        Padding(
          padding: pad,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIcon.adaptive(icon, size: 20, color: color ?? colors.primary),
              SizedBox(width: tokens.gapMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: color ?? colors.onSurface,
                      ),
                    ),
                    if (detail != null && detail.isNotEmpty)
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
    switch (probe) {
      case AudioStreamProbe():
        final name = _foundName(probe);
        return Semantics(
          liveRegion: true,
          child: line(
            Icons.check_circle_outline,
            name == null
                ? l10n.radioFoundStream
                : l10n.radioFoundStreamNamed(name),
            detail: [
              if (probe.genre?.trim().isNotEmpty ?? false) probe.genre!.trim(),
              if ((probe.bitrate ?? 0) > 0) l10n.radioBitrate(probe.bitrate!),
            ].join(' · '),
          ),
        );
      case HlsStreamProbe():
        return Semantics(
          liveRegion: true,
          child: line(Icons.check_circle_outline, l10n.radioFoundStream),
        );
      case PlaylistStreamProbe():
        final entries = probe.candidates.take(_maxEntries).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: line(Icons.playlist_play, l10n.radioFoundPlaylist),
            ),
            SizedBox(height: tokens.gapSm),
            AppSheetOptions(
              children: [
                for (final entry in entries)
                  AppSheetOption.choice(
                    title: Text(
                      entry.title?.trim().isNotEmpty == true
                          ? entry.title!.trim()
                          : entry.url.host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      entry.url.toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: entry == _choice,
                    onTap: () => setState(() => _choice = entry),
                  ),
              ],
            ),
          ],
        );
      case FailedStreamProbe(:final error):
        return Semantics(
          liveRegion: true,
          child: line(
            Icons.error_outline,
            radioProbeErrorText(context, error),
            color: colors.error,
          ),
        );
    }
  }
}
