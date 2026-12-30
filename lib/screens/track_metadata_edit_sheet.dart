import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/extension_auth_launcher.dart';
import 'package:mornye/controllers/metadata_editor_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/cover_image_picker.dart';
import 'package:mornye/services/metadata_cover_resources.dart';
import 'package:mornye/services/metadata_autofill_service.dart';
import 'package:mornye/services/metadata_persistence_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopCheckRow;
import 'package:mornye/widgets/discard_changes_dialog.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_form.dart' show SettingsFormPushButton;
import 'package:mornye/widgets/settings_group.dart'
    show SettingsGroup, materialPhoneLayout, materialRefreshedLayout;
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/metadata_editor_fields.dart';
import 'package:mornye/widgets/metadata_text_field.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/re_enrich_candidate_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart';

part 'track_metadata_edit_autofill.dart';
part 'track_metadata_edit_cover.dart';

final _log = AppLogger('MetadataEditor');

class EditMetadataSheet extends StatefulWidget {
  static const _onlineCoverSentinel = '__online_cover__';
  final ColorScheme colorScheme;
  final Map<String, String> initialValues;
  final String filePath;
  final String? sourceTrackId;
  final int durationMs;
  final String artistTagMode;

  /// Saves the tags somewhere other than [filePath], such as the copy on a
  /// linked computer: null once saved, else why it failed. The cover editor
  /// and the online autofill, which work on the local file, are left out.
  final Future<String?> Function(Map<String, String> metadata)? saveTags;

  /// The local fields written, including intentional clears, for readback.
  final ValueChanged<Map<String, String>>? onTagsSaved;

  /// The file's cover as the page behind has it, shown until the editor has
  /// its own copy. It stays the page's to delete.
  final MetadataCoverPreview? cover;

  const EditMetadataSheet({
    super.key,
    required this.colorScheme,
    required this.initialValues,
    required this.filePath,
    this.sourceTrackId,
    required this.durationMs,
    required this.artistTagMode,
    this.saveTags,
    this.onTagsSaved,
    this.cover,
  });

  /// Completes with true once the tags are saved, also when the sheet was
  /// closed while they were written. In [flow] it is the next page.
  Future<bool?> show(BuildContext context, {SheetFlow? flow}) async {
    final work = _SaveWork();
    // The route asks for its content again as the keyboard moves. Keep the
    // same editor and let only the bottom padding follow the inset.
    final editor = _SaveWorkScope(work: work, child: this);
    Future<bool?> step(SheetFlow flow) => flow.step<bool>((_) => editor).ask();
    final saved = flow != null && flow.hasPages
        ? await step(flow)
        : materialRefreshedLayout(context)
        ? await SheetFlow.run(context, step, dialogSize: AppDialogSize.wide)
        : await showAppModalBottomSheet<bool>(
            context: context,
            useRootNavigator: true,
            isScrollControlled: true,
            dialogSize: AppDialogSize.wide,
            mornyeSolid: true,
            builder: (_) => editor,
          );
    final write = work.write;
    if (saved != null || write == null) return saved;
    final error = await write;
    if (error == null) return true;
    if (error.isNotEmpty && context.mounted) {
      showAppSnackBar(context, content: Text(error));
    }
    return null;
  }

  @override
  State<EditMetadataSheet> createState() => _EditMetadataSheetState();
}

/// The save an editor has begun, for [EditMetadataSheet.show] to report once
/// the editor is gone: null when it is written, else why not.
class _SaveWork {
  Future<String?>? write;
}

class _SaveWorkScope extends InheritedWidget {
  const _SaveWorkScope({required this.work, required super.child});

  final _SaveWork work;

  static _SaveWork? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SaveWorkScope>()?.work;

  @override
  bool updateShouldNotify(_SaveWorkScope oldWidget) => false;
}

/// Keep the open section when the list recycles a row. Its disclosure and
/// search choices do not change the rest of the editor.
class _EditorSection extends ChangeNotifier {
  bool expanded = false;

  void toggle() {
    expanded = !expanded;
    notifyListeners();
  }

  void update(VoidCallback change) {
    change();
    notifyListeners();
  }
}

class _EditMetadataSheetState extends State<EditMetadataSheet> {
  static const _coverResizeDimensions = <int>[500, 1000, 1500, 2000, 3000];

  bool _saving = false;
  final _covers = MetadataCoverResources();
  late final _persistence = MetadataPersistenceService(covers: _covers);
  final _autofill = MetadataAutofillService();
  final _advanced = _EditorSection();
  final _autoFill = _EditorSection();
  bool _fetching = false;
  String? _selectedCoverPath;
  String? _selectedCoverTempDir;
  String? _selectedCoverName;
  String? _selectedMotionArtworkUrl;
  String? _currentCoverPath;
  String? _currentCoverTempDir;
  bool _loadingCurrentCover = false;
  int? _coverMaxDimension;
  final Map<String, ({int width, int height, int bytes})> _coverDetails = {};
  final Set<String> _coverDetailLoads = {};
  String? _selectedMetadataProviderId;
  _AutoFillPreview? _autoFillPreview;
  // Below the sheet's own messenger, so its messages show over the sheet.
  final GlobalKey<ScaffoldState> _sheetScaffoldKey = GlobalKey<ScaffoldState>();

  /// setState is @protected, so the extension part files route rebuilds
  /// through this forwarder.
  void _setState(VoidCallback fn) {
    setState(fn);
    // Auto-fill and the explicit switch also edit the form without typing.
    _syncFormChanges();
  }

  Future<T?> _showEditorOptionPicker<T>({
    required String Function(BuildContext sheetContext) title,
    required List<T> Function(BuildContext sheetContext) options,
    required bool Function(T option) isSelected,
    required String Function(BuildContext sheetContext, T option) label,
    required IconData Function(BuildContext sheetContext, T option) icon,
    bool ellipsizeLabels = false,
    bool checkInSheetTheme = false,
  }) {
    FocusScope.of(context).unfocus();
    Widget choices(BuildContext sheetContext) {
      final cs = Theme.of(sheetContext).colorScheme;
      final items = options(sheetContext);
      return SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: MetadataEditorOptions(
          children: [
            for (var index = 0; index < items.length; index++)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    leading: Icon(
                      icon(sheetContext, items[index]),
                      color: isSelected(items[index])
                          ? cs.primary
                          : cs.onSurfaceVariant,
                    ),
                    title: Text(
                      label(sheetContext, items[index]),
                      maxLines: ellipsizeLabels ? 2 : null,
                      overflow: ellipsizeLabels ? TextOverflow.ellipsis : null,
                    ),
                    selected: isSelected(items[index]),
                    selectedColor: cs.primary,
                    trailing: isSelected(items[index])
                        ? Icon(
                            (checkInSheetTheme ? sheetContext : context)
                                    .isMornye
                                ? CupertinoIcons.checkmark
                                : Icons.check_rounded,
                          )
                        : null,
                    onTap: () => SheetFlow.answer(sheetContext, items[index]),
                  ),
                  // Material rows are set apart by their gaps.
                  if (sheetContext.isMornye && index != items.length - 1)
                    Divider(
                      height: 1,
                      indent: 60,
                      endIndent: 20,
                      color: cs.outlineVariant.withValues(alpha: 0.3),
                    ),
                ],
              ),
          ],
        ),
      );
    }

    if (SheetPageScope.isIn(context)) {
      return SheetFlow.choose<T>(
        context,
        (sheetContext) => AppBottomSheet(
          title: title(sheetContext),
          child: Builder(builder: choices),
        ),
      );
    }
    return showAppModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      // A phone takes the shared handle and title spacing of app sheets.
      showDragHandle: !context.isMornye && !materialPhoneLayout(context),
      builder: (sheetContext) {
        final phone = materialPhoneLayout(sheetContext);

        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The glass carries the handle that Material's sheet draws.
                if (sheetContext.isMornye || phone) const AppSheetHandle(),
                Padding(
                  padding: EdgeInsets.fromLTRB(24, phone ? 16 : 0, 24, 16),
                  child: Text(
                    title(sheetContext),
                    style: Theme.of(sheetContext).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Flexible(child: choices(sheetContext)),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showSheetSnackBar(String message) {
    final sheetContext = _sheetScaffoldKey.currentContext ?? context;
    if (!sheetContext.mounted ||
        ScaffoldMessenger.maybeOf(sheetContext) == null) {
      return;
    }
    showAppSnackBar(sheetContext, content: Text(message));
  }

  late final MetadataEditorController _form;
  late final Listenable _textChanges;
  final _formChanged = ValueNotifier(false);
  bool _fetchingMusicBrainz = false;

  bool get _hasChanges =>
      _form.hasChanges ||
      _selectedCoverPath != null ||
      _selectedMotionArtworkUrl != null ||
      _coverMaxDimension != null;

  // Only the back and swipe guards need to follow an edit or its undo.
  void _syncFormChanges() {
    _formChanged.value = _form.hasChanges;
    _guardPage();
  }

  /// The page of a sheet it is, which asks before unsaved edits are left.
  SheetPageScope? _page;

  void _guardPage() =>
      _page?.leaves = _hasChanges && !_saving ? _mayLeave : null;

  Future<void> _close() async {
    if (!_saving && _hasChanges && !await showDiscardChangesDialog(context)) {
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Where a phone's sheet stands before a finger moves it.
  static const _sheetHeight = 0.85;
  final _sheetSize = DraggableScrollableController();

  /// The same question as a page of its sheet.
  Future<bool> _mayLeave() async {
    if (await showDiscardChangesDialog(context)) return true;
    // Pulled down to close, it stands up again.
    if (mounted && _sheetSize.isAttached && _sheetSize.size < _sheetHeight) {
      final motion = AppMotion.surface(context);
      if (motion.duration == Duration.zero) {
        _sheetSize.jumpTo(_sheetHeight);
      } else {
        unawaited(
          _sheetSize.animateTo(
            _sheetHeight,
            duration: motion.duration,
            curve: motion.curve,
          ),
        );
      }
    }
    return false;
  }

  /// Lets the user compare every enabled lyrics provider's result and puts
  /// the chosen lyrics in the field (saved with the other edits).
  Future<void> _findLyricsOnline() async {
    final title = _form['title']!.text.trim();
    final credits = _form['artist']!.text.trim();
    final artist = credits.isNotEmpty
        ? credits
        : primaryArtistName('', albumArtist: _form['album_artist']!.text);
    if (title.isEmpty || artist.isEmpty) {
      _showSheetSnackBar(context.l10n.lyricsPickerNeedsTitle);
      return;
    }
    // The backend's provider list follows the lyrics settings.
    await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(settingsProvider.notifier).syncLyricsSettingsToBackend();
    if (!mounted) return;
    final path = widget.filePath;
    final found = await showLyricsFinder(
      context,
      LyricsFinderSong(
        title: title,
        artist: artist,
        spotifyId: widget.sourceTrackId ?? '',
        durationMs: widget.durationMs,
        row: (id: path, path: path),
      ),
      saves: false,
    );
    if (!mounted || found == null) return;
    _form['lyrics']!.text = found.text;
  }

  bool _hasValue(String? value) => value != null && value.trim().isNotEmpty;

  String _fieldLabel(String key) {
    final l10n = context.l10n;
    return switch (key) {
      'title' => l10n.editMetadataFieldTitle,
      'artist' => l10n.editMetadataFieldArtist,
      'album' => l10n.editMetadataFieldAlbum,
      'album_artist' => l10n.editMetadataFieldAlbumArtist,
      'date' => l10n.editMetadataFieldDate,
      'track_number' => l10n.editMetadataFieldTrackNum,
      'total_tracks' => l10n.editMetadataFieldTrackTotal,
      'disc_number' => l10n.editMetadataFieldDiscNum,
      'total_discs' => l10n.editMetadataFieldDiscTotal,
      'genre' => l10n.editMetadataFieldGenre,
      'isrc' => l10n.editMetadataFieldIsrc,
      'lyrics' => l10n.trackLyrics,
      'label' => l10n.editMetadataFieldLabel,
      'copyright' => l10n.editMetadataFieldCopyright,
      'composer' => l10n.editMetadataFieldComposer,
      'comment' => l10n.editMetadataFieldComment,
      'album_type' => l10n.trackAlbumType,
      'explicit' => l10n.editMetadataFieldExplicit,
      'upc' => l10n.editMetadataFieldUpc,
      'cover' => l10n.editMetadataFieldCover,
      _ => key,
    };
  }

  @override
  void initState() {
    super.initState();
    _form = MetadataEditorController(widget.initialValues);
    _textChanges = _form.textChanges..addListener(_syncFormChanges);
    if (widget.saveTags == null) {
      if (widget.cover case final cover?) {
        _currentCoverPath = cover.path;
        if (cover.details case final details?) {
          _coverDetails[cover.path] = details;
        }
      }
      unawaited(_loadCurrentCoverPreview());
    }
  }

  @override
  void dispose() {
    _textChanges.removeListener(_syncFormChanges);
    _advanced.dispose();
    _autoFill.dispose();
    _formChanged.dispose();
    _sheetSize.dispose();
    // A save goes on without the editor and still reads the chosen cover.
    unawaited((_write ?? Future<void>.value()).whenComplete(_covers.dispose));
    _form.dispose();
    super.dispose();
  }

  /// The save in progress.
  Future<String?>? _write;

  Future<void> _save() async {
    if (_saving || _fetching || _fetchingMusicBrainz) return;
    final work = _SaveWorkScope.of(context);
    setState(() => _saving = true);
    final write = _write = _writeTags();
    work?.write = write;
    final error = await write;
    _write = null;
    if (!mounted) return;
    work?.write = null;
    if (error == null) return SheetFlow.answer(context, true);
    setState(() => _saving = false);
    if (error.isNotEmpty) _showSheetSnackBar(error);
  }

  /// Null once the tags are saved, else why they are not.
  Future<String?> _writeTags() async {
    final metadata = _form.saveMetadata(changesOnly: true);
    if (widget.saveTags case final saveTags?) {
      if (metadata.isEmpty) return null;
      return saveTags(metadata);
    }
    final onTagsSaved = widget.onTagsSaved;
    final l10n = context.l10n;
    final container = ProviderScope.containerOf(context, listen: false);
    final artworkUrl = _selectedMotionArtworkUrl;
    final artworkAlbum = _form['album']!.text.trim();
    final artworkArtist = _form['artist']!.text.trim();
    final result = await _persistence.save(
      MetadataSaveRequest(
        filePath: widget.filePath,
        metadata: metadata,
        artistTagMode: widget.artistTagMode,
        selectedCoverPath: _selectedCoverPath,
        currentCoverPath: _currentCoverPath,
        coverMaxDimension: _coverMaxDimension,
        preserveUnspecifiedTags: true,
      ),
    );
    switch (result.failure) {
      case null:
        onTagsSaved?.call(metadata);
        await saveReEnrichedMotionArtwork(
          container,
          metadata: {'header_video': artworkUrl},
          albumName: artworkAlbum,
          artistName: artworkArtist,
        );
        return null;
      case MetadataSaveFailure.backend:
        return l10n.errorMessage(
          result.error,
          fallback: l10n.metadataSaveFailedFfmpeg,
        );
      case MetadataSaveFailure.ffmpeg:
        return l10n.metadataSaveFailedFfmpeg;
      case MetadataSaveFailure.storage:
        return l10n.metadataSaveFailedStorage;
      case MetadataSaveFailure.noCover:
        return l10n.snackbarError(l10n.trackCoverNoEmbeddedArt);
      case MetadataSaveFailure.resize:
        return l10n.snackbarError(l10n.trackCoverResizeFailed);
      case MetadataSaveFailure.unexpected:
        return l10n.snackbarError(l10n.errorMessage(result.error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = widget.colorScheme;
    final info = desktopInfoLayout(context);
    // A phone keeps Save at the bottom, in reach of the thumb.
    final phone = materialPhoneLayout(context);
    // As a page, its sheet has the header and asks before it is left.
    final page = _page = SheetPageScope.of(context);
    _guardPage();
    final onSave = _fetching || _fetchingMusicBrainz ? null : _save;
    final headerSave = phone
        ? null
        : _saving
        ? const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: SizedBox(
              width: 22,
              height: 22,
              child: AppLoadingIndicator(size: 22, strokeWidth: 2),
            ),
          )
        : info
        ? DesktopPushButton(
            accent: true,
            label: context.l10n.dialogSave,
            onPressed: onSave,
          )
        : AppActionButton(
            onPressed: onSave,
            icon: const Icon(Icons.check, size: 18),
            label: Text(context.l10n.dialogSave),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            ),
          );
    Widget swipeGuard(Widget child) => ListenableBuilder(
      listenable: _formChanged,
      builder: (context, child) {
        final guardSwipe = _hasChanges && !_saving;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: guardSwipe ? (_) {} : null,
          onVerticalDragEnd: guardSwipe
              ? (details) {
                  if ((details.primaryVelocity ?? 0) > 0) unawaited(_close());
                }
              : null,
          child: child,
        );
      },
      child: child,
    );
    Widget editor(
      BuildContext context,
      ScrollController? scrollController,
    ) => AppScaffoldMessenger(
      child: Scaffold(
        key: _sheetScaffoldKey,
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: Column(
          children: [
            if (page != null) ...[
              const AppSheetHandle(),
              SheetPageHeader(
                title: context.l10n.trackEditMetadata,
                trailing: headerSave,
              ),
            ] else ...[
              swipeGuard(
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                  child: const AppSheetHandle(),
                ),
              ),
              swipeGuard(
                Padding(
                  padding: phone
                      ? EdgeInsets.fromLTRB(
                          context.tokens.gapXl,
                          context.tokens.gapXs,
                          context.tokens.gapXl,
                          context.tokens.gapSm,
                        )
                      : const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.trackEditMetadata,
                          style: info
                              ? desktopInfoHeadingStyle(context)
                              : Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      ?headerSave,
                    ],
                  ),
                ),
              ),
            ],
            // Each group of the info layout opens with its own hairline.
            if (context.isMornye && !info)
              Divider(
                height: 1,
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
            Expanded(
              child: ListView(
                controller: scrollController,
                // A phone's fields keep the side margin of sheet groups.
                padding: phone
                    ? EdgeInsets.fromLTRB(
                        context.tokens.gapLg,
                        0,
                        context.tokens.gapLg,
                        context.tokens.gapSm,
                      )
                    : const EdgeInsets.fromLTRB(20, 6, 20, 24),
                children: [
                  if (widget.saveTags == null) ...[
                    _buildCoverEditor(cs),
                    ListenableBuilder(
                      listenable: _autoFill,
                      builder: (context, _) => _buildAutoFillSection(cs),
                    ),
                  ],
                  MetadataEditorSectionCard(
                    colorScheme: widget.colorScheme,
                    icon: Icons.info_outline,
                    title: context.l10n.trackMetadata,
                    children: [
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldTitle,
                        _form['title']!,
                      ),
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldArtist,
                        _form['artist']!,
                      ),
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldAlbum,
                        _form['album']!,
                      ),
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldAlbumArtist,
                        _form['album_artist']!,
                      ),
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldDate,
                        _form['date']!,
                        hint: context.l10n.editMetadataFieldDateHint,
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: MetadataTextField(
                              cs,
                              context.l10n.editMetadataFieldTrackNum,
                              _form['track_number']!,
                              keyboard: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: MetadataTextField(
                              cs,
                              context.l10n.editMetadataFieldTrackTotal,
                              _form['total_tracks']!,
                              keyboard: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: MetadataTextField(
                              cs,
                              context.l10n.editMetadataFieldDiscNum,
                              _form['disc_number']!,
                              keyboard: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: MetadataTextField(
                              cs,
                              context.l10n.editMetadataFieldDiscTotal,
                              _form['total_discs']!,
                              keyboard: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldGenre,
                        _form['genre']!,
                      ),
                      MetadataTextField(
                        cs,
                        context.l10n.editMetadataFieldIsrc,
                        _form['isrc']!,
                      ),
                    ],
                  ),
                  MetadataEditorSectionCard(
                    colorScheme: widget.colorScheme,
                    icon: Icons.lyrics_outlined,
                    title: context.l10n.trackLyrics,
                    children: [
                      MetadataTextField(
                        cs,
                        context.l10n.trackLyrics,
                        _form['lyrics']!,
                        mornyeLabel: false,
                        maxLines: 8,
                        keyboard: TextInputType.multiline,
                      ),
                      if (info)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start:
                                metadataEditorLabelWidth + desktopInfoLabelGap,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SettingsFormPushButton(
                              key: const ValueKey('find-lyrics-online'),
                              title: context.l10n.editMetadataLyricsSearch,
                              onPressed: _fetching || _saving
                                  ? null
                                  : _findLyricsOnline,
                            ),
                          ),
                        )
                      else if (phone)
                        // A tonal step under the field, below the one Save.
                        SizedBox(
                          width: double.infinity,
                          child: ExpressiveButton(
                            key: const ValueKey('find-lyrics-online'),
                            tonal: true,
                            onPressed: _fetching || _saving
                                ? null
                                : _findLyricsOnline,
                            icon: const Icon(Icons.manage_search),
                            child: Text(context.l10n.editMetadataLyricsSearch),
                          ),
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: AppActionButton(
                            key: const ValueKey('find-lyrics-online'),
                            outlined: true,
                            glass: false,
                            tonal: true,
                            onPressed: _fetching || _saving
                                ? null
                                : _findLyricsOnline,
                            style: OutlinedButton.styleFrom(
                              backgroundColor: cs.surfaceContainerHigh,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.manage_search),
                            label: Text(context.l10n.editMetadataLyricsSearch),
                          ),
                        ),
                    ],
                  ),
                  ListenableBuilder(
                    listenable: _advanced,
                    builder: (context, _) => MetadataEditorSectionCard(
                      colorScheme: widget.colorScheme,
                      icon: Icons.tune,
                      title: context.l10n.editMetadataAdvanced,
                      onHeaderTap: _advanced.toggle,
                      expanded: _advanced.expanded,
                      children: [
                        if (_advanced.expanded) ...[
                          MetadataTextField(
                            cs,
                            context.l10n.editMetadataFieldLabel,
                            _form['label']!,
                          ),
                          MetadataTextField(
                            cs,
                            context.l10n.editMetadataFieldCopyright,
                            _form['copyright']!,
                          ),
                          MetadataTextField(
                            cs,
                            context.l10n.editMetadataFieldComposer,
                            _form['composer']!,
                          ),
                          MetadataTextField(
                            cs,
                            context.l10n.trackAlbumType,
                            _form['album_type']!,
                            hint: context.l10n.editMetadataFieldAlbumTypeHint,
                          ),
                          MetadataEditorSwitchField(
                            colorScheme: widget.colorScheme,
                            label: context.l10n.editMetadataFieldExplicit,
                            subtitle:
                                context.l10n.editMetadataFieldExplicitHint,
                            value: _form.explicit,
                            onChanged: (value) {
                              _advanced.update(() => _form.explicit = value);
                              _syncFormChanges();
                            },
                          ),
                          MetadataTextField(
                            cs,
                            context.l10n.editMetadataFieldUpc,
                            _form['upc']!,
                            hint: context.l10n.editMetadataFieldUpcHint,
                            keyboard: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(18),
                            ],
                          ),
                          MetadataTextField(
                            cs,
                            context.l10n.editMetadataFieldComment,
                            _form['comment']!,
                            maxLines: 3,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (phone)
              SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    context.tokens.gapLg,
                    context.tokens.gapSm,
                    context.tokens.gapLg,
                    context.tokens.gapLg,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: ExpressiveButton(
                      onPressed: _saving ? null : onSave,
                      icon: _saving
                          ? const AppLoadingIndicator(size: 18, strokeWidth: 2)
                          : const Icon(Icons.check),
                      child: Text(context.l10n.dialogSave),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    // A card and a dialog are not dragged, so the form fills them.
    final sheet =
        page != null && SheetPageFrame.of(context) != SheetPageForm.sheet
        ? editor(context, null)
        : DraggableScrollableSheet(
            controller: _sheetSize,
            initialChildSize: _sheetHeight,
            minChildSize: 0.5,
            maxChildSize: 0.95,
            expand: false,
            builder: editor,
          );
    if (page != null) {
      return Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: sheet,
        ),
      );
    }
    // Unsaved edits ask before back or a tap outside closes the sheet, as
    // the lyrics editor does; a save in progress closes as before.
    return ListenableBuilder(
      listenable: _formChanged,
      builder: (context, child) => PopScope(
        canPop: _saving || !_hasChanges,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_close());
        },
        child: child!,
      ),
      child: Builder(
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: sheet,
        ),
      ),
    );
  }
}
