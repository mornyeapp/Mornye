import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/picture_sheet/browser_picture.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

/// Waits in the Material style for what an extension asks in the browser,
/// with help where the page or its answer did not get through.
class VerificationSheet extends StatefulWidget {
  const VerificationSheet({
    super.key,
    required this.extension,
    required this.link,
    required this.opened,
    required this.confirmed,
    required this.onOpen,
    required this.onPaste,
  });

  /// The name of the extension that asks.
  final String extension;
  final Uri link;

  /// Whether the page is open in the browser already.
  final bool opened;

  /// True once the answer is there. The sheet then only says so.
  final ValueListenable<bool> confirmed;

  /// Opens the page, false when that did not work.
  final Future<bool> Function() onOpen;

  /// Takes the answer from the clipboard. Why it did not work, else null.
  final Future<String?> Function(BuildContext context) onPaste;

  /// How long it says that the answer is there.
  static const farewell = Duration(milliseconds: 1900);

  @override
  State<VerificationSheet> createState() => _VerificationSheetState();
}

class _VerificationSheetState extends State<VerificationSheet> {
  late bool _opened = widget.opened;
  bool _pasting = false;
  ({String text, bool isError})? _notice;

  void _tell(String? text, {bool isError = true}) => setState(
    () => _notice = text == null ? null : (text: text, isError: isError),
  );

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.link.toString()));
    _tell(context.l10n.extensionVerificationLinkCopied, isError: false);
  }

  Future<void> _paste() async {
    _pasting = true;
    _tell(null);
    final error = await widget.onPaste(context);
    if (!mounted) return;
    _pasting = false;
    _tell(error);
  }

  Future<void> _open() async {
    _tell(null);
    final opened = await widget.onOpen();
    if (!mounted) return;
    setState(() => _opened = _opened || opened);
    if (!opened) _tell(context.l10n.announcementUnableToOpenLink);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.confirmed,
    builder: (context, confirmed, _) {
      final l10n = context.l10n;
      if (confirmed) {
        return PictureSheet(
          picture: const BrowserPicture(),
          moment: SheetMoment.done,
          canClose: false,
          words: SheetWords(
            id: confirmed,
            title: l10n.verificationDoneTitle,
            text: l10n.verificationDoneText,
          ),
        );
      }
      final notice = _notice;
      return PictureSheet(
        picture: const BrowserPicture(),
        canClose: false,
        words: SheetWords(
          id: _opened,
          title: l10n.verificationTitle,
          text: _opened
              ? l10n.verificationText(widget.extension)
              : l10n.verificationTextClosed(widget.extension),
          notice: notice?.text,
          noticeIsError: notice?.isError ?? true,
          body: SheetRows(
            rows: [
              SheetRow(
                title: l10n.extensionVerificationCopyLink,
                subtitle: widget.link.host,
                icon: Icons.copy_rounded,
                onTap: _copy,
              ),
              SheetRow(
                title: l10n.verificationPaste,
                icon: Icons.content_paste_rounded,
                onTap: _pasting ? null : _paste,
              ),
            ],
          ),
          actions: [
            SheetAction(
              _opened ? l10n.verificationAgain : l10n.verificationOpen,
              _pasting ? null : _open,
            ),
            SheetAction.quiet(
              l10n.extensionVerificationClose,
              _pasting ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      );
    },
  );
}
