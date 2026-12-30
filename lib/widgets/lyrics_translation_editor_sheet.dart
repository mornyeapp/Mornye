import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/lyrics_translation_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/services/lyrics_translation_languages.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/lyrics_editor_frame.dart';
import 'package:mornye/widgets/pinned_section_sliver_list.dart';
import 'package:mornye/widgets/sheet_pages.dart';

final _log = AppLogger('LyricsTranslationEditor');

/// Opens the translation editor for [metadata]'s track: one field per
/// lyric line, filled with the translation the player shows, if any. No AI
/// provider is needed: a song with no translation at all can get one
/// written by hand here. Saving writes the edited translation with the
/// song, the same way Save Translation does, and updates the AI cache so
/// the old AI text does not come back over it.
Future<void> openLyricsTranslationEditor(
  BuildContext context,
  PlayerMetadataController metadata,
) async {
  if (!metadata.canSaveTranslations) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final translations = container.read(lyricsTranslationProvider.notifier);
  // A translation in flight would overwrite the edit as soon as it lands.
  translations.cancel();
  final original = metadata.lyrics;
  final source = LyricsTranslationSource.cached(original);
  if (source.isEmpty) return;
  final songSource = metadata.source;
  // Only SMB and WebDAV network songs can be rewritten in place.
  if (songSource != null &&
      songSource.startsWith('network://') &&
      !await NetworkStorageService.instance.canEditFile(songSource)) {
    if (context.mounted) {
      showAppSnackBar(context, content: Text(context.l10n.lyricsEditReadOnly));
    }
    return;
  }
  if (!context.mounted) return;
  final shown = translations.display(original);
  final target = translations.targetFor(original);
  Widget editor(BuildContext _) => LyricsTranslationEditorSheet(
    metadata: metadata,
    original: original,
    shown: shown,
    target: target,
  );
  final saved = await SheetFlow.run(
    context,
    (flow) => flow
        .step<bool>(
          editor,
          otherwise: () => showAppModalBottomSheet<bool>(
            context: context,
            useRootNavigator: true,
            isScrollControlled: true,
            enableDrag: false,
            dialogSize: AppDialogSize.wide,
            builder: editor,
          ),
        )
        .ask(),
    dialogSize: AppDialogSize.wide,
  );
  if (saved == true && context.mounted) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.lyricsTranslationEditSaved),
    );
  }
}

/// Edits the playing track's lyrics translation line by line, by hand.
/// Repeated lines share one translation, so each distinct line is edited
/// once and every repeat shows the same edit.
class LyricsTranslationEditorSheet extends ConsumerStatefulWidget {
  const LyricsTranslationEditorSheet({
    super.key,
    required this.metadata,
    required this.original,
    required this.shown,
    required this.target,
  });

  final PlayerMetadataController metadata;

  /// The lyrics as stored, without any AI overlay.
  final ParsedLyrics original;

  /// The lyrics as the player shows them: the translation to edit.
  final ParsedLyrics shown;

  /// The language the translation is written in.
  final LyricsTranslationLanguage target;

  @override
  ConsumerState<LyricsTranslationEditorSheet> createState() =>
      _LyricsTranslationEditorSheetState();
}

class _TranslationLine extends LyricsEditorLine {
  _TranslationLine({
    required this.segment,
    required this.original,
    required String? translation,
  }) : initial = translation?.trim() ?? '',
       super(translation ?? '');

  /// Index into [LyricsTranslationSource.texts].
  final int segment;
  final String original;
  final String initial;
}

class _LyricsTranslationEditorSheetState
    extends ConsumerState<LyricsTranslationEditorSheet> {
  late final String _source = widget.metadata.source ?? '';
  late final String _itemId = widget.metadata.item?.id ?? '';
  late final List<_TranslationLine> _lines = _buildTranslationLines();
  late final bool _hadTranslation = _lines.any(
    (line) => line.initial.isNotEmpty,
  );
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _changed = <int>{};
  bool get _dirty => _changed.isNotEmpty;
  bool _saving = false;

  List<_TranslationLine> _buildTranslationLines() {
    final source = LyricsTranslationSource.cached(widget.original);
    final shown = lyricsWithPlainLines(widget.shown).lines;
    final lines = <_TranslationLine>[];
    final seen = <int>{};
    for (var i = 0; i < shown.length && i < source.lineSegments.length; i++) {
      final segment = source.lineSegments[i];
      if (segment == null || !seen.add(segment)) continue;
      final line = _TranslationLine(
        segment: segment,
        original: translatableLyricText(shown[i].text),
        translation: shown[i].translation,
      );
      line.onChanged = () => _markChanged(line);
      lines.add(line);
    }
    return lines;
  }

  @override
  void initState() {
    super.initState();
    widget.metadata.addListener(_onMetadataChanged);
  }

  @override
  void dispose() {
    widget.metadata.removeListener(_onMetadataChanged);
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  // Save follows the song: it turns off and on as the player moves.
  void _onMetadataChanged() {
    if (mounted) setState(() {});
  }

  bool get _editingCurrentTrack =>
      widget.metadata.source == _source && widget.metadata.item?.id == _itemId;

  void _markChanged(_TranslationLine line) {
    if (!mounted) return;
    final wasDirty = _dirty;
    if (line.value.trim() == line.initial) {
      _changed.remove(line.segment);
    } else {
      _changed.add(line.segment);
    }
    if (wasDirty != _dirty) setState(() {});
  }

  /// [widget.shown] with the edited translations on its lines. An empty
  /// field clears that line's translation; a line left alone keeps its
  /// word timing, an edited one loses it, as `withTranslation` does.
  ParsedLyrics get _edited {
    final shown = lyricsWithPlainLines(widget.shown);
    final source = LyricsTranslationSource.cached(widget.original);
    final bySegment = <int, String?>{
      for (final line in _lines)
        line.segment: line.value.trim().isEmpty ? null : line.value.trim(),
    };
    final lines = <LyricLine>[];
    for (var i = 0; i < shown.lines.length; i++) {
      final line = shown.lines[i];
      final segment = i < source.lineSegments.length
          ? source.lineSegments[i]
          : null;
      if (segment == null || !bySegment.containsKey(segment)) {
        lines.add(line);
        continue;
      }
      lines.add(line.withTranslation(bySegment[segment]));
    }
    return ParsedLyrics(
      synced: shown.synced,
      wordSynced: shown.wordSynced,
      lines: lines,
      plainText: shown.plainText,
      writers: shown.writers,
      provider: shown.provider,
    );
  }

  Future<bool> _mayLeave() async =>
      !_saving && (!_dirty || await showDiscardChangesDialog(context));

  Future<void> _save() async {
    if (_saving || !_dirty || !_editingCurrentTrack) return;
    setState(() => _saving = true);
    final edited = _edited;
    // A field the user emptied clears that line's translation from the
    // song's file too, instead of leaving its old tag behind.
    final cleared = _lines.any(
      (line) => line.value.trim().isEmpty && line.initial.isNotEmpty,
    );
    try {
      // The file first: if it fails, the cache must not claim the edit.
      await widget.metadata.saveShownLyrics(
        edited,
        preferSidecar:
            ref.read(settingsProvider).lyricsTranslationSaveTo ==
            lyricsTranslationSaveToMlrc,
        clearMissingTranslations: cleared,
      );
      await ref
          .read(lyricsTranslationProvider.notifier)
          .saveManualTranslation(widget.original, edited);
      ref.read(settingsProvider.notifier).setPlayerShowTranslation(true);
      if (!mounted) return;
      SheetFlow.answer(context, true);
    } on LyricsSaveUnsupported {
      if (!mounted) return;
      setState(() => _saving = false);
      _messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.lyricsEditReadOnly)),
        );
    } catch (error) {
      _log.w('Could not save the edited lyrics translation: $error');
      if (!mounted) return;
      setState(() => _saving = false);
      _messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.lyricsEditSaveFailed)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final item = widget.metadata.item;
    final subtitle = [
      item?.title ?? '',
      if ((item?.artist ?? '').trim().isNotEmpty) item!.artist!,
    ].join(' · ');
    return buildLyricsEditorFrame(
      context,
      messengerKey: _messengerKey,
      title: _hadTranslation
          ? l10n.lyricsTranslationEditTitle
          : l10n.lyricsTranslationAddTitle,
      subtitle: subtitle.isEmpty ? null : subtitle,
      lines: _buildLines(context),
      footer: (actions) => _buildFooter(context, actions),
      dirty: _dirty,
      saving: _saving,
      mayLeave: _mayLeave,
      saveKey: const ValueKey('lyrics-translation-editor-save'),
      onSave: _editingCurrentTrack ? _save : null,
    );
  }

  Widget _buildLines(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = context.tokens;
    final desktop = _desktop(context);
    final caption = desktop
        ? theme.textTheme.bodyMedium?.copyWith(
            fontSize: 12,
            height: 15 / 12,
            color: scheme.onSurfaceVariant,
          )
        : theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return lyricsEditorLines(
      desktop: desktop,
      itemCount: _lines.length + 1,
      itemBuilder: (context, index) {
        // Below the lines, as the lyrics editor's Add line: the language,
        // and what an edit does once there is a translation to change.
        if (index == _lines.length) {
          return Padding(
            padding: desktop
                ? const EdgeInsets.only(top: 10)
                : EdgeInsetsDirectional.fromSTEB(8, tokens.gapMd, 8, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.lyricsTranslationEditSubtitle(
                    widget.target.nativeName,
                  ),
                  style: caption,
                ),
                if (_hadTranslation)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      context.l10n.lyricsTranslationEditWordTimingNote,
                      style: caption,
                    ),
                  ),
              ],
            ),
          );
        }
        final line = _lines[index];
        return Padding(
          key: line.key,
          padding: EdgeInsets.only(top: index == 0 || desktop ? 0 : 2),
          child: _TranslationRow(
            line: line,
            measurements: PinnedSectionSliverList.measurementsOf(context),
            first: index == 0,
            last: index == _lines.length - 1,
            hint: widget.target.nativeName,
          ),
        );
      },
    );
  }

  Widget _buildFooter(BuildContext context, List<Widget> actions) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final desktop = _desktop(context);
    final footer = Padding(
      padding: desktop
          ? const EdgeInsets.fromLTRB(24, 8, 24, 20)
          : const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_editingCurrentTrack)
            Padding(
              padding: desktop
                  ? const EdgeInsets.only(bottom: 10)
                  : const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Text(
                l10n.lyricsTranslationEditNotPlaying,
                textAlign: TextAlign.center,
                style: desktop
                    ? theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      )
                    : theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
              ),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
        ],
      ),
    );
    return desktop ? footer : SafeArea(top: false, child: footer);
  }

  static bool _desktop(BuildContext context) =>
      context.isMornye && isDesktopPlatform;
}

/// One line: the original above its translation field. Rows stack as one
/// connected list, as in the lyrics editor; the row being typed in rounds
/// its ends on `secondaryContainer`, like the lyrics editor's selected line.
class _TranslationRow extends StatelessWidget {
  const _TranslationRow({
    required this.line,
    required this.measurements,
    required this.first,
    required this.last,
    required this.hint,
  });

  final _TranslationLine line;
  final PinnedRowMeasurements? measurements;
  final bool first;
  final bool last;
  final String hint;

  @override
  Widget build(BuildContext context) {
    if (measurements != null) {
      return _content(context, Theme.of(context).colorScheme.onSurface);
    }
    return ListenableBuilder(
      listenable: line.focus,
      builder: (context, _) => buildLyricsEditorRow(
        context,
        first: first,
        last: last,
        selected: line.focus.hasFocus,
        onTap: line.focus.requestFocus,
        content: _content,
      ),
    );
  }

  Widget _content(BuildContext context, Color ink) {
    final theme = Theme.of(context);
    final desktop = context.isMornye && isDesktopPlatform;
    return Padding(
      padding: desktop
          ? const EdgeInsets.fromLTRB(8, 7, 8, 0)
          : const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            line.original,
            style: desktop
                ? TextStyle(
                    fontFamily: theme.textTheme.bodyMedium?.fontFamily,
                    fontSize: 11,
                    height: 14 / 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  )
                : theme.textTheme.bodyMedium?.copyWith(
                    color: ink.withValues(alpha: 0.7),
                  ),
          ),
          line.field(
            context,
            ink,
            hint: hint,
            translationSegment: line.segment,
            measurements: measurements,
          ),
        ],
      ),
    );
  }
}
