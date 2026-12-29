import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;

/// The recording switch and Clear at the end of a computer's page, joined
/// beside each other or one under the other.
class DeskFoot extends StatelessWidget {
  const DeskFoot({
    super.key,
    required this.recording,
    required this.onRecording,
    required this.stacked,
    this.canClear = true,
    this.onClear,
  });

  final bool recording;
  final ValueChanged<bool>? onRecording;
  final bool stacked;

  /// False while there is nothing to clear, and the switch stands alone.
  final bool canClear;
  final VoidCallback? onClear;

  static const _outer = Radius.circular(20);
  static const _inner = Radius.circular(6);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final label = theme.textTheme.titleSmall!.copyWith(
      fontSize: 14.5,
      height: 1.4,
      letterSpacing: 0,
      fontWeight: FontWeight.w600,
    );
    final joined = !canClear
        ? const BorderRadiusDirectional.all(_outer)
        : stacked
        ? const BorderRadiusDirectional.vertical(top: _outer, bottom: _inner)
        : const BorderRadiusDirectional.horizontal(start: _outer, end: _inner);
    final record = MergeSemantics(
      child: _FootRow(
        corners: joined,
        minHeight: stacked ? 76 : 64,
        onTap: onRecording == null ? null : () => onRecording!(!recording),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.listeningStatsRecord, style: label),
                  Text(
                    l10n.listeningStatsRecordShort,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      height: 1.31,
                      letterSpacing: 0,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            // The whole row is the switch for the keys.
            ExcludeFocus(
              child: AppSwitch(value: recording, onChanged: onRecording),
            ),
          ],
        ),
      ),
    );
    if (!canClear) return record;
    final clear = Semantics(
      button: true,
      child: _FootRow(
        corners: stacked
            ? const BorderRadiusDirectional.vertical(
                top: _inner,
                bottom: _outer,
              )
            : const BorderRadiusDirectional.horizontal(
                start: _inner,
                end: _outer,
              ),
        minHeight: stacked ? 52 : 64,
        onTap: onClear,
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.listeningStatsClear,
                style: label.copyWith(color: colors.error),
              ),
            ),
            const SizedBox(width: 12),
            AppIcon(Icons.delete_outline, size: 20, color: colors.error),
          ],
        ),
      ),
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [record, const SizedBox(height: 2), clear],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: record),
          const SizedBox(width: 2),
          SizedBox(
            width: 272 * math.max(1, scaler.scale(14.5) / 14.5),
            child: clear,
          ),
        ],
      ),
    );
  }
}

class _FootRow extends StatelessWidget {
  const _FootRow({
    required this.corners,
    required this.minHeight,
    required this.onTap,
    required this.child,
  });

  final BorderRadiusDirectional corners;
  final double minHeight;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final corners = this.corners.resolve(Directionality.of(context));
    return Material(
      color: settingsGroupColor(context),
      borderRadius: corners,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: RoundedRectangleBorder(borderRadius: corners),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 16, 10),
            child: child,
          ),
        ),
      ),
    );
  }
}
