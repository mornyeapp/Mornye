import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';

class PrioritySettingsScaffold extends StatelessWidget {
  final bool hasChanges;
  final String title;
  final String description;
  final String? infoText;
  final EdgeInsetsGeometry descriptionPadding;
  final List<Widget> slivers;
  final Future<void> Function() onSave;
  final Future<bool> Function(BuildContext context) onConfirmDiscard;

  const PrioritySettingsScaffold({
    super.key,
    required this.hasChanges,
    required this.title,
    required this.description,
    this.infoText,
    required this.slivers,
    required this.onSave,
    required this.onConfirmDiscard,
    this.descriptionPadding = const EdgeInsets.fromLTRB(16, 4, 16, 8),
  });

  Future<void> _handleBack(BuildContext context) async {
    if (!hasChanges) {
      Navigator.pop(context);
      return;
    }
    final shouldPop = await onConfirmDiscard(context);
    if (shouldPop && context.mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final wideInset = wideListInset(context);
    final form = MornyeSettingsForm.of(context);
    // A computer's Settings: the toolbar's own back button, text on the
    // rows' edge and a plain note.
    final desktop = MornyeSettingsTheme.desktopList(context);
    final edge =
        MornyeSettingsTheme.desktopColumnEdge + context.tokens.rowPaddingH;
    // Refreshed Material shows the round back button of the other settings
    // pages, and the note starts under the page title.
    final refreshed = materialRefreshedLayout(context);

    return MornyeSettingsTheme(
      child: PopScope(
        canPop: !hasChanges,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          final shouldPop = await onConfirmDiscard(context);
          if (shouldPop && context.mounted) {
            Navigator.pop(context);
          }
        },
        child: Scaffold(
          body: CustomScrollView(
            slivers: [
              // The form takes its own small back row and push button.
              AppSliverHeader.page(
                title: title,
                onBack: () => _handleBack(context),
                leading: form || desktop || refreshed
                    ? null
                    : AppIconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => _handleBack(context),
                      ),
                actions: [
                  if (hasChanges && form)
                    SettingsFormPushButton(
                      title: context.l10n.dialogSave,
                      onPressed: onSave,
                    )
                  else if (hasChanges)
                    ExpressiveButton(
                      text: true,
                      onPressed: onSave,
                      child: Text(context.l10n.dialogSave),
                    ),
                ],
              ),
              SliverToBoxAdapter(
                child: form
                    ? LayoutBuilder(
                        builder: (context, constraints) {
                          final column = settingsFormColumn(
                            constraints.maxWidth,
                          );
                          return Padding(
                            padding: EdgeInsetsDirectional.fromSTEB(
                              column.controls,
                              0,
                              column.right,
                              8,
                            ),
                            child: Text(
                              description,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          );
                        },
                      )
                    : Padding(
                        padding: desktop
                            ? EdgeInsets.fromLTRB(edge, 8, edge, 8)
                            : refreshed
                            ? descriptionPadding
                                  .resolve(Directionality.of(context))
                                  .copyWith(
                                    left: context.tokens.gapXl + wideInset,
                                    right: context.tokens.gapXl + wideInset,
                                  )
                            // Mornye's text starts where the rows' does.
                            : descriptionPadding
                                  .resolve(Directionality.of(context))
                                  .add(
                                    EdgeInsets.symmetric(
                                      horizontal:
                                          context.tokens.rowPaddingH +
                                          wideInset,
                                    ),
                                  ),
                        child: Text(
                          description,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
              ),
              ...slivers,
              // The form's note finds the control column itself.
              if (infoText case final infoText? when form || desktop)
                SliverToBoxAdapter(
                  child: SettingsInfoCard(
                    icon: Icons.info_outline,
                    message: infoText,
                  ),
                )
              else if (infoText case final infoText?)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: refreshed
                        ? const EdgeInsets.symmetric(vertical: 16)
                        : EdgeInsets.fromLTRB(
                            16 + wideInset,
                            16,
                            16 + wideInset,
                            16,
                          ),
                    // Refreshed, the card adds a wide window's edges itself,
                    // so it lines up with the rows above.
                    child: SettingsInfoCard(
                      icon: Icons.info_outline,
                      message: infoText,
                      margin: refreshed
                          ? const EdgeInsets.symmetric(horizontal: 16)
                          : EdgeInsets.zero,
                    ),
                  ),
                ),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }
}
