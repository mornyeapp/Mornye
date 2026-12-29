import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/recognition/desk/desk_layout.dart';
import 'package:mornye/screens/recognition/desk/desk_words.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_swaps.dart';
import 'package:mornye/widgets/expressive_actions.dart';

/// Which key presses [action]: Space listens and stops, Enter does the rest.
DeskKey? deskKeyOf(ExpressiveAction action) => switch (action.icon) {
  Icons.mic || Icons.close => DeskKey.space,
  Icons.history => null,
  _ => DeskKey.enter,
};

/// The words and the buttons beside the large shape.
class DeskSay extends StatelessWidget {
  const DeskSay({
    super.key,
    required this.layout,
    required this.title,
    required this.message,
    this.path,
    required this.lead,
    this.quiet = false,
    this.other,
    this.note,
    required this.wait,
    required this.gone,
  });

  final DeskLayout layout;
  final String title;
  final String? message;

  /// See [DeskWords.path].
  final String? path;
  final ExpressiveAction lead;

  /// Whether the first button is not what the page is for.
  final bool quiet;
  final ExpressiveAction? other;

  /// Small print under the buttons.
  final String? note;
  final double wait;

  /// Whether it makes room for a song.
  final bool gone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final narrow = layout.isNarrow;
    final other = this.other;
    final note = this.note;
    final actions = Column(
      key: ValueKey((lead.icon, lead.label, other?.icon, note)),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: narrow
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        DeskAction(
          action: lead,
          shortcut: deskKeyOf(lead),
          showsKey: !narrow,
          color: quiet ? scheme.secondaryContainer : scheme.primary,
          ink: quiet ? scheme.onSecondaryContainer : scheme.onPrimary,
          height: quiet ? 44 : layout.type.button,
        ),
        if (other != null) ...[
          const SizedBox(height: 10),
          DeskAction(
            action: other,
            shortcut: deskKeyOf(other),
            showsKey: layout.type.isRoomy,
            color: scheme.secondaryContainer,
            ink: scheme.onSecondaryContainer,
          ),
        ],
        if (note != null) ...[
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Text(
              note,
              textAlign: narrow ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                fontSize: 13,
                height: 19 / 13,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
    return IgnorePointer(
      ignoring: gone,
      child: ExcludeFocus(
        excluding: gone,
        child: AnimatedOpacity(
          opacity: gone ? 0 : 1,
          duration: const Duration(milliseconds: 140),
          child: Stack(
            children: [
              DeskColumn(
                layout: layout,
                top: layout.sayTop,
                foot: layout.foot,
                line: layout.wordsBottom,
                under: layout.actionsTop,
                children: [
                  RecognitionRise(
                    delay: wait,
                    child: RecognitionWordSwap(
                      alignment: narrow
                          ? Alignment.bottomCenter
                          : AlignmentDirectional.bottomStart,
                      child: DeskWords(
                        key: ValueKey((title, message)),
                        layout: layout,
                        title: title,
                        message: message,
                        path: path,
                      ),
                    ),
                  ),
                  RecognitionRise(
                    delay: wait + .06,
                    distance: 40,
                    child: RecognitionWordSwap(
                      alignment: narrow
                          ? Alignment.topCenter
                          : AlignmentDirectional.topStart,
                      child: actions,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
