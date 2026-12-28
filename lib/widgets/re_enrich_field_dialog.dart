import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_checkbox.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart'
    show desktopInfoLabelGap, desktopInfoNoteStyle, desktopInfoValueStyle;
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopCheckRow, DesktopGlyphButton, DesktopHairline;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart';
import 'package:mornye/widgets/metadata_text_field.dart'
    show MetadataTextField, metadataEditorLabelWidth;
import 'package:mornye/widgets/mornye_squircle_border.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/cover_image_picker.dart';
import 'package:mornye/services/library_database.dart' show LocalLibraryItem;
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;

/// With [covers], which owns a picked image until the caller's writes end,
/// Set common values also offers a cover for every song.
///
/// With [editing], the selected songs, the sheet is Edit details: only the
/// common values, filled with what the songs share. Values left as they were
/// are not part of the result.
Future<ReEnrichFieldSelection?> showReEnrichFieldDialog(
  BuildContext context, {
  required int selectedCount,
  MetadataCoverResources? covers,
  CoverImagePicker pickCover = pickCoverImage,
  List<LocalLibraryItem>? editing,
}) {
  final l10n = AppLocalizations.of(context);
  return showAppBottomSheet<ReEnrichFieldSelection>(
    context: context,
    useRootNavigator: true,
    title: _title(l10n, editing: editing != null),
    subtitle: _subtitle(l10n, editing: editing != null),
    maxHeightFactor: 0.9,
    builder: (ctx) => _ReEnrichFieldSheet(
      selectedCount: selectedCount,
      covers: covers,
      pickCover: pickCover,
      common: editing == null ? null : commonManualValues(editing),
    ),
  );
}

String _title(AppLocalizations l10n, {required bool editing}) =>
    editing ? l10n.selectionEditDetails : l10n.trackReEnrich;

String _subtitle(AppLocalizations l10n, {required bool editing}) => editing
    ? l10n.trackReEnrichModeManualSubtitle
    : l10n.trackReEnrichBatchSubtitle;

/// [showReEnrichFieldDialog] as a step of a [SheetFlow].
WidgetBuilder reEnrichFieldPage({
  required int selectedCount,
  MetadataCoverResources? covers,
  CoverImagePicker pickCover = pickCoverImage,
  List<LocalLibraryItem>? editing,
}) {
  final common = editing == null ? null : commonManualValues(editing);
  return (context) => AppBottomSheet(
    title: _title(context.l10n, editing: editing != null),
    subtitle: _subtitle(context.l10n, editing: editing != null),
    maxHeightFactor: 0.9,
    child: _ReEnrichFieldSheet(
      selectedCount: selectedCount,
      covers: covers,
      pickCover: pickCover,
      common: common,
    ),
  );
}

class _ReEnrichFieldSheet extends StatefulWidget {
  final int selectedCount;
  final MetadataCoverResources? covers;
  final CoverImagePicker pickCover;

  /// The songs' common values, when the sheet is Edit details.
  final ({Map<String, String> shared, Set<String> mixed})? common;
  const _ReEnrichFieldSheet({
    required this.selectedCount,
    required this.covers,
    required this.pickCover,
    required this.common,
  });

  @override
  State<_ReEnrichFieldSheet> createState() => _ReEnrichFieldSheetState();
}

class _ReEnrichFieldSheetState extends State<_ReEnrichFieldSheet> {
  final Set<String> _selected = Set<String>.from(ReEnrichFields.all);
  late final Map<String, TextEditingController> _manualControllers = {
    for (final field in manualBatchMetadataFields)
      field: TextEditingController(text: widget.common?.shared[field]),
  };
  late ReEnrichBatchMode _mode = _editing
      ? ReEnrichBatchMode.manualValues
      : ReEnrichBatchMode.missingOnly;
  PickedCoverImage? _cover;
  bool _pickingCover = false;

  /// Why the last pick failed. It shows on the cover row, as a page
  /// snackbar would be painted behind this sheet.
  String? _coverError;

  bool get _allSelected => _selected.length == ReEnrichFields.all.length;
  bool get _editing => widget.common != null;

  /// The typed values, without those the songs already share.
  Map<String, String> get _manualValues => {
    for (final entry in _manualControllers.entries)
      if (entry.value.text.trim() case final value
          when value.isNotEmpty && value != widget.common?.shared[entry.key])
        entry.key: value,
  };

  String? _manualHintFor(String field, AppLocalizations l10n) =>
      widget.common?.mixed.contains(field) == true
      ? l10n.editDetailsMixed
      : null;

  String _manualNote(AppLocalizations l10n) =>
      _editing ? l10n.editDetailsHint : l10n.trackReEnrichManualHint;

  @override
  void dispose() {
    for (final controller in _manualControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickCover() async {
    final covers = widget.covers;
    if (covers == null || _pickingCover) return;
    setState(() {
      _pickingCover = true;
      _coverError = null;
    });
    try {
      final picked = await widget.pickCover(covers);
      if (picked == null || !mounted) return;
      final previous = _cover;
      setState(() => _cover = picked);
      await covers.release(previous?.preview.tempDir);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _coverError = AppLocalizations.of(
          context,
        ).snackbarError(context.friendlyError(error)),
      );
    } finally {
      if (mounted) setState(() => _pickingCover = false);
    }
  }

  Future<void> _clearCover() async {
    final previous = _cover;
    setState(() => _cover = null);
    await widget.covers?.release(previous?.preview.tempDir);
  }

  void _toggleAll(bool? value) {
    setState(() {
      if (value == true) {
        _selected.addAll(ReEnrichFields.all);
      } else {
        _selected.clear();
      }
    });
  }

  void _toggle(String field, bool? value) {
    setState(() {
      if (value == true) {
        _selected.add(field);
      } else {
        _selected.remove(field);
      }
    });
  }

  String _labelFor(String field, AppLocalizations l10n) {
    switch (field) {
      case ReEnrichFields.cover:
        return l10n.trackReEnrichFieldCover;
      case ReEnrichFields.lyrics:
        return l10n.trackReEnrichFieldLyrics;
      case ReEnrichFields.basicTags:
        return l10n.trackReEnrichFieldBasicTags;
      case ReEnrichFields.trackInfo:
        return l10n.trackReEnrichFieldTrackInfo;
      case ReEnrichFields.releaseInfo:
        return l10n.trackReEnrichFieldReleaseInfo;
      case ReEnrichFields.extra:
        return l10n.trackReEnrichFieldExtra;
      default:
        return field;
    }
  }

  IconData _iconFor(String field) {
    switch (field) {
      case ReEnrichFields.cover:
        return Icons.image_outlined;
      case ReEnrichFields.lyrics:
        return Icons.lyrics_outlined;
      case ReEnrichFields.basicTags:
        return Icons.album_outlined;
      case ReEnrichFields.trackInfo:
        return Icons.format_list_numbered;
      case ReEnrichFields.releaseInfo:
        return Icons.calendar_today_outlined;
      case ReEnrichFields.extra:
        return Icons.label_outline;
      default:
        return Icons.tag;
    }
  }

  String _manualLabelFor(String field, AppLocalizations l10n) {
    switch (field) {
      case 'artist_name':
        return l10n.trackArtist;
      case 'album_name':
        return l10n.trackAlbum;
      case 'album_artist':
        return l10n.trackAlbumArtist;
      case 'release_date':
        return l10n.trackReleaseDate;
      case 'genre':
        return l10n.trackGenre;
      case 'composer':
        return l10n.editMetadataFieldComposer;
      case 'label':
        return l10n.trackLabel;
      case 'copyright':
        return l10n.trackCopyright;
      default:
        return field;
    }
  }

  /// Returns the choice to review, or null while there is nothing to review.
  VoidCallback? _review(BuildContext context) =>
      (_mode == ReEnrichBatchMode.selectedFields && _selected.isEmpty) ||
          (_mode == ReEnrichBatchMode.manualValues &&
              _manualValues.isEmpty &&
              _cover == null)
      ? null
      : () => SheetFlow.answer(
          context,
          ReEnrichFieldSelection(
            mode: _mode,
            fields: _selected.toList(),
            manualValues: _manualValues,
            manualCoverPath: _mode == ReEnrichBatchMode.manualValues
                ? _cover?.preview.path
                : null,
          ),
        );

  /// The choice on a computer panel: modes as checked plain rows, fields as
  /// checkboxes and common values as a labeled form over push buttons.
  Widget _desktop(BuildContext context, AppLocalizations l10n) {
    final colors = Theme.of(context).colorScheme;
    final gutter = context.tokens.gapXl;
    final note = TextStyle(
      fontSize: 11,
      height: 14 / 11,
      color: colors.onSurfaceVariant,
    );
    final modes = [
      (
        Icons.fingerprint,
        l10n.trackReEnrichModeIsrc,
        l10n.trackReEnrichModeIsrcSubtitle,
        ReEnrichBatchMode.isrcOnly,
      ),
      (
        Icons.playlist_add_check,
        l10n.trackReEnrichModeMissing,
        l10n.trackReEnrichModeMissingSubtitle,
        ReEnrichBatchMode.missingOnly,
      ),
      (
        Icons.tune,
        l10n.trackReEnrichModeReplace,
        l10n.trackReEnrichModeReplaceSubtitle,
        ReEnrichBatchMode.selectedFields,
      ),
      (
        Icons.edit_note,
        l10n.trackReEnrichModeManual,
        l10n.trackReEnrichModeManualSubtitle,
        ReEnrichBatchMode.manualValues,
      ),
    ];
    return Column(
      key: const ValueKey('re-enrich-fields-desktop'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.downloadedAlbumSelectedCount(widget.selectedCount),
                  style: desktopInfoNoteStyle(context),
                ),
                const SizedBox(height: 8),
                if (!_editing) ...[
                  const DesktopHairline(),
                  for (final (index, (icon, title, subtitle, mode))
                      in modes.indexed)
                    DesktopPlainRow(
                      icon: mornyeIconFor(icon),
                      title: title,
                      subtitle: subtitle,
                      selected: _mode == mode,
                      trailing: SizedBox(
                        width: 16,
                        child: _mode == mode
                            ? Icon(
                                CupertinoIcons.checkmark_alt,
                                size: 16,
                                color: colors.primary,
                              )
                            : null,
                      ),
                      rule: index < modes.length - 1,
                      onTap: () => setState(() => _mode = mode),
                    ),
                ],
                if (_mode == ReEnrichBatchMode.selectedFields) ...[
                  DesktopSheetHeading(l10n.trackReEnrichFieldsTitle, top: 16),
                  const SizedBox(height: 4),
                  DesktopCheckRow(
                    title: l10n.trackReEnrichSelectAll,
                    value: _allSelected,
                    onChanged: _toggleAll,
                  ),
                  for (final field in ReEnrichFields.all) ...[
                    const SizedBox(height: 8),
                    DesktopCheckRow(
                      title: _labelFor(field, l10n),
                      value: _selected.contains(field),
                      onChanged: (value) => _toggle(field, value),
                    ),
                  ],
                ],
                if (_mode == ReEnrichBatchMode.manualValues) ...[
                  if (!_editing)
                    DesktopSheetHeading(
                      l10n.trackReEnrichManualFieldsTitle,
                      top: 16,
                    ),
                  Text(_manualNote(l10n), style: note),
                  const SizedBox(height: 12),
                  if (widget.covers != null) _desktopCoverRow(l10n),
                  for (final field in manualBatchMetadataFields)
                    MetadataTextField(
                      colors,
                      _manualLabelFor(field, l10n),
                      _manualControllers[field]!,
                      hint: _manualHintFor(field, l10n),
                    ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          // The fields have no change callback here, so Review follows them.
          child: ListenableBuilder(
            listenable: Listenable.merge(_manualControllers.values),
            builder: (context, _) => DesktopSheetButtons(
              children: [
                DesktopPushButton(
                  label: l10n.dialogCancel,
                  onPressed: () => Navigator.maybePop(context),
                ),
                DesktopPushButton(
                  label: l10n.trackReEnrichReview,
                  accent: true,
                  onPressed: _review(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The cover beside its right-aligned label: a 34 pt thumbnail and the
  /// file's name once picked, a Pick Cover push button and a clear glyph.
  Widget _desktopCoverRow(AppLocalizations l10n) {
    final colors = Theme.of(context).colorScheme;
    final cover = _cover;
    final error = _coverError;
    final gray = desktopInfoNoteStyle(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: metadataEditorLabelWidth,
            child: Padding(
              padding: EdgeInsets.only(top: cover == null ? 6 : 10),
              child: Text(
                l10n.editMetadataFieldCover,
                textAlign: TextAlign.end,
                style: gray,
              ),
            ),
          ),
          const SizedBox(width: desktopInfoLabelGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (cover != null) ...[
                      ClipPath(
                        clipper: const ShapeBorderClipper(
                          shape: MornyeSquircleBorder(4),
                        ),
                        child: Image.file(
                          File(cover.preview.path),
                          key: ValueKey(cover.preview.path),
                          width: 34,
                          height: 34,
                          fit: BoxFit.cover,
                          cacheWidth:
                              (34 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          filterQuality: FilterQuality.low,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: colors.onSurface.withValues(alpha: 0.08),
                            child: const SizedBox.square(dimension: 34),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          cover.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: desktopInfoValueStyle(context),
                        ),
                      ),
                      DesktopGlyphButton(
                        icon: CupertinoIcons.xmark_circle_fill,
                        label: l10n.trackCoverClearSelected,
                        onPressed: _clearCover,
                      ),
                      const SizedBox(width: 8),
                    ],
                    DesktopPushButton(
                      label: l10n.trackCoverPick,
                      busy: _pickingCover,
                      onPressed: _pickingCover ? null : _pickCover,
                    ),
                  ],
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      error,
                      style: TextStyle(
                        fontSize: 11,
                        height: 14 / 11,
                        color: colors.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    if (context.isMornye && isDesktopPlatform) return _desktop(context, l10n);
    final refreshed = materialRefreshedLayout(context);
    final action = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: SizedBox(
        width: double.infinity,
        // The refreshed fields have no change callback, so Review
        // follows them.
        child: ListenableBuilder(
          listenable: Listenable.merge(_manualControllers.values),
          builder: (context, _) => AppActionButton(
            onPressed: _review(context),
            icon: const Icon(Icons.preview_outlined, size: 18),
            label: Text(l10n.trackReEnrichReview),
          ),
        ),
      ),
    );

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            l10n.downloadedAlbumSelectedCount(widget.selectedCount),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        if (!_editing)
          _options(
            children: [
              _modeOption(
                icon: Icons.fingerprint,
                title: l10n.trackReEnrichModeIsrc,
                subtitle: l10n.trackReEnrichModeIsrcSubtitle,
                mode: ReEnrichBatchMode.isrcOnly,
              ),
              const Divider(height: 1, indent: 56),
              _modeOption(
                icon: Icons.playlist_add_check,
                title: l10n.trackReEnrichModeMissing,
                subtitle: l10n.trackReEnrichModeMissingSubtitle,
                mode: ReEnrichBatchMode.missingOnly,
              ),
              const Divider(height: 1, indent: 56),
              _modeOption(
                icon: Icons.tune,
                title: l10n.trackReEnrichModeReplace,
                subtitle: l10n.trackReEnrichModeReplaceSubtitle,
                mode: ReEnrichBatchMode.selectedFields,
              ),
              const Divider(height: 1, indent: 56),
              _modeOption(
                icon: Icons.edit_note,
                title: l10n.trackReEnrichModeManual,
                subtitle: l10n.trackReEnrichModeManualSubtitle,
                mode: ReEnrichBatchMode.manualValues,
              ),
            ],
          ),
        if (refreshed) _modeSection(context, l10n),
        if (!refreshed && _mode == ReEnrichBatchMode.selectedFields) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              l10n.trackReEnrichFieldsTitle,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _options(
            children: [
              _fieldToggle(
                title: l10n.trackReEnrichSelectAll,
                value: _allSelected,
                onChanged: _toggleAll,
              ),
              for (final field in ReEnrichFields.all) ...[
                const Divider(height: 1, indent: 56),
                _fieldToggle(
                  icon: _iconFor(field),
                  title: _labelFor(field, l10n),
                  value: _selected.contains(field),
                  onChanged: (value) => _toggle(field, value),
                ),
              ],
            ],
          ),
        ],
        if (!refreshed && _mode == ReEnrichBatchMode.manualValues) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!_editing) ...[
                  Text(
                    l10n.trackReEnrichManualFieldsTitle,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  _manualNote(l10n),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          _options(
            grouped: false,
            children: [
              if (widget.covers != null) ...[
                _coverRow(l10n),
                const Divider(height: 1),
              ],
              for (
                var index = 0;
                index < manualBatchMetadataFields.length;
                index++
              ) ...[
                if (index > 0) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: context.isMornye
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _manualLabelFor(
                                manualBatchMetadataFields[index],
                                l10n,
                              ),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            CupertinoTextField(
                              controller:
                                  _manualControllers[manualBatchMetadataFields[index]],
                              onChanged: (_) => setState(() {}),
                              placeholder: _manualHintFor(
                                manualBatchMetadataFields[index],
                                l10n,
                              ),
                              style: Theme.of(context).textTheme.bodyLarge,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: MornyeTheme.controlFill(context),
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ],
                        )
                      : AppTextField(
                          controller:
                              _manualControllers[manualBatchMetadataFields[index]],
                          onChanged: (_) => setState(() {}),
                          outlined: true,
                          label: _manualLabelFor(
                            manualBatchMetadataFields[index],
                            l10n,
                          ),
                          decoration: InputDecoration(
                            labelText: _manualLabelFor(
                              manualBatchMetadataFields[index],
                              l10n,
                            ),
                            hintText: _manualHintFor(
                              manualBatchMetadataFields[index],
                              l10n,
                            ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 8),
        if (!refreshed) action,
      ],
    );

    if (refreshed) {
      // Review stays under the body as it scrolls, as the review sheet's
      // Apply does, with the spacing it had at the end of the scroll.
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(child: SingleChildScrollView(child: body)),
            Padding(padding: const EdgeInsets.only(bottom: 8), child: action),
          ],
        ),
      );
    }
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: body,
      ),
    );
  }

  /// What the chosen mode asks for, on the refreshed Material look: tags to
  /// tick or values to type, under the app's section headings. A new mode's
  /// part fades in as the sheet takes its height, as a provider switch does.
  Widget _modeSection(BuildContext context, AppLocalizations l10n) {
    final section = switch (_mode) {
      ReEnrichBatchMode.selectedFields => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSectionHeader(title: l10n.trackReEnrichFieldsTitle),
          _options(
            children: [
              _fieldToggle(
                title: l10n.trackReEnrichSelectAll,
                value: _allSelected,
                onChanged: _toggleAll,
              ),
              for (final field in ReEnrichFields.all)
                _fieldToggle(
                  icon: _iconFor(field),
                  title: _labelFor(field, l10n),
                  value: _selected.contains(field),
                  onChanged: (value) => _toggle(field, value),
                ),
            ],
          ),
        ],
      ),
      ReEnrichBatchMode.manualValues => LayoutBuilder(
        builder: (context, constraints) {
          final edge = settingsHorizontalInset(context, constraints.maxWidth);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_editing)
                SettingsSectionHeader(
                  title: l10n.trackReEnrichManualFieldsTitle,
                ),
              Padding(
                // Under the heading's text, as a note to the fields. Without
                // the heading it lines up with the sheet's title.
                padding: _editing
                    ? const EdgeInsets.fromLTRB(24, 0, 24, 8)
                    : EdgeInsets.fromLTRB(edge + 16, 0, edge + 16, 8),
                child: Text(
                  _manualNote(l10n),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (widget.covers != null)
                SettingsGroup(connected: true, children: [_coverRow(l10n)]),
              // The fields of the song editor, on the sheet itself.
              Padding(
                padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final field in manualBatchMetadataFields)
                      MetadataTextField(
                        Theme.of(context).colorScheme,
                        _manualLabelFor(field, l10n),
                        _manualControllers[field]!,
                        hint: _manualHintFor(field, l10n),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      _ => const SizedBox(width: double.infinity),
    };
    final swap = StepSwap(value: _mode, step: 0, child: section);
    final size = AppMotion.surface(context);
    if (size.duration == Duration.zero) return swap;
    return AnimatedSize(
      duration: size.duration,
      curve: size.curve,
      alignment: Alignment.topCenter,
      child: swap,
    );
  }

  /// Picks an image for every song; the chosen one shows as a thumbnail.
  Widget _coverRow(AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    final cover = _cover;
    final name = cover?.name ?? l10n.trackCoverPick;
    final onPick = _pickingCover ? null : _pickCover;
    final error = _coverError;
    if (materialRefreshedLayout(context)) {
      // A sheet option, whose box gives under a press like the rows above.
      return AppSheetOption(
        leading: _coverThumbnail(scheme),
        title: Text(l10n.editMetadataFieldCover),
        subtitle: error != null
            ? Text(error, style: TextStyle(color: scheme.error))
            : Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: cover == null
            ? null
            : AppIconButton(
                tooltip: l10n.trackCoverClearSelected,
                onPressed: _clearCover,
                icon: const Icon(Icons.close),
              ),
        onTap: onPick,
      );
    }
    if (!context.isMornye) {
      return ListTile(
        leading: _coverThumbnail(scheme),
        title: Text(l10n.editMetadataFieldCover),
        subtitle: error != null
            ? Text(error, style: TextStyle(color: scheme.error))
            : Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: cover == null
            ? null
            : AppIconButton(
                tooltip: l10n.trackCoverClearSelected,
                onPressed: _clearCover,
                icon: const Icon(Icons.close),
              ),
        onTap: onPick,
      );
    }
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.editMetadataFieldCover,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          DecoratedBox(
            decoration: BoxDecoration(
              color: MornyeTheme.controlFill(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: CupertinoButton(
                    padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                    alignment: AlignmentDirectional.centerStart,
                    onPressed: onPick,
                    child: Row(
                      children: [
                        _coverThumbnail(scheme),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyLarge?.copyWith(
                              color: cover == null
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (cover != null)
                  Semantics(
                    button: true,
                    label: l10n.trackCoverClearSelected,
                    child: CupertinoButton(
                      padding: const EdgeInsets.all(12),
                      onPressed: _clearCover,
                      child: Icon(
                        CupertinoIcons.xmark_circle_fill,
                        color: scheme.onSurfaceVariant,
                        size: 22,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error,
                style: textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
        ],
      ),
    );
  }

  Widget _coverThumbnail(ColorScheme scheme) {
    const size = 40.0;
    final icon = Icon(
      context.isMornye
          ? mornyeIconFor(Icons.image_outlined)
          : Icons.image_outlined,
      color: context.isMornye ? scheme.primary : null,
    );
    final cover = _cover;
    if (cover == null) {
      return SizedBox.square(
        dimension: size,
        child: Center(child: icon),
      );
    }
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: context.tokens.borderRadiusThumb,
      child: Image.file(
        File(cover.preview.path),
        key: ValueKey(cover.preview.path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: pixels,
        filterQuality: FilterQuality.low,
        errorBuilder: (_, _, _) => SizedBox.square(
          dimension: size,
          child: Center(child: icon),
        ),
      ),
    );
  }

  Widget _options({required List<Widget> children, bool grouped = true}) {
    if (!context.isMornye) {
      return SettingsGroup(
        connected: true,
        children: [
          for (final child in children)
            if (child is! Divider) child,
        ],
      );
    }
    final content = Column(mainAxisSize: MainAxisSize.min, children: children);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: grouped ? 16 : 4, vertical: 4),
      child: grouped
          ? Material(
              color: MornyeTheme.controlFill(context),
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: content,
            )
          : content,
    );
  }

  Widget _modeOption({
    required IconData icon,
    required String title,
    required String subtitle,
    required ReEnrichBatchMode mode,
  }) {
    void select() => setState(() => _mode = mode);
    final scheme = Theme.of(context).colorScheme;
    if (materialRefreshedLayout(context)) {
      // The app's choice row: its box gives and the check eases across.
      return SettingsItem.choice(
        icon: icon,
        title: title,
        subtitle: subtitle,
        selected: _mode == mode,
        onTap: select,
      );
    }
    if (!context.isMornye) {
      return ListTile(
        leading: Icon(context.adaptiveIcon(icon)),
        title: Text(title),
        subtitle: Text(subtitle),
        selected: _mode == mode,
        selectedColor: scheme.onSurface,
        trailing: _mode == mode
            ? Icon(context.adaptiveIcon(Icons.check), color: scheme.primary)
            : null,
        onTap: select,
      );
    }
    return Semantics(
      selected: _mode == mode,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        onPressed: select,
        child: Row(
          children: [
            Icon(mornyeIconFor(icon), color: scheme.primary, size: 24),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 20,
              child: _mode == mode
                  ? Icon(
                      CupertinoIcons.checkmark,
                      color: scheme.primary,
                      size: 20,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldToggle({
    required String title,
    required bool value,
    required ValueChanged<bool?> onChanged,
    IconData? icon,
  }) {
    if (!context.isMornye) {
      return AppCheckboxListTile(
        title: Text(title),
        value: value,
        onChanged: onChanged,
        secondary: icon == null
            ? null
            : Icon(context.adaptiveIcon(icon), size: 20),
        controlAffinity: ListTileControlAffinity.leading,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      checked: value,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        onPressed: () => onChanged(!value),
        child: Row(
          children: [
            Icon(
              value
                  ? CupertinoIcons.check_mark_circled_solid
                  : CupertinoIcons.circle,
              color: value ? scheme.primary : scheme.onSurfaceVariant,
              size: 24,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.bodyLarge),
            ),
            if (icon != null)
              Icon(
                mornyeIconFor(icon),
                color: scheme.onSurfaceVariant,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}
