import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/text_prompt_page.dart';

/// Where [bookmark] is: its chapter in [rows], else its file, by name.
String audiobookBookmarkPlace(
  BuildContext context,
  Audiobook book,
  List<AudiobookOutlineRow> rows,
  AudiobookBookmark bookmark,
) {
  final index = audiobookRowAt(rows, bookmark.partIndex, bookmark.position);
  if (index != null) {
    final row = rows[index];
    return row.title.isEmpty
        ? context.l10n.audiobookChapterNumber(row.number)
        : row.title;
  }
  final part = book.partAt(bookmark.partIndex);
  return part == null || part.title.isEmpty
      ? context.l10n.audiobookChapterNumber(bookmark.partIndex + 1)
      : part.title;
}

/// The menu of [bookmark], which is at [place]: its note and Delete.
Future<void> showAudiobookBookmarkMenu(
  BuildContext context,
  WidgetRef ref,
  AudiobookBookmark bookmark, {
  required Offset position,
  required String place,
}) => showContextMenu(
  context,
  position: position,
  title: bookmark.note.isEmpty ? place : bookmark.note,
  subtitle: audiobookClock(bookmark.position),
  groups: [
    [
      ContextMenuAction(
        icon: Icons.edit_outlined,
        label: context.l10n.audiobookEditNote,
        kind: MenuKind.hostedTool,
        onSelected: () => _editNote(context, ref, bookmark),
      ),
    ],
    [
      ContextMenuAction(
        icon: Icons.delete_outline,
        label: context.l10n.audiobookDeleteBookmark,
        destructive: true,
        onSelected: () => unawaited(_delete(context, ref, bookmark)),
      ),
    ],
  ],
);

Future<void> _editNote(
  BuildContext context,
  WidgetRef ref,
  AudiobookBookmark bookmark,
) async {
  final notifier = ref.read(audiobooksProvider.notifier);
  final note =
      await (SheetPagesController.takeOver<String>(
            (page) => TextPromptPage(
              title: page.l10n.audiobookEditNote,
              initialText: bookmark.note,
              hint: page.l10n.audiobookNoteHint,
              maxLines: 3,
              confirmLabel: page.l10n.dialogSave,
            ),
          ) ??
          showAppDialog<String>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _NoteDialog(initial: bookmark.note),
          ));
  if (note == null) return;
  await notifier.editBookmarkNote(bookmark, note);
}

Future<void> _delete(
  BuildContext context,
  WidgetRef ref,
  AudiobookBookmark bookmark,
) async {
  await ref.read(audiobooksProvider.notifier).deleteBookmark(bookmark);
  if (context.mounted) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.audiobookBookmarkDeleted),
    );
  }
}

/// Asks for a bookmark's note; an empty note is allowed and clears it.
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.initial});

  final String initial;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    title: Text(context.l10n.audiobookEditNote),
    content: AppTextField(
      controller: _controller,
      label: context.l10n.audiobookNote,
      hint: context.l10n.audiobookNoteHint,
      maxLines: 3,
      autofocus: true,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _save(),
    ),
    actions: [
      AppDialogAction(
        onPressed: () => Navigator.pop(context),
        child: Text(context.l10n.dialogCancel),
      ),
      AppDialogAction(
        filled: true,
        onPressed: _save,
        child: Text(context.l10n.dialogSave),
      ),
    ],
  );
}
