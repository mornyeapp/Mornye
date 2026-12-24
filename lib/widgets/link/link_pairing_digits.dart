import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;

/// Six digits to type or to compare with another screen, large and split in
/// the middle. Screen readers read them one by one.
class LinkPairingDigits extends StatelessWidget {
  const LinkPairingDigits(this.digits, {super.key});

  final String digits;

  @override
  Widget build(BuildContext context) => Semantics(
    label: digits.split('').join(' '),
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        digits.length == 6
            ? '${digits.substring(0, 3)} ${digits.substring(3)}'
            : digits,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.displayMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 4,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}
