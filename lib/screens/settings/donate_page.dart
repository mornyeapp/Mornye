import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/donate_icons.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// Fill of the donate cards. Material puts them on the settings group tier;
/// Mornye keeps the tone it blends over its surface.
Color _donateCardColor(BuildContext context) {
  final theme = Theme.of(context);
  final colorScheme = theme.colorScheme;
  if (!context.isMornye) return colorScheme.surfaceContainer;
  final isDark = theme.brightness == Brightness.dark;
  return Color.alphaBlend(
    (isDark ? Colors.white : Colors.black).withValues(
      alpha: isDark ? 0.08 : 0.04,
    ),
    colorScheme.surface,
  );
}

/// Whether the page is a list of settings groups: on a Material phone and
/// on Mornye's phones and tablets.
bool _donateGroups(BuildContext context) =>
    materialPhoneLayout(context) || (context.isMornye && !isDesktopPlatform);

class DonatePage extends StatefulWidget {
  final AppRemoteConfigService? remoteConfigService;

  const DonatePage({super.key, this.remoteConfigService});

  @override
  State<DonatePage> createState() => _DonatePageState();
}

class _DonatePageState extends State<DonatePage> {
  /// What a service gave last, so the page opens with it the next time.
  static ({AppRemoteConfigService? from, RemoteConfigSnapshot snapshot})? _last;

  late DonateConfig _config;
  bool _hasRequestedConfig = false;
  String? _activeRemoteJson;

  @override
  void initState() {
    super.initState();
    final last = _last;
    final known = last?.from == widget.remoteConfigService
        ? last?.snapshot
        : null;
    _activeRemoteJson = known?.rawJson;
    _config = known?.config.donate ?? DonateConfig.fallback();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasRequestedConfig) return;

    _hasRequestedConfig = true;
    unawaited(_loadConfig(Localizations.localeOf(context).toLanguageTag()));
  }

  Future<void> _loadConfig(String locale) async {
    final service = widget.remoteConfigService ?? AppRemoteConfigService();
    final cached = await service.readCachedConfig();
    if (!mounted) return;

    // What an earlier visit fetched is newer than, or the same as, the cache.
    if (cached != null && _activeRemoteJson == null) {
      _applyRemoteConfig(cached);
    }

    final refreshed = await service.fetchConfigSnapshot(locale: locale);
    if (!mounted || refreshed == null) return;
    _applyRemoteConfig(refreshed);
  }

  void _applyRemoteConfig(RemoteConfigSnapshot snapshot) {
    if (_activeRemoteJson == snapshot.rawJson) return;
    _last = (from: widget.remoteConfigService, snapshot: snapshot);

    setState(() {
      _activeRemoteJson = snapshot.rawJson;
      _config = snapshot.config.donate;
    });
  }

  /// The goal, which grows in when the first visit learns of it.
  Widget _goalSection(MonthlyDonationGoal? goal) => SettingsRevealSlot.section(
    visible: goal != null && goal.isVisible,
    title: goal?.title ?? '',
    children: [if (goal != null) _MonthlyDonationGoalCard(goal: goal)],
  );

  /// The desktop Settings form: plain sections of link rows and notes on
  /// the control column, without cards.
  Widget _buildForm(BuildContext context) {
    final theme = Theme.of(context);
    final monthlyGoal = _config.monthlyGoal;
    final note = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.donateTitle),
          SliverToBoxAdapter(child: _goalSection(monthlyGoal)),
          ...settingsSectionSlivers(
            title: _config.title,
            children: [
              if (!_config.enabled)
                SettingsItem(title: context.l10n.donateLinksUnavailable)
              else
                for (final method in _config.methods)
                  _DonateMethodItem(
                    method: method,
                    colorScheme: theme.colorScheme,
                  ),
            ],
          ),
          ...settingsSectionSlivers(
            title: context.l10n.donateRecentSupporters,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _config.supporters.isEmpty
                          ? context.l10n.donateNoSupporters
                          : _config.supporters.join(', '),
                      style: theme.textTheme.bodyLarge,
                    ),
                    Text(context.l10n.donateThanks, style: note),
                  ],
                ),
              ),
            ],
          ),
          ...settingsSectionSlivers(
            title: context.l10n.donateGoodToKnow,
            children: [
              for (final (index, notice) in _config.notices.indexed)
                _NoticeLine(
                  icon: _noticeIcon(index),
                  text: notice,
                  colorScheme: theme.colorScheme,
                ),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// A Material phone: a quiet label over one connected group per part, as
  /// on the other Settings pages, instead of cards with titles inside.
  Widget _buildGroups(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final monthlyGoal = _config.monthlyGoal;
    final rowPadding = EdgeInsets.symmetric(
      horizontal: context.tokens.rowPaddingH,
      vertical: context.tokens.rowPaddingV,
    );
    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.donateTitle),
            SliverToBoxAdapter(child: _goalSection(monthlyGoal)),
            ...settingsSectionSlivers(
              title: _config.title,
              connected: true,
              children: [
                if (!_config.enabled)
                  SettingsItem(
                    icon: Icons.info_outline,
                    title: context.l10n.donateLinksUnavailable,
                    showDivider: false,
                  )
                else
                  for (final (index, method) in _config.methods.indexed)
                    SettingsCustomRow(
                      showDivider: index < _config.methods.length - 1,
                      child: _DonateMethodItem(
                        method: method,
                        colorScheme: colorScheme,
                      ),
                    ),
              ],
            ),
            ...settingsSectionSlivers(
              title: context.l10n.donateRecentSupporters,
              children: [
                Container(
                  width: double.infinity,
                  padding: rowPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _config.supporters.isEmpty
                            ? context.l10n.donateNoSupporters
                            : _config.supporters.join(', '),
                        style: theme.textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.donateThanks,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ...settingsSectionSlivers(
              title: context.l10n.donateGoodToKnow,
              children: [
                Padding(
                  padding: rowPadding,
                  child: Column(
                    children: [
                      for (final (index, notice) in _config.notices.indexed)
                        Padding(
                          padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
                          child: _NoticeLine(
                            icon: _noticeIcon(index),
                            text: notice,
                            colorScheme: colorScheme,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final monthlyGoal = _config.monthlyGoal;

    if (MornyeSettingsForm.of(context)) return _buildForm(context);
    if (_donateGroups(context)) return _buildGroups(context);

    return MornyeSettingsTheme(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.donateTitle),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16 + wideListInset(context),
                  16,
                  16 + wideListInset(context),
                  16,
                ),
                child: Column(
                  children: [
                    SettingsRevealSlot(
                      child: monthlyGoal != null && monthlyGoal.isVisible
                          ? Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: _MonthlyDonationGoalCard(
                                goal: monthlyGoal,
                              ),
                            )
                          : null,
                    ),
                    _DonateLinksCard(colorScheme: colorScheme, config: _config),
                    const SizedBox(height: 16),
                    _RecentSupportersCard(supporters: _config.supporters),
                    const SizedBox(height: 16),
                    _DonateNoticeCard(
                      colorScheme: colorScheme,
                      notices: _config.notices,
                    ),
                  ],
                ),
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
  }
}

class _MonthlyDonationGoalCard extends StatelessWidget {
  final MonthlyDonationGoal goal;

  const _MonthlyDonationGoalCard({required this.goal});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final numberFormat = NumberFormat('0.#', locale);
    final currencyFormat = NumberFormat.simpleCurrency(
      name: goal.currency,
      locale: locale,
    );
    var period = goal.period;
    if (RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(period)) {
      period = DateFormat.yMMMM(locale).format(DateTime.parse('$period-01'));
    }
    final cardColor = _donateCardColor(context);
    // The form and the grouped page name the goal in the section header,
    // without a card.
    final phone = _donateGroups(context);
    final form = MornyeSettingsForm.of(context) || phone;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!form)
          Text(
            goal.title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
        if (period.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            period,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (goal.description.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            goal.description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (goal.showPercentage) ...[
          Text(
            '${numberFormat.format(goal.progressPercent)}%',
            style:
                (form && !phone
                        ? theme.textTheme.bodyLarge
                        : theme.textTheme.titleLarge)
                    ?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
                    ),
          ),
          const SizedBox(height: 8),
        ],
        AppProgressIndicator.linear(
          wavy: false,
          value: goal.progressRatio,
          minHeight: form && !phone ? 6 : 8,
          borderRadius: BorderRadius.circular(4),
          semanticsLabel: goal.title,
          semanticsValue: goal.showPercentage
              ? '${numberFormat.format(goal.progressPercent)}%'
              : null,
        ),
        if (goal.goalReached) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              AppIcon(
                Icons.check_circle_outline,
                size: 20,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.donateGoalReached,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (goal.showAmounts &&
            goal.raisedAmount != null &&
            goal.targetAmount != null) ...[
          const SizedBox(height: 12),
          Text(
            '${currencyFormat.format(goal.raisedAmount)} / '
            '${currencyFormat.format(goal.targetAmount)}',
            style: theme.textTheme.bodyMedium,
          ),
        ],
        if (goal.showSourceBreakdown && goal.sources.isNotEmpty) ...[
          const SizedBox(height: 16),
          for (final entry in goal.sources.entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                [
                  switch (entry.key) {
                    'kofi' => 'Ko-fi',
                    'patreon' => 'Patreon',
                    'manual' => context.l10n.donateSourceManual,
                    _ => entry.key,
                  },
                  if (goal.showAmounts && entry.value.amount != null)
                    currencyFormat.format(entry.value.amount),
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ],
    );

    if (form) {
      return Padding(
        padding: phone
            ? EdgeInsets.symmetric(
                horizontal: context.tokens.rowPaddingH,
                vertical: context.tokens.rowPaddingV,
              )
            : const EdgeInsets.symmetric(vertical: 5),
        child: content,
      );
    }
    return AppContentCard(
      elevation: 0,
      mornyeSurface: false,
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(padding: const EdgeInsets.all(20), child: content),
    );
  }
}

class _DonateLinksCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final DonateConfig config;

  const _DonateLinksCard({required this.colorScheme, required this.config});

  @override
  Widget build(BuildContext context) {
    final cardColor = _donateCardColor(context);

    return AppContentCard(
      elevation: 0,
      mornyeSurface: false,
      color: cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Text(
              config.title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          // Material groups rows by the card alone; dividers are Mornye's.
          if (context.isMornye)
            Divider(height: 1, color: colorScheme.outlineVariant),
          if (!config.enabled)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                context.l10n.donateLinksUnavailable,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (var index = 0; index < config.methods.length; index++) ...[
              _DonateMethodItem(
                method: config.methods[index],
                colorScheme: colorScheme,
              ),
              if (context.isMornye && index < config.methods.length - 1)
                Divider(
                  height: 1,
                  indent: 74,
                  endIndent: 16,
                  color: colorScheme.outlineVariant,
                ),
            ],
        ],
      ),
    );
  }
}

class _RecentSupportersCard extends StatelessWidget {
  const _RecentSupportersCard({required this.supporters});

  final List<String> supporters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AppContentCard(
      elevation: 0,
      mornyeSurface: false,
      color: _donateCardColor(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  Icons.star_rounded,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.donateRecentSupporters,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              context.l10n.donateThanks,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            if (supporters.isEmpty)
              Text(
                context.l10n.donateNoSupporters,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in supporters)
                    Chip(
                      backgroundColor: colorScheme.secondaryContainer,
                      side: BorderSide.none,
                      shape: const StadiumBorder(),
                      avatar: CircleAvatar(
                        backgroundColor: colorScheme.primary.withValues(
                          alpha: 0.2,
                        ),
                        child: Text(
                          name.isEmpty
                              ? '?'
                              : name.characters.first.toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                      label: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _DonateNoticeCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final List<String> notices;

  const _DonateNoticeCard({required this.colorScheme, required this.notices});

  @override
  Widget build(BuildContext context) {
    return AppContentCard(
      elevation: 0,
      mornyeSurface: false,
      color: colorScheme.secondaryContainer.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(
                  Icons.volunteer_activism_rounded,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  context.l10n.donateGoodToKnow,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (var index = 0; index < notices.length; index++) ...[
              _NoticeLine(
                icon: _noticeIcon(index),
                text: notices[index],
                colorScheme: colorScheme,
              ),
              if (index < notices.length - 1) const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }
}

class _DonateMethodItem extends StatelessWidget {
  final DonateMethod method;
  final ColorScheme colorScheme;

  const _DonateMethodItem({required this.method, required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsForm.of(context)) {
      return SettingsFormLinkRow(
        leading: FittedBox(
          child: _methodIcon(method, colorScheme.onSurfaceVariant),
        ),
        title: method.title,
        subtitle: method.subtitle.isEmpty
            ? method.walletAddress ?? method.url ?? ''
            : method.subtitle,
        trailingIcon: method.isWallet ? Icons.copy_rounded : Icons.open_in_new,
        onTap: () => _handleTap(context),
      );
    }
    if (_donateGroups(context)) {
      // A standard row: the glyph where a row's icon goes, no tile.
      return InkWell(
        onTap: () => _handleTap(context),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.tokens.rowPaddingH,
            vertical: context.tokens.rowPaddingV,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 24,
                child: FittedBox(
                  child: _methodIcon(method, colorScheme.onSurfaceVariant),
                ),
              ),
              SizedBox(width: context.tokens.rowIconGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      method.title,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      method.subtitle.isEmpty
                          ? method.walletAddress ?? method.url ?? ''
                          : method.subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AppIcon(
                method.isWallet ? Icons.copy_rounded : Icons.open_in_new,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      );
    }
    // Every method shares the icon container role; the glyph identifies it.
    return InkWell(
      onTap: () => _handleTap(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: _methodIcon(method, colorScheme.onSecondaryContainer),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    method.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    method.subtitle.isEmpty
                        ? method.walletAddress ?? method.url ?? ''
                        : method.subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: method.isWallet ? 11 : null,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            AppIcon(
              method.isWallet ? Icons.copy_rounded : Icons.open_in_new,
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleTap(BuildContext context) async {
    if (method.isWallet) {
      await Clipboard.setData(ClipboardData(text: method.walletAddress!));
      if (context.mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.donateAddressCopied(method.title)),
          duration: const Duration(seconds: 2),
        );
      }
      return;
    }

    final url = method.url;
    if (url == null || url.isEmpty) return;

    final uri = Uri.tryParse(url);
    var opened = false;
    try {
      if (uri != null) {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } on Object {
      // Reported below.
    }
    if (!opened && context.mounted) {
      showAppSnackBar(
        context,
        content: Text(context.l10n.announcementUnableToOpenLink),
      );
    }
  }
}

class _NoticeLine extends StatelessWidget {
  final IconData icon;
  final String text;
  final ColorScheme colorScheme;

  const _NoticeLine({
    required this.icon,
    required this.text,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    // The form lists the notes as plain lines with gray glyphs.
    if (MornyeSettingsForm.of(context)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 24,
              child: Center(
                child: AppIcon.adaptive(
                  icon,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
            ),
          ],
        ),
      );
    }
    // The grouped page sets the glyph in the row icon's column, quietly.
    final phone = _donateGroups(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (phone)
          SizedBox.square(
            dimension: 24,
            child: Center(
              child: AppIcon(
                icon,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          AppIcon(icon, size: 16, color: colorScheme.primary),
        SizedBox(width: phone ? context.tokens.rowIconGap : 8),
        Expanded(
          child: Text(
            text,
            style: phone
                ? Theme.of(context).textTheme.bodyMedium
                : Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurface),
          ),
        ),
      ],
    );
  }
}

Widget _methodIcon(DonateMethod method, Color color) {
  switch (method.icon.toLowerCase()) {
    case 'kofi':
    case 'ko-fi':
      return KofiIcon(size: 22, color: color);
    case 'github':
    case 'github-sponsors':
      return GitHubIcon(size: 22, color: color);
    case 'crypto':
    case 'wallet':
      return Text(
        '\$',
        style: TextStyle(
          color: color,
          fontSize: 22,
          fontWeight: FontWeight.bold,
        ),
      );
    case 'coffee':
      return AppIcon(Icons.local_cafe_rounded, color: color, size: 22);
    case 'heart':
    default:
      return AppIcon(Icons.favorite_rounded, color: color, size: 22);
  }
}

IconData _noticeIcon(int index) {
  const icons = [
    Icons.block,
    Icons.build_outlined,
    Icons.favorite_border,
    Icons.history,
    Icons.update,
  ];
  return icons[index % icons.length];
}
