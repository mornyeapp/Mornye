part of 'picture_sheet.dart';

/// Something longer to read inside a [PictureSheet]: the way back and the
/// title on top, and the main button in view under it.
class SheetPage extends StatelessWidget {
  const SheetPage({
    super.key,
    required this.shape,
    required this.title,
    required this.onBack,
    required this.child,
    this.tabs,
    this.action,
  });

  final PictureSheetShape shape;
  final String title;
  final VoidCallback onBack;

  /// Between the title and [child], as wide as the page.
  final Widget? tabs;
  final Widget child;
  final SheetAction? action;

  @override
  Widget build(BuildContext context) {
    final sides = EdgeInsets.symmetric(horizontal: shape.padding.left);
    final action = this.action;
    final button = action == null
        ? null
        : _ActionButton(
            action: action,
            height: shape.stacks ? 58 : 48,
            size: shape.stacks ? 17 : 15,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: sides,
          child: Row(
            children: [
              AppIconButton(
                icon: const AppIcon(Icons.arrow_back_rounded),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                style: barControlStyle(Theme.of(context).colorScheme),
                onPressed: onBack,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _titleStyle(context, 22),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (tabs case final tabs?) ...[
          const SizedBox(height: 14),
          // They scroll beside a card's picture, not over it.
          ClipRect(child: tabs),
        ],
        Expanded(child: child),
        if (button != null)
          Padding(
            padding: sides.copyWith(top: 12),
            child: shape.stacks
                ? button
                : Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: button,
                  ),
          ),
      ],
    );
  }
}
