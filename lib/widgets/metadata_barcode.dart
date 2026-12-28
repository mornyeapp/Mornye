import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/utils/retail_barcode.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsRowPress;

class MetadataBarcode extends StatelessWidget {
  final String value;
  final String label;
  final VoidCallback? onCopy;

  const MetadataBarcode({
    super.key,
    required this.value,
    required this.label,
    this.onCopy,
    this.compact = false,
  });

  /// Only the printed plate, smaller, for a page that names the code in a
  /// row of its own.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final barcode = encodeRetailBarcode(value);
    if (barcode == null) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    if (compact) {
      return Semantics(
        label: '$label ${barcode.value}',
        button: onCopy != null,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: onCopy == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onCopy,
            child: _plate(barcode, barHeight: 40, digitSize: 11, radius: 6),
          ),
        ),
      );
    }
    Widget surface(ValueChanged<bool>? onPress) => Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onCopy,
        onHighlightChanged: onPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    context.adaptiveIcon(Icons.qr_code_2_rounded),
                    size: 18,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    barcode.symbology,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (onCopy != null) ...[
                    const SizedBox(width: 8),
                    Icon(
                      context.adaptiveIcon(Icons.copy_rounded),
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              _plate(barcode, barHeight: 76, digitSize: 14, radius: 12),
            ],
          ),
        ),
      ),
    );

    // In a connected box the box gives under the press; elsewhere the
    // titled plate gives on its own, as a refreshed Material row does.
    final boxPress = settingsRowPress(context);
    return Semantics(
      label: '$label ${barcode.value}',
      button: onCopy != null,
      child: boxPress != null
          ? surface(boxPress)
          : PhonePressable(
              pressedGive: ExpressivePressable.defaultPressedGive,
              builder: (context, onPress) => surface(onPress),
            ),
    );
  }

  /// The white plate with the bars and the digits under them.
  Widget _plate(
    RetailBarcodeData barcode, {
    required double barHeight,
    required double digitSize,
    required double radius,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(10, 12, 10, 9),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Column(
      children: [
        RepaintBoundary(
          child: SizedBox(
            width: double.infinity,
            height: barHeight,
            child: CustomPaint(painter: _BarcodePainter(barcode)),
          ),
        ),
        SizedBox(height: digitSize / 2),
        Text(
          barcode.value,
          maxLines: 1,
          overflow: TextOverflow.fade,
          softWrap: false,
          style: TextStyle(
            color: Colors.black,
            fontFamily: 'monospace',
            fontSize: digitSize,
            fontWeight: FontWeight.w600,
            letterSpacing: digitSize == 14 ? 2.2 : 1.6,
          ),
        ),
      ],
    ),
  );
}

/// Only the bars, for a white plate of the caller's own.
class RetailBarcodeBars extends StatelessWidget {
  const RetailBarcodeBars(this.barcode, {super.key, required this.height});

  final RetailBarcodeData barcode;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(painter: _BarcodePainter(barcode)),
      ),
    ),
  );
}

class _BarcodePainter extends CustomPainter {
  final RetailBarcodeData barcode;

  const _BarcodePainter(this.barcode);

  @override
  void paint(Canvas canvas, Size size) {
    final totalModules =
        barcode.modules.length + (barcode.quietZoneModules * 2);
    final moduleWidth = size.width / totalModules;
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (var i = 0; i < barcode.modules.length; i++) {
      if (barcode.modules.codeUnitAt(i) != 49) continue;
      final left = (barcode.quietZoneModules + i) * moduleWidth;
      canvas.drawRect(
        Rect.fromLTWH(left, 0, moduleWidth + 0.01, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter oldDelegate) {
    return barcode.modules != oldDelegate.barcode.modules ||
        barcode.quietZoneModules != oldDelegate.barcode.quietZoneModules;
  }
}
